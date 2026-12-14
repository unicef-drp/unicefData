"""  
Core UNICEF API Functions
=========================

Main functions for retrieving data from the UNICEF SDMX API.

Version: 2.0.0 (2026-01-31)
Unified fallback architecture with canonical YAML-based metadata.

Cross-platform alignment: R, Python, Stata all use identical:
- Fallback dataflow sequences
- Indicator metadata
- Output column schemas
"""

import contextlib
import io
import logging
import re
import textwrap
import warnings
from datetime import datetime, timezone
from typing import Any, List, Optional, Union, Tuple, Dict
import pandas as pd
import yaml
from pathlib import Path

from unicefdata.sdmx import get_sdmx
from unicefdata.flows import list_dataflows
from unicefdata.utils import (
    validate_country_codes,
    validate_year_range,
    load_country_codes,
    clean_dataframe,
    get_country_regions,
    get_income_groups,
    get_continents,
)
from unicefdata.indicator_registry import (
    fallback_dataflow_for_indicator,
    get_indicator_info,
)
from unicefdata.sdmx_client import (
    UNICEFSDMXClient,
    SDMXNotFoundError,
    SDMXServerError,
    InvalidRequestError,
    DefaultsAppliedWarning,
    SEX_DEFAULT,
    _empty_message,
)
from unicefdata.metadata import MetadataSync
from unicefdata.resolver import drop_subnational, is_subnational, resolve_dataflows

# A library does not configure logging: basicConfig(level=INFO) here set up
# the caller's root logger at import and printed every progress line
# ("Requesting SDMX CSV: ...") to stderr, which quiet=True could not silence.
# Warnings and errors still reach stderr through Python's last-resort
# handler; logging.basicConfig(level=logging.INFO) in the caller shows the
# progress lines again.
logger = logging.getLogger(__name__)

__all__ = ['unicefData', 'unicefdata', 'parse_year', 'describe_indicator']


# =============================================================================
# Year Parameter Parsing
# =============================================================================

def parse_year(year: Union[int, str, List[int], Tuple[int, int], None]) -> dict:
    """
    Parse the flexible year parameter into start_year, end_year, and year_list.
    
    Supported formats:
        - None: All years (no filtering)
        - int: Single year (e.g., 2020)
        - str with colon: Range (e.g., "2015:2023")
        - str with comma: List (e.g., "2015,2018,2020")
        - tuple: Range as (start, end)
        - list: Explicit list of years
    
    Args:
        year: Year specification in any supported format
        
    Returns:
        dict with keys:
            - start_year: int or None
            - end_year: int or None
            - year_list: List[int] or None (for non-contiguous years)
            
    Examples:
        >>> parse_year(2020)
        {'start_year': 2020, 'end_year': 2020, 'year_list': None}
        
        >>> parse_year("2015:2023")
        {'start_year': 2015, 'end_year': 2023, 'year_list': None}
        
        >>> parse_year("2015,2018,2020")
        {'start_year': 2015, 'end_year': 2020, 'year_list': [2015, 2018, 2020]}
        
        >>> parse_year(None)
        {'start_year': None, 'end_year': None, 'year_list': None}
    """
    if year is None:
        return {'start_year': None, 'end_year': None, 'year_list': None}

    def _yr(value) -> int:
        # 4-digit years only, as in R and Stata; anything else is an
        # InvalidRequestError naming what was given (it was int()'s own
        # "invalid literal for int() with base 10").
        text = str(value).strip()
        if isinstance(value, bool) or not re.fullmatch(r"[0-9]{4}", text):
            raise InvalidRequestError(
                f'year takes 4-digit years: 2020, "2015:2023" or '
                f'"2015,2018,2020" (got: {year}).'
            )
        return int(text)

    # Single integer
    if isinstance(year, int) and not isinstance(year, bool):
        y = _yr(year)
        return {'start_year': y, 'end_year': y, 'year_list': None}

    # Tuple (start, end)
    if isinstance(year, tuple) and len(year) == 2:
        return {'start_year': _yr(year[0]), 'end_year': _yr(year[1]), 'year_list': None}

    # List of years
    if isinstance(year, list):
        years = [_yr(y) for y in year]
        return {
            'start_year': min(years),
            'end_year': max(years),
            'year_list': sorted(years)
        }
    
    # String formats
    if isinstance(year, str):
        # Range format: "2015:2023"
        if ':' in year:
            parts = year.split(':')
            if len(parts) == 2:
                start = _yr(parts[0])
                end = _yr(parts[1])
                return {'start_year': start, 'end_year': end, 'year_list': None}
            _yr(year)  # raises

        # List format: "2015,2018,2020"
        if ',' in year:
            years = [_yr(y) for y in year.split(',')]
            return {
                'start_year': min(years),
                'end_year': max(years),
                'year_list': sorted(years)
            }
        
        # Single year as string: "2020"
        y = _yr(year)
        return {'start_year': y, 'end_year': y, 'year_list': None}

    # Anything else (a numpy integer, a float): a 4-digit year or an error.
    y = _yr(year)
    return {'start_year': y, 'end_year': y, 'year_list': None}


_DATAFLOW_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF/{}/latest"


def _check_dataflow_exists(dataflow) -> None:
    """Raise SDMXNotFoundError for a dataflow the UNICEF warehouse does not
    have, as R (unicef_not_found) and Stata (r(677)) do. It used to be
    ignored: the fallbacks ran and returned another dataflow's data.

    A dataflow with a schema shipped with the package exists. For any other,
    one request to the dataflow endpoint: 404 is the error; anything else (a
    dataflow added since the schemas were synced, no network) lets the call
    go on as before.
    """
    import requests

    flows = [dataflow] if isinstance(dataflow, str) else list(dataflow or [])
    shipped = Path(__file__).parent / "metadata" / "current" / "dataflows"
    for flow in flows:
        flow = str(flow).strip().upper()
        if not flow or (shipped / f"{flow}.yaml").exists():
            continue
        url = _DATAFLOW_URL.format(flow)
        try:
            status = requests.get(url, timeout=30).status_code
        except Exception:  # no network: the request itself will say so
            continue
        if status == 404:
            raise SDMXNotFoundError(
                f"Not Found (404): Dataflow '{flow}' does not exist. "
                f"List the dataflows with list_dataflows().",
                dataflow=flow,
                last_url=url,
            )


# The columns that identify a series for circa, latest and mrv, besides iso3:
# the dimensions, as Stata's _unicef_circa_key. A list of what to keep, not of
# what to leave out: the attribute columns differ by dataflow and by
# observation.
_CIRCA_KEY = (
    "indicator", "sex", "age", "wealth_quintile", "residence",
    "maternal_edu_lvl", "disability_status", "education_level",
    "ethnic_group", "head_of_house", "reporting_lvl", "freq_coll",
    "geo_type", "unit",
)

# Dimensions that are not part of a series key: the country and time have
# their own columns, the indicator is in _CIRCA_KEY.
_NOT_SERIES_DIMS = {"ref_area", "country", "indicator", "time_period"}

_series_schema_manager = None


def _dataflow_dimensions(flows) -> List[str]:
    """The dimensions of the dataflows that served the data, lower case.

    sub_domain, sch_type and the like, which _CIRCA_KEY does not name: with
    nofilter, or any other value than _T, they tell one series from another
    (#274). Empty when no schema is shipped.
    """
    global _series_schema_manager
    dims: List[str] = []
    if not flows:
        return dims
    try:
        if _series_schema_manager is None:
            from unicefdata.metadata_manager import MetadataManager
            _series_schema_manager = MetadataManager()
        for flow in flows:
            schema = _series_schema_manager.get_schema(flow) or {}
            for dim in schema.get("dimensions", []):
                dim_id = dim.get("id") if isinstance(dim, dict) else None
                if dim_id and dim_id.lower() not in _NOT_SERIES_DIMS and dim_id.lower() not in dims:
                    dims.append(dim_id.lower())
    except Exception:  # pragma: no cover - a missing schema leaves the fixed list
        return dims
    return dims


# Where a number comes from, not what is measured: never part of a series
# (#473). Its values are survey rounds ("Demographic and Health Survey
# 2011", MNCH_SRC_2917), so with it in the key nearly every series had one
# observation and circa, latest and mrv returned every survey.
_NOT_A_SERIES_DIM = "data_source"


def _series_key(df: pd.DataFrame, extra=()) -> List[str]:
    """iso3 and every dimension column of ``df`` but data_source: what one
    series shares.

    The same key for circa, latest and mrv, in Python, R and Stata (#274,
    #473). ``extra`` adds the served dataflows' dimensions
    (_dataflow_dimensions).
    """
    key = ['iso3']
    for col in tuple(_CIRCA_KEY) + tuple(extra):
        if col in df.columns and col not in key and col != _NOT_A_SERIES_DIM:
            key.append(col)
    return key


def _series_id(df: pd.DataFrame, key: List[str]) -> pd.Series:
    """One number per series (a missing value is a key like any other)."""
    return df.groupby(key, dropna=False, sort=False).ngroup()


def _apply_circa(df: pd.DataFrame, target_years: List[int], extra=()) -> pd.DataFrame:
    """
    For each series and target year, keep the observation nearest the target.

    A series is a country and its dimension values, so sex="ALL" keeps the
    nearest year for F, M and _T each (it kept one row per country and
    indicator, whichever sex came first). Rows with no value are not
    candidates. On a tie the earlier year wins, as for nearest_year. Every
    row of that period is kept: two sources in the nearest year are both
    returned, and no_total_served says so (#473). Different countries may
    have different years in the result. The same rule in R (apply_circa)
    and Stata (_unicef_circa_key).

    Args:
        df: DataFrame with iso3, period, value columns
        target_years: List of target years to match
        extra: dimensions of the served dataflows (_dataflow_dimensions)

    Returns:
        DataFrame with the observations of the nearest period of each series
        per target year, and a target_year column (an observation nearest
        two targets appears once). A row with no period is never a candidate
        (#479). Exact duplicates in the data are left to the duplicates
        step, so keep_duplicates is honoured with circa too (#479).
    """
    if 'period' not in df.columns or 'iso3' not in df.columns:
        return df

    if 'value' in df.columns:
        df = df.dropna(subset=['value'])
    if df.empty:
        return df

    # Each source row's id: a row nearest two targets is one row (#479)
    df = df.assign(_circa_row=range(len(df)))
    key = _series_key(df, extra)
    picks = []
    for target in target_years:
        # Nearest first, the earlier year on a tie; a stable sort keeps the
        # rest in their order. Every row of the chosen period stays (#473).
        # A series with no value in some dimension (a mixed-dimension frame)
        # is still a series.
        ranked = (
            df.assign(_dist=(df['period'] - target).abs())
            .sort_values(['_dist', 'period'], kind='mergesort')
        )
        sid = _series_id(ranked, key)
        best = ranked.groupby(sid, sort=False)['period'].transform('first')
        nearest = ranked[ranked['period'] == best]
        picks.append(nearest.drop(columns='_dist').assign(target_year=target))

    result = pd.concat(picks, ignore_index=True)
    # Read before the duplicates go: a row nearest two targets substitutes
    # for both (#469)
    circa_warnings = _circa_year_used(result)

    # The same source row nearest two targets: once. Only that: two rows
    # alike in every column are exact duplicates, which the duplicates step
    # drops or, with keep_duplicates=True, keeps, as without circa; circa
    # dropped them whatever keep_duplicates said (#479), as R and Stata did.
    result = result.drop_duplicates(subset=['_circa_row']).drop(columns='_circa_row')

    result = result.reset_index(drop=True)
    if circa_warnings:
        result.attrs["circa_warnings"] = circa_warnings
    return result


_CIRCA_HINT_CAP = 20


def _fmt_period(p) -> str:
    """A period as the hint writes it: 2016, 2015.917, 2014.5 (three
    decimals at most, trailing zeros dropped); the same in R and Stata."""
    return ("%.3f" % float(p)).rstrip("0").rstrip(".")


def _circa_year_used(picked: pd.DataFrame) -> List[Dict[str, str]]:
    """The circa_year_used warnings (spec warning_codes; #469): one per
    indicator whose circa rows include another year than the one requested
    (floor(period) != target, so 2016.5 for 2016 is the year asked for).
    The hint lists, per country and target, the periods returned
    ("BGD 2016 -> 2015.917/2014.5"), at most 20 items, then "and N more".
    Said as a UserWarning. The same rule and words in R (.circa_year_used)
    and Stata (_unicef_circa_used).
    """
    if picked.empty or "target_year" not in picked.columns:
        return []
    ind_col = "indicator" if "indicator" in picked.columns else None
    out = []
    groups = picked.groupby(ind_col, sort=True) if ind_col else [(None, picked)]
    for ind, rows in groups:
        n_countries = rows["iso3"].nunique()
        # A missing period (a TIME_PERIOD that did not convert) is not
        # another year: left out of the hint, as in R and Stata; its country
        # still counts in the denominator.
        period = pd.to_numeric(rows["period"], errors="coerce")
        sub = rows[period.notna() & ((period // 1) != rows["target_year"])]
        if sub.empty:
            continue
        items = []
        for (iso, target), g in sub.groupby(["iso3", "target_year"], sort=True):
            # De-duplicated after formatting, as R and Stata: 2015.9166 and
            # 2015.9171 are both written 2015.917, once (#479).
            periods = "/".join(dict.fromkeys(
                _fmt_period(p) for p in sorted(g["period"].unique())))
            items.append(f"{iso} {int(target)} -> {periods}")
        hint = "; ".join(items[:_CIRCA_HINT_CAP])
        if len(items) > _CIRCA_HINT_CAP:
            hint += f"; and {len(items) - _CIRCA_HINT_CAP} more"
        prefix = f"{ind}: " if ind else ""
        message = (f"{prefix}circa used another year than requested for "
                   f"{sub['iso3'].nunique()} of {n_countries} countries")
        warnings.warn(message, UserWarning, stacklevel=4)
        out.append({"code": "circa_year_used", "message": message, "hint": hint})
    return out


def _prefer_priority_source(df: pd.DataFrame, extra=()) -> Tuple[pd.DataFrame, pd.DataFrame]:
    """For circa, latest and mrv: in a series and calendar year where a row
    with data_source_priority 1 has a value, the rows with priority 0 are set
    aside before the choice (#480). Returns (rows kept, rows set aside).

    NUTRITION marks with 0 a second survey in the same calendar year that the
    custodian does not prefer; each such year has exactly one 1. Without
    this, latest took the later month: PAK NT_BF_CBF_12_15 gave NNS 2018-09
    (68.4, priority 0), not DHS 2018-02 (69.6, priority 1). A year with no 1
    is left as it is; a row with no priority is never set aside. The series
    is _series_key's (data_source left out). The same rule in R
    (.prefer_priority_source) and Stata (_unicef_prefer_priority).
    """
    if (df.empty or "data_source_priority" not in df.columns
            or "period" not in df.columns or "iso3" not in df.columns):
        return df, df.iloc[0:0]
    pr = pd.to_numeric(df["data_source_priority"], errors="coerce")
    year = pd.to_numeric(df["period"], errors="coerce") // 1
    has_value = df["value"].notna() if "value" in df.columns else pd.Series(True, index=df.index)
    groups = [df[k] for k in _series_key(df, extra)] + [year.rename("_year")]
    has1 = ((pr == 1) & has_value).groupby(groups, dropna=False).transform("any")
    aside = (pr == 0) & has1 & year.notna()
    return df[~aside], df[aside]


def _priority_aside_chosen(kept: pd.DataFrame, aside: pd.DataFrame, extra=(), year_list=None,
                           circa_targets=None, mrv=None, latest=False, dropna=False) -> pd.DataFrame:
    """The rows _prefer_priority_source set aside that the plain choice
    would have returned: the same steps as unicefData (year list or circa,
    dropna, mrv, latest, in that order) on the rows kept and set aside
    together. source_priority_used is said only for these, so only where
    the preference changed the rows returned; where the preferred source was
    already the one chosen (it was the later survey of that year) nothing is
    said: in NUTRITION 26 of 28 warnings were of that kind. The same rule in
    R (.priority_aside_chosen) and Stata (_unicef_prefer_priority).
    """
    if aside.empty:
        return aside
    rows = pd.concat([kept.assign(_sp_id=-1), aside.assign(_sp_id=range(len(aside)))],
                     ignore_index=True)
    with warnings.catch_warnings():
        # circa's own warnings were said on the rows kept
        warnings.simplefilter("ignore")
        if circa_targets is not None and "period" in rows.columns:
            rows = _apply_circa(rows, circa_targets, extra)
        elif year_list is not None and "period" in rows.columns:
            rows = rows[rows["period"].isin(year_list)]
        if dropna and "value" in rows.columns:
            rows = rows.dropna(subset=["value"])
        if mrv is not None and mrv > 0 and "iso3" in rows.columns and "period" in rows.columns:
            rows = _apply_mrv(rows, mrv, extra)
        if latest and "iso3" in rows.columns and "period" in rows.columns:
            rows = _apply_latest(rows, extra)
    chosen = set(rows["_sp_id"]) - {-1}
    return aside[[i in chosen for i in range(len(aside))]]


def _source_priority_used(aside: pd.DataFrame, result: pd.DataFrame, extra=()) -> List[Dict[str, str]]:
    """The source_priority_used warnings (spec warning_codes; #480): for the
    rows _prefer_priority_source set aside that the plain choice would have
    returned (_priority_aside_chosen) whose series and calendar year are in
    the result (the year chosen), one per indicator, in code order:
    "<ind>: a source with data_source_priority 1 was used over another in
    the same year for <k> of <n> countries" (n: the countries returned). The
    hint lists, per country and year, the sources set aside and the ones
    used ("PAK 2018: Pakistan NNS 2018 -> Pakistan DHS 2017-18"; periods
    where there is no data_source), at most 20 items, then "and N more".
    Said as a UserWarning. The same rule and words in R
    (.source_priority_used) and Stata (_unicef_prefer_priority).
    """
    if aside.empty or result.empty or "period" not in result.columns:
        return []
    key = [k for k in _series_key(aside, extra) if k in result.columns]
    used = result.assign(_year=pd.to_numeric(result["period"], errors="coerce") // 1)
    used = used[pd.to_numeric(used.get("data_source_priority"), errors="coerce") == 1]
    aside = aside.assign(_year=pd.to_numeric(aside["period"], errors="coerce") // 1)
    hits = aside.merge(used[key + ["_year"]].drop_duplicates(), on=key + ["_year"], how="inner")
    if hits.empty:
        return []
    # The sources used are those of the same series and year, not of
    # another sex or age of that country (review of #484; as Stata)
    used = used.merge(hits[key + ["_year"]].drop_duplicates(), on=key + ["_year"], how="inner")

    def _label(rows):
        if "data_source" in rows.columns:
            vals = rows["data_source"].dropna().astype(str).unique()
        else:
            vals = [_fmt_period(p) for p in rows["period"].dropna().unique()]
        return "/".join(sorted(vals))

    out = []
    ind_col = "indicator" if "indicator" in hits.columns else None
    for ind in (sorted(hits[ind_col].dropna().unique()) if ind_col else [None]):
        sub = hits[hits[ind_col] == ind] if ind_col else hits
        res = result[result[ind_col] == ind] if ind_col else result
        u = used[used[ind_col] == ind] if ind_col else used
        items = []
        for (iso, yr), g in sub.groupby(["iso3", "_year"], sort=True):
            k = u[(u["iso3"] == iso) & (u["_year"] == yr)]
            items.append(f"{iso} {int(yr)}: {_label(g)} -> {_label(k)}")
        hint = "; ".join(items[:_CIRCA_HINT_CAP])
        if len(items) > _CIRCA_HINT_CAP:
            hint += f"; and {len(items) - _CIRCA_HINT_CAP} more"
        prefix = f"{ind}: " if ind is not None else ""
        message = (f"{prefix}a source with data_source_priority 1 was used over another in the "
                   f"same year for {sub['iso3'].nunique()} of {res['iso3'].nunique()} countries")
        warnings.warn(message, UserWarning, stacklevel=3)
        out.append({"code": "source_priority_used", "message": message, "hint": hint})
    return out


# The dimensions a caller can select (an option in all three languages). One
# with no _T keeps every value by design (the keep_all default), so it is not
# a no_total_served candidate: sex F and M would warn on every such indicator.
_SELECTABLE_DIMS = (
    "sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl",
    "disability_status", "education_level",
)
_NTS_CY_CAP = 5
_NTS_VALUE_CAP = 10


def _capped_list(items: List[str], cap: int) -> str:
    """items joined by ", ", at most cap of them, then "and N more"."""
    if len(items) <= cap:
        return ", ".join(items)
    return ", ".join(items[:cap]) + f", and {len(items) - cap} more"


def _no_total_served(rows: pd.DataFrame, dims, wide: bool = False) -> List[Dict[str, str]]:
    """The no_total_served warnings (spec warning_codes; #470): one per
    indicator and dimension D when two returned rows share country, period,
    indicator and every other dimension and differ only in D, a dimension of
    the served dataflow that holds no _T and that no option selects
    (data_source, service_type, vaccine, ...). data_source is a candidate
    also where it is an attribute (most dataflows): two sources in one
    country-year always need a choice, after latest, mrv and circa too
    (#473). A D with one value per country-year (one survey a year, the
    usual case) raises nothing.

    Message: "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2
    values". Hint: the values in the split rows and the country-years, at
    most 10 and 5 ("and N more"), and how to keep one. Said as a
    UserWarning. The same rule and words in R (.no_total_served) and Stata
    (_unicef_no_total).

    Args:
        rows: the rows returned, after latest/mrv/circa, before a wide layout
        dims: the served dataflows' dimensions, lower case
            (_dataflow_dimensions); none (no schema): only data_source
        wide: a wide format was asked for: for data_source the hint adds
            that the layout keeps one row per source there (#476 D3)
    """
    out: List[Dict[str, str]] = []
    if (rows is None or rows.empty
            or "iso3" not in rows.columns or "period" not in rows.columns):
        return out
    candidates = [d for d in dims
                  if d not in _SELECTABLE_DIMS and d != "unit_measure" and d in rows.columns]
    # data_source, a dimension in three dataflows and an attribute in the
    # rest: two sources in one country-year always need a choice (#473)
    if _NOT_A_SERIES_DIM in rows.columns and _NOT_A_SERIES_DIM not in candidates:
        candidates.append(_NOT_A_SERIES_DIM)
    if not candidates:
        return out
    key = _series_key(rows, dims)
    if _NOT_A_SERIES_DIM in rows.columns:
        key.append(_NOT_A_SERIES_DIM)
    ind_col = "indicator" if "indicator" in rows.columns else None
    groups = rows.groupby(ind_col, sort=True) if ind_col else [(None, rows)]
    for ind, sub in groups:
        for d in candidates:
            held = sub[sub[d].notna() & (sub[d].astype(str) != "")]
            values = held[d].astype(str)
            if values.nunique() < 2 or (values == "_T").any():
                continue
            # Every other dimension and the period; as text, with a missing
            # value a key like any other (pandas 3's astype(str) keeps it
            # missing, and groupby would drop the row).
            by = [c for c in key if c != d] + ["period"]
            keys = held[by].apply(lambda col: col.map(lambda v: "\x00" if pd.isna(v) else str(v)))
            n_values = values.groupby([keys[c] for c in by], sort=False,
                                      dropna=False).transform("nunique")
            split = held[n_values >= 2]
            if split.empty:
                continue
            counts = n_values[n_values >= 2]
            k_min, k_max = int(counts.min()), int(counts.max())
            country_years = (split[["iso3", "period"]].drop_duplicates()
                             .sort_values(["iso3", "period"]))
            n_cy = len(country_years)
            k_txt = str(k_max) if k_min == k_max else f"{k_min} to {k_max}"
            prefix = f"{ind}: " if ind else ""
            message = (f"{prefix}{d} has no total; {n_cy} country-year"
                       f"{'' if n_cy == 1 else 's'} {'has' if n_cy == 1 else 'have'} "
                       f"{k_txt} values")
            cy_items = [f"{iso} {_fmt_period(p)}"
                        for iso, p in zip(country_years["iso3"], country_years["period"])]
            value_items = sorted(split[d].astype(str).unique())
            hint = (f"{d}: {_capped_list(value_items, _NTS_VALUE_CAP)} "
                    f"({_capped_list(cy_items, _NTS_CY_CAP)}); "
                    f"keep one by filtering {d} after the download")
            if wide and d == _NOT_A_SERIES_DIM:
                hint += "; the wide layout keeps one row per source for these country-years"
            warnings.warn(message, UserWarning, stacklevel=3)
            out.append({"code": "no_total_served", "message": message, "hint": hint})
    return out


# =============================================================================
# Dataflow Fallback Logic - Load from Canonical YAML
# =============================================================================

def _load_fallback_sequences() -> Dict[str, List[str]]:
    """
    Load fallback dataflow sequences from canonical YAML file.
    
    Tries multiple locations:
    1. Canonical metadata directory (parent level)
    2. Package metadata directory (if bundled)
    
    Returns:
        Dict mapping indicator prefix to list of dataflows to try
        
    Example:
        {
            'CME': ['CME', 'CME_DF_2021_WQ', 'GLOBAL_DATAFLOW'],
            'ED': ['EDUCATION_UIS_SDG', 'EDUCATION', 'GLOBAL_DATAFLOW'],
            ...
        }
    """
    fallback_file = None
    
    # Try canonical location first (parent of python/metadata/current/)
    canonical_path = Path(__file__).parent.parent.parent / 'metadata/current/_dataflow_fallback_sequences.yaml'
    if canonical_path.exists():
        fallback_file = canonical_path
    
    # Fallback to package bundled version
    if not fallback_file:
        pkg_path = Path(__file__).parent / 'metadata/current/_dataflow_fallback_sequences.yaml'
        if pkg_path.exists():
            fallback_file = pkg_path
    
    # Default fallback if no file found
    if not fallback_file:
        logger.warning("Canonical fallback sequences file not found, using defaults")
        return {
            'ED': ['EDUCATION_UIS_SDG', 'EDUCATION', 'GLOBAL_DATAFLOW'],
            'PT': ['PT', 'PT_CM', 'PT_FGM', 'GLOBAL_DATAFLOW'],
            'PV': ['CHLD_PVTY', 'GLOBAL_DATAFLOW'],
            'NT': ['NUTRITION', 'GLOBAL_DATAFLOW'],
            'DEFAULT': ['GLOBAL_DATAFLOW'],
        }
    
    try:
        with open(fallback_file, 'r', encoding='utf-8') as f:
            data = yaml.safe_load(f)
            
        if 'fallback_sequences' in data:
            return data['fallback_sequences']
        
        logger.warning(f"No 'fallback_sequences' key in {fallback_file}, using defaults")
        return {'DEFAULT': ['GLOBAL_DATAFLOW']}
        
    except Exception as e:
        logger.error(f"Error loading fallback sequences from {fallback_file}: {e}")
        return {'DEFAULT': ['GLOBAL_DATAFLOW']}


def _normalize_dataflows_field(indicators: Dict[str, dict]) -> Dict[str, dict]:
    """Coerce each indicator's ``dataflows`` field to ``list[str]`` (issue #94 / #A1).

    The on-disk metadata YAML stores single-dataflow (tier-1) indicators as a
    bare string (e.g. ``dataflows: EDUCATION_UIS_SDG``) and multi-dataflow ones
    as a list. Without coercion, downstream code that does ``dataflows[0]`` on a
    bare string gets the first *character*. This normaliser guarantees the
    in-memory contract: any indicator carrying a ``dataflows`` value exposes it
    as a list. Tier-2 indicators carry no resolvable dataflows and are left
    untouched. Mutates entries in place and returns the same dict.
    """
    for meta in indicators.values():
        if isinstance(meta, dict) and isinstance(meta.get('dataflows'), str):
            meta['dataflows'] = [meta['dataflows']]
    return indicators


def _load_indicators_metadata() -> Dict[str, dict]:
    """
    Load comprehensive indicators metadata from canonical YAML file.
    
    This provides O(1) direct lookup of the correct dataflow for each indicator,
    matching R's .INDICATORS_METADATA_YAML functionality.
    
    Tries multiple locations (in priority order):
    1. Package bundled metadata (installed package: unicefdata/metadata/current/)
    2. Dev repo: r/inst/metadata/current/
    3. Dev repo: stata/src/_/
    
    Returns:
        Dict mapping indicator code -> {dataflow: str, ...metadata}
        
    Example:
        {
            'COD_ALCOHOL_USE_DISORDERS': {
                'code': 'COD_ALCOHOL_USE_DISORDERS',
                'dataflow': 'CAUSE_OF_DEATH',
                'name': 'Alcohol use disorders',
                ...
            },
            ...
        }
    """
    import os
    
    candidates = []
    
    # Get the repository root (parent of python/)
    # python/unicefdata/core.py -> python/ -> repo_root/
    repo_root = Path(__file__).parent.parent.parent

    # Priority 1: Python package bundled metadata (installed package location)
    # Path(__file__).parent = python/unicefdata/
    pkg_meta = Path(__file__).parent / 'metadata' / 'current' / '_unicefdata_indicators_metadata.yaml'
    if pkg_meta.exists():
        candidates.append(pkg_meta)

    # Priority 2 (dev repo): r/inst/metadata/current/ — canonical cross-language source
    r_meta = repo_root / 'r' / 'inst' / 'metadata' / 'current' / '_unicefdata_indicators_metadata.yaml'
    if r_meta.exists():
        candidates.append(r_meta)

    # Priority 3 (dev repo): stata/src/_/ — Stata-side copy
    stata_path = repo_root / 'stata' / 'src' / '_' / '_unicefdata_indicators_metadata.yaml'
    if stata_path.exists():
        candidates.append(stata_path)
    
    # Try each candidate
    for candidate in candidates:
        try:
            logger.info(f"Attempting to load indicators metadata from: {candidate}")
            with open(candidate, 'r', encoding='utf-8') as f:
                data = yaml.safe_load(f)
                if data and 'indicators' in data:
                    num_indicators = len(data['indicators'])
                    logger.info(f"✅ Loaded comprehensive indicators metadata: {num_indicators} indicators from {candidate.name}")
                    return _normalize_dataflows_field(data['indicators'])
                else:
                    logger.warning(f"⚠️ File exists but has no 'indicators' key: {candidate}")
        except Exception as e:
            logger.warning(f"Error loading {candidate}: {e}. Trying next location...")
    
    # No metadata file found - will fall back to prefix-based logic
    logger.warning("No comprehensive indicators metadata found. Will use prefix-based fallback sequences only.")
    return {}


# The statuses of an indicator that is served but has no rows for the request:
# each comes with a message, given as a warning.
_CLASSIFIED_MISSES = ("country_not_found", "country_unknown",
                      "year_not_found", "year_beyond_range")


def _no_data_message(indicator: str) -> str:
    """The message of status no_data: an empty result whose cause only the
    diagnose probe could tell (spec query_status_rule). The same words in R
    and Stata (#467)."""
    return f"{indicator}: the request returned no data; diagnose tells why"


def _no_data_frame(indicator: str) -> pd.DataFrame:
    """An empty frame with status no_data, for one indicator (#467)."""
    empty = pd.DataFrame()
    empty.attrs["query_status"] = "no_data"
    empty.attrs["query_indicator"] = indicator
    empty.attrs["message"] = _no_data_message(indicator)
    return empty


def _not_served_message(indicator: str, tried) -> str:
    """The indicator_not_served warning's message, and its failed_indicators
    entry's: one of several indicators that no dataflow serves, while others
    have rows. The same words in R and Stata (#467)."""
    return (f"{indicator}: served by no dataflow (tried: {', '.join(tried)}); "
            f"the other indicators are returned")


def _partial_message(failed) -> str:
    """The message of status partial (#467). The same words in R and Stata."""
    return (f"no rows for {', '.join(failed)} "
            f"(failed_indicators gives each one's status)")


def _classify_year_miss(
    avail_years,
    countries=None,
    start_year: Optional[int] = None,
    end_year: Optional[int] = None,
    year_list: Optional[List[int]] = None,
    indicator: Optional[str] = None,
) -> Dict[str, object]:
    """Why a year-filtered result is empty, from the years the data has for
    the requested countries (all countries when none was requested).

    The same rule and words as R (.classify_year_miss) and Stata
    (_unicef_year_miss):

    - ``year_beyond_range``: every requested year is before the first year
      with data or after the last;
    - ``year_not_found``: otherwise (a gap between years with data).

    ``nearest_year`` is the year with data nearest a requested year (the
    earlier on a tie). ``available_years`` are the years with data.
    """
    avail = sorted({int(y) for y in avail_years})
    if isinstance(countries, str):
        countries = [countries]
    where = ", ".join(str(c) for c in (countries or []))
    for_where = f" for {where}" if where else ""
    prefix = f"{indicator}: " if indicator else ""

    if year_list is not None:
        targets = sorted({int(y) for y in year_list})
        lo, hi = targets[0], targets[-1]
        year_desc = ", ".join(str(y) for y in targets)
        query_year = targets

        def dist(y):
            return min(abs(y - t) for t in targets)

        beyond = bool(avail) and all(t < avail[0] or t > avail[-1] for t in targets)
    else:
        lo = int(start_year or end_year)
        hi = int(end_year or start_year)
        year_desc = str(lo) if lo == hi else f"{lo}-{hi}"
        query_year = lo if lo == hi else (lo + hi) // 2

        def dist(y):
            return max(lo - y, y - hi, 0)

        beyond = bool(avail) and (hi < avail[0] or lo > avail[-1])

    nearest = min(avail, key=lambda y: (dist(y), y)) if avail else None
    span = "" if not avail else (
        f"{avail[0]}" if avail[0] == avail[-1] else f"{avail[0]}-{avail[-1]}")
    n = len(avail)
    if beyond:
        status = "year_beyond_range"
        message = (f"{prefix}no data{for_where} in {year_desc}, which is outside "
                   f"the years with data{for_where} ({span}); the nearest is {nearest}.")
    else:
        status = "year_not_found"
        message = (f"{prefix}no data{for_where} in {year_desc}. There is data"
                   f"{for_where} in {n} other {'year' if n == 1 else 'years'} "
                   f"({span}); the nearest is {nearest}.")
    return {
        "query_status": status,
        "query_year": query_year,
        "available_years": avail,
        "nearest_year": nearest,
        "message": message,
    }


# =============================================================================
# RDM enrichment registry (Phase 2 — docs/RDM_INTEGRATION_PLAN.md)
# =============================================================================

# add_metadata options resolved from the RDM-enriched indicator registry
# (_unicefdata_indicators.yaml). Option name -> (output column, registry key).
RDM_METADATA_OPTIONS = {
    'definition': ('definition', 'definition'),
    'sector': ('sector', 'sector'),
    'domain': ('domain', 'domain'),
    'custodian': ('custodian', 'custodian'),
    'data_sources': ('data_sources', 'data_sources'),
    'sdg': ('is_sdg', 'is_sdg'),
    'unit': ('unit', 'unit'),
}

# Convenience group: add_metadata="rdm" (or a list containing "rdm")
RDM_METADATA_GROUP = ['definition', 'sector', 'domain', 'custodian', 'data_sources']

# Fields copied into df.attrs['rdm_metadata'] per queried indicator when the
# default-on rdm_metadata=True is in effect (docs/RDM_INTEGRATION_PLAN.md,
# decision #3: display/attrs enrichment on by default; columns stay opt-in).
RDM_ATTRS_FIELDS = (
    'definition', 'sector', 'domain', 'custodian',
    'data_sources', 'sdg_target', 'is_sdg',
    'sp_indicator', 'is_countdown2030', 'is_unicef_custodian',
    'rationale', 'concepts', 'computation_method', 'limitations',
)

# The long-form subset of RDM_ATTRS_FIELDS lives in the details sibling file
# (_unicefdata_indicator_details.yaml), not the main registry — sourced
# lazily via _get_indicator_details(). Values keep their two-char '\n\n'
# paragraph separators (see internal/RDM_INTEGRATION_ROADMAP.md, pass 2).
RDM_ATTRS_DETAIL_FIELDS = (
    'rationale', 'concepts', 'computation_method', 'limitations',
)

# Lazy module-level caches for the enriched registry and the long-form
# details sibling file. None = not loaded yet; reset via clear_cache().
_RDM_REGISTRY: Optional[Dict[str, dict]] = None
_INDICATOR_DETAILS: Optional[Dict[str, dict]] = None
# Reference-only RDM records (no SDMX data) - the third store the card reads.
_RDM_REFERENCE_ONLY: Optional[Dict[str, dict]] = None

# ``_metadata:`` provenance headers of the enrichment YAMLs, captured by
# _load_enrichment_yaml() on load (no second file read) and keyed by file name.
# Consumed by the indicator card's provenance block; reset via clear_cache().
_ENRICHMENT_HEADERS: Dict[str, dict] = {}


def _find_enrichment_file(filename: str) -> Optional[Path]:
    """Return the first existing copy of ``filename`` among the metadata dirs.

    Same search order the package already uses for the enriched registry
    (see ``UNICEFSDMXClient._load_indicators_metadata_for_enrichment``):

    1. Package-bundled: ``unicefdata/metadata/current/``
    2. Dev repo root: ``metadata/current/``
    3. Stata-side copy: ``stata/src/_/``
    """
    repo_root = Path(__file__).parent.parent.parent
    candidates = [
        Path(__file__).parent / 'metadata' / 'current' / filename,
        repo_root / 'metadata' / 'current' / filename,
        repo_root / 'stata' / 'src' / '_' / filename,
    ]
    for candidate in candidates:
        if candidate.exists():
            return candidate
    return None


def _load_enrichment_yaml(filename: str) -> Dict[str, dict]:
    """Load the ``indicators:`` mapping from an enrichment YAML file.

    Best-effort: returns ``{}`` when the file is missing or unreadable —
    enrichment must degrade gracefully, never error.
    """
    path = _find_enrichment_file(filename)
    if path is None:
        logger.debug(f"Enrichment file not found: {filename}")
        return {}
    try:
        with open(path, 'r', encoding='utf-8') as f:
            data = yaml.safe_load(f)
        if data and 'indicators' in data:
            header = data.get('_metadata')
            if isinstance(header, dict):
                _ENRICHMENT_HEADERS[filename] = header
            return data['indicators']
        logger.debug(f"No 'indicators' key in {path}")
    except Exception as e:
        logger.debug(f"Error loading {path}: {e}")
    return {}


def _get_rdm_registry() -> Dict[str, dict]:
    """RDM-enriched indicator registry (``_unicefdata_indicators.yaml``), cached."""
    global _RDM_REGISTRY
    if _RDM_REGISTRY is None:
        _RDM_REGISTRY = _load_enrichment_yaml('_unicefdata_indicators.yaml')
    return _RDM_REGISTRY


def _get_indicator_details() -> Dict[str, dict]:
    """Long-form RDM texts (``_unicefdata_indicator_details.yaml``), lazy + cached."""
    global _INDICATOR_DETAILS
    if _INDICATOR_DETAILS is None:
        _INDICATOR_DETAILS = _load_enrichment_yaml('_unicefdata_indicator_details.yaml')
    return _INDICATOR_DETAILS


def _get_rdm_reference_only() -> Dict[str, dict]:
    """Reference-only RDM records (``_unicefdata_rdm_reference_only.yaml``).

    Indicators that have RDM reference metadata but **no SDMX data**: they are
    unpublished in RDM, so they never reach the GLOBAL_DATAFLOW codelist the
    registry is built from, yet published indicators list them as related.
    Shipping them lets ``info()`` resolve every link the package renders
    instead of erroring (roadmap pass 3d, item 1). Each entry carries
    ``has_sdmx: false`` and fuses the short and long-form fields, because these
    codes have neither a registry row nor a details-file sibling.

    Lazy + cached; ``{}`` when the file is unavailable (older metadata vintage).
    """
    global _RDM_REFERENCE_ONLY
    if _RDM_REFERENCE_ONLY is None:
        _RDM_REFERENCE_ONLY = _load_enrichment_yaml(
            '_unicefdata_rdm_reference_only.yaml'
        )
    return _RDM_REFERENCE_ONLY


def _get_enrichment_header(filename: str = '_unicefdata_indicators.yaml') -> Dict[str, Any]:
    """Return the ``_metadata:`` provenance header of an enrichment YAML.

    Captured while the file's ``indicators:`` mapping is loaded (no extra read)
    and served from the same lazy cache, so this never triggers a reload of its
    own. Returns ``{}`` when the file is unavailable or has no header — e.g.
    when the registry cache has been substituted in tests.
    """
    if filename == '_unicefdata_indicators.yaml':
        _get_rdm_registry()
    elif filename == '_unicefdata_indicator_details.yaml':
        _get_indicator_details()
    return _ENRICHMENT_HEADERS.get(filename, {})


def _build_rdm_attrs(codes) -> Dict[str, dict]:
    """Build the ``df.attrs['rdm_metadata']`` payload for queried codes.

    Returns ``{code: {field: value, ...}, ...}`` restricted to
    ``RDM_ATTRS_FIELDS``. Short fields come from the main registry; the
    long-form ``RDM_ATTRS_DETAIL_FIELDS`` (rationale, concepts,
    computation_method, limitations) come from the details sibling file,
    lazily loaded on the first matched code and cached
    (``_get_indicator_details``) — their values keep the ``'\\n\\n'``
    paragraph separators. Graceful by construction — never an error:

    - codes without an RDM record (about 25% of the registry, e.g. ``COD_*``
      cause-of-death series) are simply omitted;
    - within a matched record, absent/None fields are dropped, so sparse
      records yield sparse entries;
    - a record whose fields are all absent contributes no entry at all.
    """
    registry = _get_rdm_registry()
    details: Optional[Dict[str, dict]] = None  # loaded lazily on first match
    payload: Dict[str, dict] = {}
    for code in codes:
        code = str(code).strip()
        record = registry.get(code)
        if not isinstance(record, dict):
            continue
        if details is None:
            details = _get_indicator_details()
        detail = details.get(code)
        if not isinstance(detail, dict):
            detail = {}
        entry: Dict[str, Any] = {}
        for field in RDM_ATTRS_FIELDS:
            value = record.get(field)
            if value is None and field in RDM_ATTRS_DETAIL_FIELDS:
                value = detail.get(field)
            if value is not None:
                entry[field] = value
        if entry:
            payload[code] = entry
    return payload


# =============================================================================
# The summary printed after a download - the same as Stata's
# =============================================================================
# A header (indicator, dataflow, name, description, observations, where to find
# the full metadata), then for each indicator with an RDM record its reference
# metadata: definition, sector, SDG target, custodian, sources, the first
# paragraph of why it matters, concepts, computation method and limitations
# (every paragraph with fullmetadata=True), and links to the full record.
# nometadata=True prints a brief header and no RDM block; rdm_metadata=False
# drops the RDM block only (Stata: nometadata, noRDMmeta, fullmetadata).

_RULE = "-" * 70
_RDM_SECTIONS = (
    ("Why it matters", "rationale"),
    ("Concepts", "concepts"),
    ("Computation method", "computation_method"),
    ("Limitations", "limitations"),
)


def _rdm_text(value) -> str:
    """A registry value as text; '' for None, NaN and 'None'."""
    if value is None:
        return ""
    text = str(value).strip()
    return "" if text in ("", "None", "nan") else text


def _wrap(text: str, first: str, rest: str, width: int = 78) -> List[str]:
    return textwrap.wrap(" ".join(text.split()), width=width,
                         initial_indent=first, subsequent_indent=rest) or [first.rstrip()]


def _paragraphs(text: str) -> List[str]:
    return [p.strip() for p in re.split(r"\n\s*\n", text) if p.strip()]


def _download_summary_lines(
    result: pd.DataFrame,
    indicators: List[str],
    dataflows: List[str],
    nometadata: bool = False,
    rdm_display: bool = True,
    fullmetadata: bool = False,
) -> List[str]:
    """The lines unicefData() prints after a download (see the note above)."""
    flow = ", ".join(dataflows) if dataflows else "?"
    n_obs = len(result)
    lines: List[str] = []
    registry = _get_rdm_registry() or {}
    single = len(indicators) == 1 and indicators[0].upper() != "ALL"
    if single:
        code = indicators[0]
        rec = registry.get(code) or {}
        tip = f'info("{code}")'
        if nometadata:
            lines += [_RULE, f"Indicator: {code} (Dataflow: {flow})", f"Observations: {n_obs}",
                      _RULE, f"  Use {tip} for detailed metadata", _RULE]
        else:
            name = _rdm_text(rec.get("name"))
            if not name and "indicator_name" in result.columns and n_obs:
                name = _rdm_text(result["indicator_name"].iloc[0])
            lines += [_RULE, f" Indicator: {code}  |  Dataflow: {flow}", _RULE,
                      f" Name:         {name}"]
            desc = _rdm_text(rec.get("description"))
            if desc:
                lines += _wrap(desc, " Description:  ", " " * 15)
            lines += [f" Observations: {n_obs}", _RULE,
                      f" Tip: {tip} for full metadata, API query, and disaggregation codes",
                      _RULE]
    else:
        what = (f"Retrieved {len(indicators)} indicators from dataflow {flow}"
                if len(indicators) > 1 else f"Retrieved data from dataflow: {flow}")
        lines += [_RULE, what, _RULE, f" Observations: {n_obs}", _RULE]

    if nometadata or not rdm_display or any(i.upper() == "ALL" for i in indicators):
        return lines

    # The RDM block, for each queried indicator present in the data
    present = indicators
    if "indicator" in result.columns:
        served = {str(c).upper() for c in result["indicator"].dropna().unique()}
        present = [i for i in indicators if i.upper() in served]
    details = None
    for code in present:
        rec = registry.get(code) or {}
        if not _rdm_text(rec.get("rdm_id")):
            continue  # no RDM record: nothing to show (about 25% of codes)
        if details is None:
            details = _get_indicator_details() or {}
        det = details.get(code) or {}
        lines += ["", f"  RDM Reference Metadata: {code}"]
        definition = _rdm_text(rec.get("definition"))
        if definition:
            definition = " ".join(definition.split())
            if len(definition) > 160:
                definition = definition[:157] + "..."
            lines += _wrap(definition, "    ", "      ")
        tax = [t for t in (_rdm_text(rec.get("sector")), _rdm_text(rec.get("domain")),
                           _rdm_text(rec.get("subdomain"))) if t]
        tax = list(dict.fromkeys(tax))
        if tax:
            lines.append(f"    Sector:    {' > '.join(tax)}")
        is_sdg = _rdm_text(rec.get("is_sdg")).lower()
        target = _rdm_text(rec.get("sdg_target"))
        if is_sdg or target:
            sdg = {"true": "yes", "false": "no"}.get(is_sdg, is_sdg)
            if target:
                sdg = (sdg + "  " if sdg else "") + f"(target {target})"
            lines.append(f"    SDG:       {sdg}")
        for label, key in (("Custodian:", "custodian"), ("Sources:", "data_sources")):
            val = _rdm_text(rec.get(key))
            if val:
                lines += _wrap(val, f"    {label:<11}", " " * 15)
        for label, key in _RDM_SECTIONS:
            text = _rdm_text(rec.get(key)) or _rdm_text(det.get(key))
            paras = _paragraphs(text) if text else []
            if not paras:
                continue
            shown = paras if fullmetadata else paras[:1]
            note = "" if fullmetadata or len(paras) == 1 else \
                f" (paragraph 1 of {len(paras)} - fullmetadata=True for all)"
            lines.append(f"    {label}{note}")
            for i, para in enumerate(shown):
                if i:
                    lines.append("")
                lines += _wrap(para, "      ", "      ")
        lines.append(f'    Tip: describe_indicator("{code}") for the full RDM record')
        lines.append(f"    RDM record: https://rdmapi.unicef.org/api/indicators/{code}")
    return lines


# The fields describe_indicator() prints, in order, with their labels: the
# same as R's unicefDescribe().
_DESCRIBE_FIELDS = (
    ("name", "Name"), ("dataflow", "Dataflow"), ("rdm_id", "RDM id"),
    ("rdm_code", "RDM code"), ("definition", "Definition"),
    ("numerator", "Numerator"), ("denominator", "Denominator"),
    ("aggregation_method", "Aggregation method"), ("sector", "Sector"),
    ("domain", "Domain"), ("subdomain", "Subdomain"),
    ("indicator_type", "Type"), ("sdg_target", "SDG target"),
    ("sp_indicator", "SP indicator"), ("custodian", "Custodian"),
    ("co_custodians", "Co-custodians"), ("data_sources", "Data sources"),
    ("tags", "Tags"), ("related_indicators", "Related indicators"),
    ("rationale", "Rationale"), ("concepts", "Concepts"),
    ("limitations", "Limitations"), ("computation_method", "Computation method"),
    ("sdg_progress_methodology", "SDG progress methodology"),
)
_DESCRIBE_FLAGS = ("is_sdg", "is_sowc", "is_covid", "is_emergency",
                   "is_countdown2030", "is_unicef_custodian")


def _print_describe(code: str, record: dict) -> None:
    """Print the record as R's unicefDescribe(verbose = TRUE) does."""
    if record.get("message"):
        print(record["message"])
    if len(record) <= 2 and "name" not in record:
        return
    rule = "=" * 78
    print("")
    print(rule)
    print(f"  {record.get('code', code)}")
    print(rule)
    for key, label in _DESCRIBE_FIELDS:
        val = record.get(key)
        if val is None or (isinstance(val, float) and val != val):
            continue
        if isinstance(val, (list, tuple)):
            val = ", ".join(str(v) for v in val)
        val = str(val)
        if not val.strip():
            continue
        print(f"  {label + ':':<24} {val}")
    flags = [f for f in _DESCRIBE_FLAGS if record.get(f) is True]
    if flags:
        print(f"  {'Classifications:':<24} {', '.join(flags)}")
    print(rule)
    print("")


def describe_indicator(
    code: str,
    save: Optional[Union[str, Path]] = None,
    generated_at: Optional[str] = None,
    format: Optional[str] = None,
    verbose: bool = True,
) -> dict:
    """Return the full reference record for an indicator, offline.

    Thin flat view over :func:`unicefdata.indicator_card.get_indicator_card` —
    the card is the single assembled source (identity, reference, long-form,
    taxonomy, classification, related, dims, links, provenance) and this
    function keeps ``describe_indicator``'s historical flat shape: the short
    record from the RDM-enriched registry (``_unicefdata_indicators.yaml``)
    merged with the long-form texts from the sibling
    ``_unicefdata_indicator_details.yaml`` (definition, rationale, concepts,
    limitations, computation method, SDG progress methodology), long text
    overriding its truncated short-record counterpart. The flat-key → card-key
    mapping is documented on
    :func:`unicefdata.indicator_card.card_to_describe`.

    Both files ship with the package — no API call is made (Phase 3 of
    ``docs/RDM_INTEGRATION_PLAN.md`` may add an opt-in ``live`` mode).

    Args:
        code: UNICEF indicator code (an RDM helix code, e.g. "CME_MRY0T4").
            Whitespace is stripped; the lookup folds case and resolves to the
            code as the store spells it (``"cme_mry0t4"`` and
            ``"trgt_2030_pv_chld_allpop_natpovl"`` both resolve).
        save: Optional path. When given, the **full card** (all sections,
            paragraphs preserved, provenance block) is also written there as a
            standalone single-indicator file — **YAML or JSON, chosen by the
            extension**: ``card.yaml`` writes YAML, ``card.json`` writes JSON,
            and both carry identical keys and values. See
            :func:`unicefdata.indicator_card.card_export`. Saving an **unknown**
            code raises ``KeyError`` and writes nothing (R ``stop()``s, Stata
            exits 111): a ``found: false`` document is not a card.
        generated_at: Optional ISO-8601 timestamp stamped into the exported
            file's ``_metadata`` block. Never auto-filled, so exports stay
            byte-reproducible.
        verbose: If True (the default), print the record - name, definition,
            sector, SDG target, custodian, sources, rationale, concepts,
            limitations, computation method - as R's ``unicefDescribe()``
            and Stata's ``unicefdata describe`` do. False returns the dict
            silently (the behaviour before 3.0.0; the tip printed after a
            download points here, and it printed nothing).
        format: ``"yaml"`` or ``"json"``, overriding what ``save``'s extension
            implies. Unknown values raise ``ValueError`` rather than falling
            back silently.

    Returns:
        dict with at least ``code``. For RDM-matched indicators: the merged
        short + long-form record (``name``, ``definition``, ``sector``,
        ``custodian``, ``is_sdg``, ``rationale``, ...). For codes without an
        RDM record (about 25% of the registry, e.g. ``COD_*`` series) or
        unknown codes: any available registry fields plus a human-readable
        ``message`` key — never an exception. ``save=`` on an unknown code is
        the one exception, and it raises ``KeyError`` before writing anything.

    Examples:
        >>> info = describe_indicator("CME_MRY0T4")
        >>> info['name']
        'Under-five mortality rate'
        >>> 'rationale' in info
        True
        >>> describe_indicator("COD_DENGUE")['message']
        "No RDM reference metadata for indicator 'COD_DENGUE'. ..."
        >>> describe_indicator("CME_MRY0T4", save="card.yaml")['code']
        'CME_MRY0T4'
        >>> describe_indicator("CME_MRY0T4", save="card.json")['code']
        'CME_MRY0T4'
    """
    from unicefdata.indicator_card import (
        card_to_describe,
        card_export,
        get_indicator_card,
    )

    card = get_indicator_card(code)
    if save is not None:
        card_export(card, save, generated_at=generated_at, format=format)
    record = card_to_describe(card)
    if verbose:
        _print_describe(code, record)
    return record


# Load fallback sequences and indicators metadata at module initialization
FALLBACK_SEQUENCES = _load_fallback_sequences()
INDICATORS_METADATA = _load_indicators_metadata()

import logging
_logger = logging.getLogger(__name__)

# Global client instance
_client = None


def clear_cache(reload: bool = True, verbose: bool = True) -> list:
    """Clear all in-memory caches across the unicefdata package.

    Resets module-level caches for fallback sequences, indicators metadata,
    the global SDMX client instance, indicator registry cache, and config
    cache. After clearing, the next API call will reload all metadata from
    YAML files (or fetch fresh from the API if file cache is stale).

    Args:
        reload: If True (default), immediately reload YAML-based caches
            (fallback sequences, indicators metadata). If False, caches
            are cleared but not reloaded until next use.
        verbose: If True (default), print what was cleared.

    Returns:
        List of cleared cache names.
    """
    global FALLBACK_SEQUENCES, INDICATORS_METADATA, _client
    global _RDM_REGISTRY, _INDICATOR_DETAILS, _RDM_REFERENCE_ONLY

    cleared = []

    # 1. Fallback sequences (core.py module-level)
    FALLBACK_SEQUENCES = {} if not reload else _load_fallback_sequences()
    cleared.append("fallback_sequences")

    # 2. Indicators metadata (core.py module-level)
    INDICATORS_METADATA = {} if not reload else _load_indicators_metadata()
    cleared.append("indicators_metadata")

    # 2b. RDM enrichment registry + long-form details (lazy; reloaded on next use),
    #     their provenance headers, and the card-store search index built on top.
    _RDM_REGISTRY = None
    _INDICATOR_DETAILS = None
    _RDM_REFERENCE_ONLY = None
    _ENRICHMENT_HEADERS.clear()
    try:
        from unicefdata.indicator_card import (
            clear_code_index,
            clear_search_index,
        )
        clear_search_index()
        clear_code_index()
    except ImportError:  # pragma: no cover - module always ships
        pass
    cleared.append("rdm_enrichment")

    # 2c. Country-aggregates store (country_aggregates.py; lazy reload on next use)
    try:
        from unicefdata.aggregates import clear_country_aggregates_cache
        clear_country_aggregates_cache()
    except ImportError:  # pragma: no cover - module always ships
        pass
    cleared.append("country_aggregates")

    # 3. Global client instance (core.py)
    _client = None
    cleared.append("sdmx_client")

    # 4. Indicator registry cache (indicator_registry.py)
    from unicefdata import indicator_registry
    indicator_registry._indicator_cache = None
    indicator_registry._cache_loaded = False
    cleared.append("indicator_registry")

    # 5. Config cache (config_loader.py)
    try:
        from unicefdata.config_loader import clear_config_cache
        clear_config_cache()
        cleared.append("config_cache")
    except ImportError:
        pass

    # 6. Per-process 404-warning dedupe set (schema_sync.py, issue #91)
    try:
        from unicefdata.schema_sync import clear_404_cache
        clear_404_cache()
        cleared.append("schema_404_warnings")
    except ImportError:
        pass

    if verbose:
        msg = f"Cleared {len(cleared)} caches: {', '.join(cleared)}"
        if reload:
            msg += " (YAML caches reloaded)"
        print(msg)

    return cleared


class _SubnationalRequired(InvalidRequestError):
    """A subnational dataflow asked for without subnational=True.

    An InvalidRequestError (R: class unicef_invalid_request; Stata: r(198)).
    With several indicators, _fetch_with_fallback catches it and skips that
    indicator with a warning, as R and Stata do.
    """

    def __init__(self, dataflow: str, indicator: str):
        self.dataflow = dataflow
        self.indicator = indicator
        super().__init__(
            f"Dataflow '{dataflow}' contains subnational data. Subnational "
            f"dataflows are restricted by default due to large data volumes. "
            f"To access this dataflow, add subnational=True: "
            f"unicefData(\"{indicator}\", dataflow=\"{dataflow}\", subnational=True)")


def _subnational_note(dataflow: str, indicator: str) -> str:
    # Printed when subnational=True reaches a subnational dataflow first (R:
    # message(); Stata: a note).
    return (f"Subnational data: dataflow '{dataflow}' ({indicator}) contains "
            f"subnational data. These datasets can be very large and may take "
            f"considerable time to download.")


def _fetch_indicator_with_fallback(
    client: UNICEFSDMXClient,
    indicator_code: str,
    dataflow: str,
    countries: Optional[List[str]] = None,
    start_year: Optional[int] = None,
    end_year: Optional[int] = None,
    sex: Optional[Union[str, List[str]]] = "_T",
    age: Optional[Union[str, List[str]]] = None,
    dim_filters: Optional[Dict[str, Union[str, List[str]]]] = None,
    max_retries: int = 3,
    tidy: bool = True,
    totals: bool = False,
    diagnose: bool = False,
    fallback_dataflows: bool = True,
    cascade_on_empty: bool = False,
    subnational: bool = False,
) -> pd.DataFrame:
    """
    Fetch indicator data with automatic dataflow fallback on 404 errors.

    The dataflows are tried in the spec's order (``resolver.resolve_dataflows``):
    an explicit dataflow, the indicator's dataflows in the shipped metadata,
    its prefix's fallback sequence, then GLOBAL_DATAFLOW.
    
    If the initial dataflow returns a 404 (Not Found), this function will
    automatically try alternative dataflows. This handles cases where the
    UNICEF API metadata reports an indicator in one dataflow but the data
    actually exists in another.
    
    Args:
        client: UNICEFSDMXClient instance
        indicator_code: UNICEF indicator code
        dataflow: An explicit dataflow, tried first; None for the resolved order
        countries: List of ISO3 country codes
        start_year: Starting year
        end_year: Ending year
        sex: Sex disaggregation
        max_retries: Number of retries per dataflow
        tidy: Whether to return cleaned data
        
    Returns:
        DataFrame with indicator data, or empty DataFrame if all attempts fail
    """
    # The dataflows to try, in the spec's order (`resolver`; one rule in
    # Python, R and Stata, checked against tests/fixtures/resolver_sequences.csv):
    # an explicit dataflow first, then the indicator's dataflows from the
    # shipped metadata, then its prefix's sequence (else DEFAULT), then
    # GLOBAL_DATAFLOW unless already listed; one only with fallback_dataflows=False
    # (#91). Until 3.1.0 an explicit dataflow went second, the prefix of a
    # code without `_` was its first two characters, and unicefData passed
    # the first indicator's dataflow in for every indicator.
    dataflows_to_try = resolve_dataflows(
        indicator_code, dataflow=dataflow, fallback=fallback_dataflows,
        metadata=INDICATORS_METADATA, sequences=FALLBACK_SEQUENCES,
    )
    # Subnational dataflows (spec `resolver.subnational`), restricted by
    # default for their size, as in R and Stata: without subnational=True, a
    # first dataflow that is subnational is an error (_SubnationalRequired, an
    # InvalidRequestError; with several indicators that one is skipped), and
    # the fallbacks leave them out. With it, a note says the download may be
    # large. Through 3.1.0 only Stata had the option.
    # Subnational dataflows left out of the walk: named in the not-found
    # error below, as in R and Stata, and otherwise only in the log (#462).
    dropped: List[str] = []
    if dataflows_to_try and is_subnational(dataflows_to_try[0]):
        if not subnational:
            raise _SubnationalRequired(dataflows_to_try[0], indicator_code)
        print(_subnational_note(dataflows_to_try[0], indicator_code))
    elif not subnational:
        dataflows_to_try, dropped = drop_subnational(dataflows_to_try)
        if dropped:
            _logger.info(
                f"Not tried for '{indicator_code}' without subnational=True: {', '.join(dropped)}")
    _logger.debug(f"Dataflows to try for {indicator_code}: {dataflows_to_try}")

    # ==========================================================================
    # TIER 3: Try all dataflows in sequence until success
    # ==========================================================================
    last_error = None
    country_miss = None  # an empty frame marked country_not_found, if any
    # An empty frame from a dataflow that has the indicator but not in the
    # requested years: returned only if no later dataflow has those years.
    year_miss = None

    def _without_years(df_attempt):
        # Fetch df_attempt again without the years and keep them here. Used
        # when the year-filtered request answered 404, and when rows came
        # back only for other countries. Returns the rows in the years, or an
        # empty frame that says why: the years (year_not_found /
        # year_beyond_range, from the requested countries' own years) or the
        # countries (country_not_found: no data in any year). As in R and
        # Stata. (4 Dec 2026: all three said "country_not_found" for
        # NT_ANT_HAZ_NE2, BGD, 2023, and BGD has data to 2022.)
        full = client.fetch_indicator(
            indicator_code=indicator_code,
            countries=countries,
            start_year=None,
            end_year=None,
            dataflow=df_attempt,
            sex_disaggregation=sex,
            age_filter=age,
            dim_filters=dim_filters,
            totals=totals,
            max_retries=1,
            return_raw=not tidy,
            dropna=False,  # as the fetch below
        )
        if full.empty and len(full.columns) == 0:
            # fetch_indicator returns a bare empty frame, with no columns,
            # when every attempt failed (a 5xx, a connection error, a reply
            # it could not parse). That is not evidence of "no data in any
            # year". (#203 review.)
            raise SDMXServerError(
                f"Fetching '{indicator_code}' from '{df_attempt}' again without "
                f"the years failed (server or connection error), so which years "
                f"have data could not be checked. Try again later."
            )
        if full.empty:
            return full
        period_col = 'period' if 'period' in full.columns else 'TIME_PERIOD'
        if period_col not in full.columns:
            return full
        years = pd.to_numeric(full[period_col].astype(str).str.slice(0, 4), errors="coerce")
        mask = pd.Series(True, index=full.index)
        if start_year:
            mask &= years >= start_year
        if end_year:
            mask &= years <= end_year
        out = full[mask].copy()
        out.attrs = dict(full.attrs)
        if out.empty:
            out.attrs.update(_classify_year_miss(
                years.dropna(), countries=countries, start_year=start_year,
                end_year=end_year, indicator=indicator_code))
            out.attrs["query_indicator"] = indicator_code
            out.attrs["query_countries"] = countries or []
        out.attrs["dataflow"] = df_attempt
        return out

    _logger.info(
        f"Will try {len(dataflows_to_try)} dataflows for '{indicator_code}': {dataflows_to_try}"
    )
    
    for df_attempt in dataflows_to_try:
        # Log fallback attempts (matching R's verbose output)
        if df_attempt != dataflows_to_try[0]:
            _logger.info(f"Trying fallback dataflow '{df_attempt}'...")

        try:
            # diagnose=True: fetch WITHOUT year filter, filter client-side.
            #   Avoids SDMX API 404 quirk on survey dataflows and enables
            #   query_status classification (available_years, nearest_year).
            # diagnose=False: pass year filters to the API (server-side).
            #   Faster — downloads only matching data, but no diagnostics.
            fetch_start = start_year if not diagnose else None
            fetch_end = end_year if not diagnose else None
            df = client.fetch_indicator(
                indicator_code=indicator_code,
                countries=countries,
                start_year=fetch_start,
                end_year=fetch_end,
                dataflow=df_attempt,
                sex_disaggregation=sex,
                age_filter=age,
                dim_filters=dim_filters,
                totals=totals,
                max_retries=max_retries,
                return_raw=not tidy,
                # Rows with no value or no period stay: dropna= is applied
                # below, on the rows returned (step 2), as in R and Stata.
                # fetch_indicator's own default (dropna=True) dropped them
                # on every call, whatever dropna= said.
                dropna=False,
            )

            if df.empty and df.attrs.get("query_status") == "filtered_to_empty":
                # The dataflow has the indicator; the caller's disaggregation
                # selection matched none of it. Another dataflow would not
                # change that, and walking the cascade ended in a misleading
                # "indicator not found" (pinned until 3 Dec 2026 as a known
                # rough edge in test_age_parameter.py).
                _logger.info(df.attrs.get("message", ""))
                return df

            if df.empty and not diagnose and df.attrs.get("query_status") == "country_not_found":
                # The dataflow serves the indicator, not for these countries.
                # Another dataflow may serve them, so the walk goes on as for
                # any empty result; if none does, this frame is the answer.
                # Before 3.0.0 the walk ended in the fallbacks' 404s and
                # raised "Indicator ... not found" for an unknown country.
                if start_year or end_year:
                    # Rows came back for other countries in the years: the
                    # requested ones may have data in other years. Only a 404
                    # is caught: a timeout or server error is not evidence of
                    # "no data in any year". (#203 review.)
                    try:
                        again = _without_years(df_attempt)
                    except SDMXNotFoundError:
                        again = None
                    if again is not None:
                        status = again.attrs.get("query_status")
                        if not again.empty or status == "filtered_to_empty":
                            return again
                        if status in ("year_not_found", "year_beyond_range"):
                            # Not in these years here: a fallback dataflow may
                            # have them, as after a 404 below. (#203 review.)
                            if year_miss is None:
                                year_miss = again
                            continue
                        if status == "country_not_found":
                            df = again
                country_miss = df
                if (start_year or end_year) and not cascade_on_empty:
                    return df
                continue

            if df.empty and not diagnose:
                # Without diagnose: empty result, no classification.
                if not (start_year or end_year):
                    # No year filter — true empty. Try next dataflow.
                    continue
                if cascade_on_empty:
                    # Caller opted into walking the cascade even with a year /
                    # country filter set. The right call for indicators whose
                    # INDICATORS_METADATA declares multiple dataflows (~48% of
                    # the registry) — the same code lives in a topic-specific
                    # dataflow AND in GLOBAL_DATAFLOW with different (country,
                    # year) coverage profiles. Closes the deferred gap in
                    # issue #91's resolution.
                    continue
                # Default: trust the server-side empty and short-circuit.
                # Preserves the v2.4.x latency-protection design from issue #91
                # — single-dataflow indicators don't walk a 5-7 step cascade
                # for legitimate empties. Documented gap for multi-dataflow
                # indicators; caller opts in via cascade_on_empty=True.
                # Status no_data (spec query_status_rule): only the diagnose
                # probe could tell why. It was a bare frame with no status,
                # so with several indicators it was in no failed_indicators
                # entry (#467).
                return _no_data_frame(indicator_code)

            if df.empty and diagnose:
                # With diagnose: classify why the result is empty.
                empty = pd.DataFrame()
                all_countries = set()
                try:
                    df_probe = client.fetch_indicator(
                        indicator_code=indicator_code,
                        countries=None,
                        start_year=None,
                        end_year=None,
                        dataflow=df_attempt,
                        sex_disaggregation=sex,
                        age_filter=age,
                        max_retries=1,
                        return_raw=True,
                    )
                    if not df_probe.empty:
                        ref_col = 'REF_AREA' if 'REF_AREA' in df_probe.columns else 'iso3'
                        if ref_col in df_probe.columns:
                            all_countries = set(df_probe[ref_col].unique())
                except Exception:
                    pass

                # Common attrs for all empty statuses
                empty.attrs["query_indicator"] = indicator_code
                empty.attrs["query_countries"] = countries or []
                if start_year or end_year:
                    empty.attrs["query_year"] = start_year or end_year

                if all_countries:
                    sample = sorted(all_countries)[:20]
                    empty.attrs["query_status"] = "country_not_found"
                    empty.attrs["available_countries"] = sample
                    empty.attrs["message"] = _empty_message(
                        "country_not_found", indicator_code, countries)
                    _logger.info(empty.attrs["message"])
                else:
                    empty.attrs["query_status"] = "indicator_not_found"
                    empty.attrs["message"] = (
                        f"Indicator '{indicator_code}' returned no data from "
                        f"dataflow '{df_attempt}'."
                    )
                return empty

            # diagnose=True: apply year filter client-side
            if diagnose and (start_year or end_year):
                period_col = 'period' if 'period' in df.columns else 'TIME_PERIOD'
                if period_col in df.columns:
                    df_pre_filter = df.copy()

                    years = pd.to_numeric(
                        df[period_col].astype(str).str.slice(0, 4),
                        errors="coerce",
                    )
                    mask = pd.Series(True, index=df.index)
                    if start_year:
                        mask &= years >= start_year
                    if end_year:
                        mask &= years <= end_year
                    df = df[mask]

                    if df.empty:
                        years_pre = pd.to_numeric(
                            df_pre_filter[period_col].astype(str).str.slice(0, 4),
                            errors="coerce",
                        )
                        avail = sorted(years_pre.dropna().unique())
                        avail_years = [int(y) for y in avail]
                        df.attrs.update(
                            _classify_year_miss(
                                avail_years=avail_years,
                                countries=countries,
                                start_year=start_year,
                                end_year=end_year,
                                indicator=indicator_code,
                            )
                        )
                        df.attrs["query_indicator"] = indicator_code
                        df.attrs["query_countries"] = countries or []
                        _logger.info(df.attrs["message"])
                        return df

            if df_attempt != dataflows_to_try[0]:
                _logger.info(
                    f"Successfully fetched '{indicator_code}' using fallback "
                    f"dataflow '{df_attempt}' (primary '{dataflows_to_try[0]}' failed)"
                )
            if diagnose:
                df.attrs["query_status"] = "ok"
            df.attrs["dataflow"] = df_attempt
            return df

        except SDMXNotFoundError as e:
            # diagnose=False with year filters: the SDMX API returns 404 for
            # valid survey-based indicators when the specific country+year has
            # no data. Retry once without year filters before giving up.
            if not diagnose and (start_year or end_year) and fetch_start is not None:
                _logger.info(
                    f"404 with year filter on '{df_attempt}' — retrying without "
                    f"period params (survey dataflow quirk)"
                )
                try:
                    again = _without_years(df_attempt)
                except SDMXNotFoundError:
                    # Fall through to the next dataflow. Other failures
                    # (timeout, server error) propagate. (#203 review.)
                    again = None
                if again is not None:
                    status = again.attrs.get("query_status")
                    if not again.empty or status == "filtered_to_empty":
                        return again
                    if status in ("year_not_found", "year_beyond_range"):
                        # Not in these years here: a fallback dataflow may
                        # have them (as in R, #201 review).
                        if year_miss is None:
                            year_miss = again
                        continue
                    if status == "country_not_found":
                        country_miss = again
                        continue

            last_error = e
            if df_attempt != dataflows_to_try[-1]:
                _logger.debug(
                    f"Dataflow '{df_attempt}' returned 404 for '{indicator_code}', "
                    f"trying next dataflow..."
                )
            continue

        except Exception as e:
            # For non-404 errors, don't try alternatives (fatal errors)
            _logger.error(f"Error fetching '{indicator_code}': {e}")
            raise

    # A dataflow served the indicator, none in the requested years.
    if year_miss is not None:
        return year_miss

    # A dataflow served the indicator, none for these countries.
    if country_miss is not None:
        return country_miss

    # The server answers 404 for an indicator it does not have: an error, as
    # in R (an error of class unicef_not_found) and Stata (r(677)).
    tried_str = ", ".join(dataflows_to_try)
    not_tried = (f"  Not tried without subnational=True: {', '.join(dropped)}\n"
                 if dropped else "")
    if last_error:
        error_msg = (
            f"Not Found (404): Indicator '{indicator_code}' not found in any dataflow.\n"
            f"  Tried dataflows: {tried_str}\n"
            f"{not_tried}"
            f"  Browse available indicators at: https://data.unicef.org/"
        )
        _logger.error(error_msg)
        err = SDMXNotFoundError(
            error_msg,
            code=indicator_code,
            # The primary dataflow actually attempted is the first in the
            # (metadata-first) cascade, which may differ from the requested
            # `dataflow` arg — report what was tried first (Copilot #105).
            dataflow=(dataflows_to_try[0] if dataflows_to_try else dataflow),
            tried_fallbacks=dataflows_to_try,
            last_url=getattr(client, "_last_url", None),
        )
        # The subnational dataflows left out, for the hint of the
        # indicator_not_served warning when other indicators have rows (#467)
        err.not_tried = list(dropped)
        raise err from last_error

    # Every dataflow answered, none with a row: no_data, as the spec's
    # query_status_rule says (indicator_not_found needs the diagnose probe,
    # which returns above). It was indicator_not_found, with the "Not Found
    # (404)" message of the error above, which says the opposite (#467).
    return _no_data_frame(indicator_code)


def _fetch_with_fallback(
    indicators: List[str],
    dataflow: str,
    countries: Optional[List[str]] = None,
    start_year: Optional[int] = None,
    end_year: Optional[int] = None,
    sex: Optional[Union[str, List[str]]] = "_T",
    age: Optional[Union[str, List[str]]] = None,
    dim_filters: Optional[Dict[str, Union[str, List[str]]]] = None,
    max_retries: int = 3,
    tidy: bool = True,
    totals: bool = False,
    diagnose: bool = False,
    fallback_dataflows: bool = True,
    cascade_on_empty: bool = False,
    subnational: bool = False,
) -> pd.DataFrame:
    """
    Fetch multiple indicators using get_sdmx() with fallback logic.

    Iterates over the indicator list, fetches each via _fetch_indicator_with_fallback,
    and applies the dataflow fallback mechanism.
    
    Args:
        indicators: List of indicator codes
        dataflow: Primary dataflow to try
        countries: ISO3 country codes to filter
        start_year: Starting year
        end_year: Ending year
        sex: Sex disaggregation
        max_retries: Number of retries per dataflow
        tidy: Whether to return cleaned data
        
    Returns:
        Combined DataFrame with all indicator data
    """
    global _client
    
    # Lazy initialization of client
    if _client is None:
        _client = UNICEFSDMXClient()
    
    def _fetch_one(ind):
        return _fetch_indicator_with_fallback(
            client=_client,
            indicator_code=ind,
            dataflow=dataflow,
            countries=countries,
            start_year=start_year,
            end_year=end_year,
            sex=sex,
            age=age,
            dim_filters=dim_filters,
            max_retries=max_retries,
            tidy=tidy,
            totals=totals,
            diagnose=diagnose,
            fallback_dataflows=fallback_dataflows,
            cascade_on_empty=cascade_on_empty,
            subnational=subnational,
        )

    dfs = []
    # Several indicators: each one with no rows has an entry here, keyed by
    # its code, holding its own envelope (query_status, message, ...): a year
    # or country miss, no_data, indicator_not_served (no dataflow serves it)
    # or subnational_required (skipped). With rows, the call's status is then
    # partial, on every call, in all three languages (spec statuses.partial;
    # #467). Until 3.1.0 only with diagnose, and an indicator no dataflow
    # served stopped the call and lost the others' rows.
    failed_indicators = {}  # {indicator_code: {status attrs}}
    several = len(indicators) > 1
    # Several indicators: one whose first dataflow is subnational, without
    # subnational=True, is skipped with a warning (R: a warning; Stata: a
    # note); one alone is the error. (Spec resolver.subnational.)
    skipped_subnational = []
    # Several indicators: those no dataflow serves (their SDMXNotFoundError).
    # With rows from the others, each is a warning indicator_not_served and
    # the rows are returned; with none, the not-found error names them all
    # (#467). One indicator alone is the error, as before.
    not_served: Dict[str, SDMXNotFoundError] = {}
    # The warnings of the indicators with no rows (indicator_not_served,
    # subnational_required), in indicator order, ahead of the others: the
    # same order in R and Stata (#467).
    missing_warnings: List[Dict[str, str]] = []
    found = []
    for ind in indicators:
        try:
            df = _fetch_one(ind)
        except _SubnationalRequired as exc:
            if not several:
                raise
            message = (f"Skipping {ind}: subnational dataflow {exc.dataflow} "
                       f"requires subnational=True")
            warnings.warn(message, UserWarning, stacklevel=3)
            skipped_subnational.append(ind)
            failed_indicators[ind] = {"query_status": "subnational_required",
                                      "query_indicator": ind, "message": message}
            missing_warnings.append({"code": "subnational_required", "message": message,
                                     "hint": f"add subnational=True to fetch {exc.dataflow}"})
            continue
        except SDMXNotFoundError as exc:
            if not several:
                raise
            not_served[ind] = exc
            message = _not_served_message(ind, exc.tried_fallbacks)
            not_tried = getattr(exc, "not_tried", None) or []
            failed_indicators[ind] = {"query_status": "indicator_not_served",
                                      "query_indicator": ind, "message": message,
                                      "tried_dataflows": list(exc.tried_fallbacks)}
            missing_warnings.append({
                "code": "indicator_not_served", "message": message,
                "hint": (f"not tried without subnational=True: {', '.join(not_tried)}"
                         if not_tried else "")})
            continue
        # The warning codes of every indicator, in order, with rows or not:
        # a code not served that empties one indicator is said too (#468).
        found.extend(df.attrs.get("warnings") or [])
        if not df.empty:
            dfs.append(df)
        else:
            # Every empty frame says why (no_data when nothing else does)
            if not df.attrs.get("query_status"):
                df = _no_data_frame(ind)
            failed_indicators[ind] = df.attrs.copy()

    # With several indicators, why each one with no rows has none (its year
    # or country status), for unicefData() to warn about one by one, whether
    # or not the others have data - as R warns and Stata notes for each. Only
    # the last indicator's reason was given, and only when none had data.
    # (#204 parity cases C15-C18.)
    missing_notes = []
    if len(indicators) > 1:
        missing_notes = [
            attrs["message"] for attrs in failed_indicators.values()
            if attrs.get("message") and attrs.get("query_status") in _CLASSIFIED_MISSES
        ]

    if not dfs and several and len(skipped_subnational) == len(indicators):
        # Every indicator was skipped: none was requested.
        raise InvalidRequestError(
            f"Every indicator requested uses a subnational dataflow first "
            f"({', '.join(skipped_subnational)}). Subnational dataflows are "
            f"restricted by default due to large data volumes. To access them, "
            f"add subnational=True.")

    if not dfs and not_served:
        # No rows from any indicator, and one or more no dataflow serves: the
        # not-found error, naming each of them (R: unicef_not_found; Stata:
        # r(677)). The others' reasons are warned first, as R warns and
        # Stata notes them before the error (#467; DL-24 d, #204 review).
        for note in missing_notes:
            warnings.warn(note, UserWarning, stacklevel=3)
        first = next(iter(not_served.values()))
        err = SDMXNotFoundError(
            f"Not Found (404): no dataflow serves {', '.join(not_served)}.\n"
            + "\n".join(str(e) for e in not_served.values()),
            code=first.code, dataflow=first.dataflow,
            tried_fallbacks=first.tried_fallbacks, last_url=first.last_url)
        # Every indicator no dataflow serves (code is the first)
        err.not_served = list(not_served)
        raise err from first

    if not dfs:
        # No indicator has rows, and each is served: the result is empty with
        # the last one's status (skipped subnational ones aside: they were
        # not requested), as R and Stata return it.
        if failed_indicators:
            served = [k for k, v in failed_indicators.items()
                      if v.get("query_status") != "subnational_required"]
            last_key = (served or list(failed_indicators))[-1]
            empty = pd.DataFrame()
            empty.attrs.update(failed_indicators[last_key])
            if several:
                empty.attrs["failed_indicators"] = failed_indicators
            if missing_notes:
                empty.attrs["missing_notes"] = missing_notes
            empty.attrs.pop("warnings", None)
            if missing_warnings or found:
                empty.attrs["warnings"] = missing_warnings + found
            return empty
        return _no_data_frame(indicators[0])

    flows = list(dict.fromkeys(d.attrs.get("dataflow") for d in dfs if d.attrs.get("dataflow")))
    # Read before concat, which keeps attrs only when every frame has the same.
    notes = [d.attrs["defaults_note"] for d in dfs if d.attrs.get("defaults_note")]
    result = pd.concat(dfs, ignore_index=True)
    # The dataflows that served the data (after any fallback), for the
    # summary unicefData() prints.
    result.attrs["dataflows"] = flows
    result.attrs.pop("defaults_note", None)
    result.attrs.pop("warnings", None)
    # Each indicator no dataflow serves, said now that the others have rows
    # (R: a warning; Stata: a note) (#467)
    for w in missing_warnings:
        if w["code"] == "indicator_not_served":
            warnings.warn(w["message"], UserWarning, stacklevel=3)
    if missing_warnings or found:
        result.attrs["warnings"] = missing_warnings + found
    if notes:
        # One per indicator; unicefData() issues them as DefaultsAppliedWarning.
        result.attrs["defaults_notes"] = notes
    if missing_notes:
        result.attrs["missing_notes"] = missing_notes
    # On every call, with or without diagnose (#467)
    for key in ("query_status", "message", "failed_indicators"):
        result.attrs.pop(key, None)
    if failed_indicators:
        result.attrs["query_status"] = "partial"
        result.attrs["message"] = _partial_message(failed_indicators)
        result.attrs["failed_indicators"] = failed_indicators
    else:
        result.attrs["query_status"] = "ok"
    return result


# =============================================================================
# Low-level get_sdmx() function - matching R API
# =============================================================================




# =============================================================================
# Unified unicefData() function - Primary API
# =============================================================================

def unicefData(
    indicator: Union[str, List[str]],
    countries: Optional[List[str]] = None,
    year: Union[int, str, List[int], Tuple[int, int], None] = None,
    dataflow: Optional[str] = None,
    sex: Optional[Union[str, List[str]]] = SEX_DEFAULT,
    # Keyword-only from here on. `age` is new in this release and sits between
    # `sex` and the disaggregation kwargs, so a caller passing them positionally
    # would silently bind e.g. wealth_quintile="Q1" to age= and get the wrong
    # data back with no error. A TypeError is the better failure.
    *,
    age: Optional[Union[str, List[str]]] = None,
    wealth: Optional[Union[str, List[str]]] = None,
    wealth_quintile: Optional[Union[str, List[str]]] = None,
    residence: Optional[Union[str, List[str]]] = None,
    maternal_edu: Optional[Union[str, List[str]]] = None,
    education_level: Optional[Union[str, List[str]]] = None,
    disability: Optional[Union[str, List[str]]] = None,
    disability_status: Optional[Union[str, List[str]]] = None,
    totals: bool = False,
    tidy: bool = True,
    country_names: bool = True,
    max_retries: int = 3,
    fallback_dataflows: bool = True,
    cascade_on_empty: bool = False,
    subnational: bool = False,
    # NEW: Post-production options
    format: str = "long",
    pivot: Optional[Union[str, List[str]]] = None,
    latest: bool = False,
    circa: bool = False,
    add_metadata: Optional[Union[str, List[str]]] = None,
    dropna: bool = False,
    simplify: bool = False,
    mrv: Optional[int] = None,
    raw: bool = False,
    ignore_duplicates: bool = False,
    keep_duplicates: bool = False,
    diagnose: bool = False,
    rdm_metadata: bool = True,
    nometadata: bool = False,
    fullmetadata: bool = False,
    quiet: bool = False,
) -> pd.DataFrame:
    """
    Fetch UNICEF indicator data from SDMX API.
    
    This is the primary function for downloading indicator data. It provides
    a simple, consistent interface matching the R package's unicefData().
    
    Args:
        indicator: Indicator code(s). Single string or list of codes.
            Examples: "CME_MRY0T4" (under-5 mortality), "NT_ANT_HAZ_NE2_MOD" (stunting)
        countries: ISO 3166-1 alpha-3 country codes. If None, fetches all countries.
            Examples: ["ALB", "USA", "BRA"]
        year: Year specification. Supports multiple formats:
            - None: All available years (default)
            - int: Single year (e.g., 2020)
            - str range: "2015:2023" for years 2015-2023
            - str list: "2015,2018,2020" for non-contiguous years
            - tuple: (2015, 2023) equivalent to "2015:2023"
            - list: [2015, 2018, 2020] equivalent to "2015,2018,2020"
        dataflow: SDMX dataflow ID. If None, auto-detected from indicator.
            Examples: "CME", "NUTRITION", "EDUCATION_UIS_SDG"
        Selecting disaggregations (sex, age, wealth, residence, maternal_edu,
        education_level, disability) - the same rule in R and Stata:
            - one code: "Q1"; several: ["Q1", "Q5"], "Q1+Q5", "Q1 Q5" or
              "Q1,Q5"; codes match in any case;
            - "ALL": every value served, the total included;
            - requested codes that are not served are dropped with a warning
              listing the values that are; if none is served the result is
              empty (0 rows). A total "_T" that is not served behaves like
              the default and keeps everything;
            - a dimension the indicator does not have is ignored, with a
              warning.
        Defaults (no selection) - the same rule in R and Stata:
            - each dimension keeps its total "_T" wherever "_T" is served,
              whatever the indicator metadata says;
            - where "_T" is not served, age takes the first served of
              "Y0T4", "Y0T14", "Y0T17", "Y15T49", "ALLAGE"; disability
              takes "PD" (persons without disabilities); any other
              dimension keeps every value;
            - dimensions with no option of their own (head_of_house,
              ethnic_group, ...) follow the same rule;
            - a default only ever keeps values that are served, so it never
              empties a result; when it leaves other values out, a note
              names the dimension, the value kept and the others;
            - raw=True applies no default.
        sex: Sex disaggregation filter.
            "_T" = Total (default), "F" = Female, "M" = Male,
            ["F", "M"] or "F+M" = both, "ALL" or None = every value.
        age: Age disaggregation filter. None (default) applies the age
            default above ("_T", else the first served of "Y0T4", "Y0T14",
            "Y0T17", "Y15T49", "ALLAGE", else every age); pass an SDMX AGE code (e.g.
            "Y0T14", "Y15T19") or several to pin to those age bands, or
            "ALL" to skip the default and keep every AGE row
            (mirrors Stata's `wide(age)`). When `pivot` includes "age" and
            no explicit `age` is given, this is auto-promoted to "all" so
            the pivot has multiple rows to widen.
        wealth: Canonical short spelling of wealth_quintile (alignment plan
            G1) - the name shared with R and Stata. Pass one or the other,
            not both.
        wealth_quintile: First-class wealth-quintile filter (e.g. "Q1",
            ["Q1", "Q5"], "ALL"). If None (default), the total "_T" where
            served, else every value. (#C4)
        maternal_edu: First-class maternal-education filter on the
            MATERNAL_EDU_LVL dimension (the name shared with R and Stata).
            Distinct from education_level, which filters the separate
            EDUCATION_LEVEL dimension. If None (default), the total "_T"
            where served, else every value.
        residence: First-class residence filter (e.g. "U" urban, "R" rural,
            "U+R", "ALL"). The words "URBAN", "RURAL" and "TOTAL" (any case)
            mean U, R and _T. If None (default), the total "_T" where
            served, else every value. (#C4)
        education_level: First-class education-level filter. If None (default),
            the total "_T" where served, else every value (case E01). (#C4)
        disability: Canonical short spelling of disability_status (alignment
            plan G2) - the name shared with R and Stata. Pass one or the
            other, not both.
        disability_status: First-class disability-status filter. If None
            (default), the total "_T" where served, else "PD" (persons
            without disabilities), else every value. (#C4)
            Use `dimensions_for(code)` to see the values an indicator has.
        totals: If True, explicitly append `_T` for each known dimension using
            schema to ensure totals across all dimensions (analogous to Stata's
            efficient filter). Default False.
        tidy: If True, returns cleaned DataFrame with standardized columns.
            If False, returns raw API response.
        country_names: If True, adds country name column (requires tidy=True).
        max_retries: Number of retry attempts on network failure.
        fallback_dataflows: If True (default), walk the metadata + prefix-based
            fallback dataflow chain when the primary dataflow 404s/empties. Set
            False to try ONLY the explicit/resolved dataflow and stop — avoids the
            5-7 request cascade (latency + log noise) for high-throughput callers
            who already know the right dataflow (#91).
        cascade_on_empty: If True, keep walking the fallback cascade even when the
            current attempt returned an empty result (200 OK, no rows) with a year
            or country filter set. Default False preserves the v2.4.x latency-
            protection design from #91 — single-dataflow indicators don't walk
            a 5-7 step cascade for legitimate empties. Set True for the ~48% of
            the registry where the same indicator code lives in multiple data-
            flows with different (country, year) coverage profiles (e.g. CME has
            ``['CME', 'GLOBAL_DATAFLOW']`` and the topic-specific CME dataflow
            may not have older / less-common slices that GLOBAL_DATAFLOW carries).
            Adds +1 to +N SDMX round-trips per affected query when the topic-
            specific dataflow is empty; per-request caching keeps repeated
            queries near-free. Closes the deferred gap acknowledged in #91's
            resolution ("200 + empty with a year filter still doesn't walk —
            rare; changing it risks legit fallback resolution").

            ⚠ When ``start_year``, ``end_year``, or ``countries`` is set and the
            current dataflow returns empty, the cascade short-circuits by
            default. Pass cascade_on_empty=True if the indicator's coverage
            differs across dataflows.
        subnational: If True, allow the subnational dataflows (ids ending
            _SUBNAT, _SUB or _SUBNATIONAL, or containing _SUBNAT_, such as
            EDUCATION_FLS_SUBNATIONAL or CME_SUBNATIONAL); a note says the
            download may be large. Default False: they are restricted for
            their size. A subnational dataflow named in dataflow=, or resolved
            first for the indicator, raises InvalidRequestError (with several
            indicators, that indicator is skipped with a warning), and the
            fallbacks leave them out. Through 3.1.0 only Stata had it. R: subnational = TRUE;
            Stata: subnational.
        raw: If True, return the data with the columns as the API serves
            them (REF_AREA, TIME_PERIOD, SEX, ...), with no default applied:
            every value of a dimension you do not select is kept. countries,
            the years and the selections you pass (sex, age, wealth, ...)
            still apply, as in R and Stata; before 3.0.0 raw=True ignored
            them. A year or a range applies; a list of two or more years,
            circa, latest and mrv do not take raw=True and raise
            InvalidRequestError, in all three languages (#277). Default is
            False (clean, standardized output matching R).
        
        # Post-production options:
        format: Output format (spec returns.modes). No wide format merges
            observations: every wide format carries geo_type right after
            country, and a disaggregation dimension with more than one value
            in the result stays an id column (plan step W1).
            - "long" (default): One row per observation
            - "wide": Years as columns. Id columns: iso3, country, geo_type,
              the country columns, indicator when several are requested, and
              each dimension with more than one value
            - "wide_indicators": Indicators as columns, also for one
              indicator. Id columns: iso3, country, geo_type, period, the
              country columns, and each dimension with more than one value
            - "wide_dimensions": The dimensions in pivot= as columns
              (value_<code>; the codes joined by _ for several). Id columns:
              iso3, country, geo_type, period, indicator, the country
              columns, and every other dimension present
            - "wide_attributes": the former name of "wide_dimensions", kept
              as an alias
            Two rows for one cell that are not the same observation raise
            InvalidRequestError naming the cells; format="long" returns them.
        pivot: For format="wide_dimensions", the dimension(s) to pivot: any
            dimension of the result, by its canonical name.
            - Single dimension: pivot="sex"
            - Compound: pivot=["sex", "wealth_quintile"]
            - An attribute (obs_status, unit, ...) or a dimension the result
              does not hold raises InvalidRequestError
        latest: If True, keep only the most recent non-missing value of each
            series: a country, an indicator and its dimension values but
            data_source (sex="ALL" keeps one row per sex). The year may differ
            by series. Two sources in the latest year are both kept, with the
            no_total_served warning: choose one after the download (#473).
            Useful for cross-sectional analysis.
        circa: If True, for each specified year find the closest available data point.
            When exact years aren't available, returns observations with periods
            closest to the requested year(s). Different countries may have different
            actual years. Only applies when specific years are requested.
            Example: year=2015, circa=True might return 2014 data for Country A
            and 2016 data for Country B if 2015 isn't available.
        add_metadata: Metadata columns to add — a list of option names, or a
            bare string (e.g. add_metadata="rdm"). Options:
            Country-level options, resolved offline from the shipped
            country-aggregates store (Country-and-Region-Metadata ETL;
            missing for aggregate rows). Each classification key adds its
            label column and a "<key>_code" companion holding the aggregate
            code (region_code = "UNICEF_SSA", income_group_code = "WB_LMI"):
            - "region": UNICEF reporting region, top level (EAP, ECA, LAC,
              MENA, NA, SA, SSA) - alias "reporting_region"
            - "programme_region": UNICEF programme region / regional office
              (EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO)
            - "income_group": World Bank income level (current classification)
            - "continent": Continent name (six continents, from UNSD M49)
            - "wb_region": World Bank region
            - "who_region": WHO region
            - "sids", "ldc", "lldc": boolean UNSD list flags (Small Island
              Developing States, Least Developed, Land Locked Developing)
            Indicator-level options:
            - "indicator_name": Full indicator name
            - "indicator_category": Indicator category (CME, NUTRITION, etc.)
            RDM-enriched options, resolved offline from the shipped RDM
            indicator registry (NaN when the indicator has no RDM record —
            about 25% of the registry; see describe_indicator()):
            - "definition": Indicator definition
            - "sector": DAIU technical sector
            - "domain": DAIU technical domain
            - "custodian": Custodian agency
            - "data_sources": Data sources (semicolon-joined)
            - "sdg": adds boolean is_sdg column (SDG-linked indicator flag)
            - "unit": indicator-registry unit of measure (NaN when the
              registry has no unit for the indicator)
            - "rdm": convenience group = ["definition", "sector", "domain",
              "custodian", "data_sources"]
            Example: add_metadata=["region", "income_group", "definition"]
        rdm_metadata: If True (default), attach RDM indicator reference
            metadata as ``df.attrs['rdm_metadata']`` — a dict keyed by
            queried indicator code, each entry carrying whichever of
            ``definition``, ``sector``, ``domain``, ``custodian``,
            ``data_sources``, ``sdg_target``, ``is_sdg``, ``sp_indicator``,
            ``is_countdown2030``, ``is_unicef_custodian``, plus the
            long-form ``rationale``, ``concepts``, ``computation_method``,
            and ``limitations`` the shipped RDM metadata has for that code
            (absent fields are omitted; the long-form texts come from the
            details sibling file and keep their ``'\\n\\n'`` paragraph
            separators). Indicators without an RDM record (about 25% of the
            registry) simply do not appear — never an error — and empty
            results skip the attrs entirely. Set rdm_metadata=False to
            disable.
            Metadata COLUMNS remain opt-in via ``add_metadata`` and are
            unaffected by this flag. Caveat: pandas ``attrs`` are
            experimental and may not survive all DataFrame operations
            (e.g. ``concat``/``merge`` can drop them); use
            describe_indicator() to re-derive the record if lost.
            rdm_metadata=False also drops the RDM block from the summary
            printed after the download (Stata: noRDMmeta).
        nometadata: If False (default), print after the download what Stata
            prints: the indicator, dataflow, name, description and number of
            observations, then for each indicator with an RDM record its
            definition, sector, SDG target, custodian and sources, the first
            paragraph of why it matters, concepts, computation method and
            limitations, and where to find the full metadata (info(),
            describe_indicator() and the RDM record's URL). If True, print
            only the indicator, dataflow and number of observations.
        fullmetadata: If True, print every paragraph of the long-form RDM
            sections, not only the first.
        dropna: If True, remove rows with missing values.
        simplify: If True, keep only essential columns (iso3, country, indicator, 
            period, value). Removes metadata columns.
        mrv: Most Recent Value(s). Keep only the N most recent years of each
            series, as for latest (every row of those years). Example: mrv=3
            keeps the last 3 years.
        keep_duplicates: Exact duplicate rows (all values identical) are
            dropped, with a warning saying how many, as in R and Stata. If
            True, they are kept. (Not applied with raw=True.)
        ignore_duplicates: No longer needed: duplicates are dropped by
            default. Before 3.0.0 they raised ValueError unless this was True.
            Accepted and ignored.
        quiet: If True, print nothing: no dataflow line, no metadata display,
            and no defaults note (DefaultsAppliedWarning). Warnings about the
            request itself (a code not served, duplicates dropped, a country
            with no data) are still issued. R: quiet = TRUE; Stata: prefix
            the command with -quietly-.
        diagnose: If True, fetch all data without year filter and classify
            empty results via df.attrs["query_status"]. Enables available_years,
            nearest_year, and message metadata. Slower (downloads full dataset).
            If False (default), pass year filter to API (faster, no diagnostics).
            MCP tools should set diagnose=True for structured error reporting.

    Returns:
        pandas.DataFrame with columns (varies by options):
            - indicator_code: Indicator code
            - country_code: ISO 3166-1 alpha-3 country code
            - country_name: Country name (if country_names=True)
            - period: Time period as decimal year. Monthly periods (YYYY-MM) are 
                converted to decimal format: 2020-06 becomes 2020.5 (year + month/12).
                This preserves temporal precision for sub-annual survey data.
            - value: Observation value
            - unit: Unit of measure
            - sex: Sex disaggregation
            - age: Age group
            - wealth_quintile: Wealth quintile disaggregation
            - residence: Residence type (Urban/Rural/Total)
            - maternal_edu_lvl: Maternal education level
            - lower_bound: Lower bound (if available)
            - upper_bound: Upper bound (if available)
            - obs_status: Observation status
            - data_source: Data source
            - data_source_priority: "1" for the custodian's preferred source of
              a year, "0" for another survey in the same calendar year; only
              where the dataflow serves it (MNCH, NUTRITION, CAUSE_OF_DEATH;
              #480). latest, mrv and circa take the "1" of a year over a
              "0" (source_priority_used says so).
            - region: Region (if add_metadata includes "region")
            - income_group: Income group (if add_metadata includes "income_group")
        By default the frame also carries ``df.attrs['rdm_metadata']`` with
        the RDM reference record per queried indicator (see the rdm_metadata
        argument above; rdm_metadata=False disables).
        ``df.attrs['warnings']``, when there is one, lists the warnings with
        a code, as dicts {code, message, hint} (R: attr(x, "warnings");
        Stata: r(warning_codes) and r(warning_k_*)). So far
        dimension_absent: a selection on a dimension the indicator does not
        have, which is ignored with a UserWarning; the hint names what the
        dataflow serves. filter_not_served: requested codes that are not
        served, which are dropped with a UserWarning (none kept: 0 rows,
        filtered_to_empty); the hint names the values served.
        circa_year_used: circa returned another year than requested
        (floor(period) != target) for some countries, one entry per
        indicator with a UserWarning; the hint lists country, target and
        the periods returned, at most 20. no_total_served: two rows share
        country, period, indicator and every other dimension and differ
        only in a dimension with no _T that no option selects (data_source,
        ...), one entry per indicator and dimension with a UserWarning; the
        hint lists the values and country-years and says to filter after
        the download. Not with raw. source_priority_used: latest, mrv or
        circa took the source with data_source_priority "1" over another in
        the same calendar year ("0"), said where that year is chosen and
        the "0" would otherwise have been returned, one entry per indicator
        with a UserWarning; the hint lists country, year, the sources set
        aside and the ones used, at most 20. indicator_not_served: one of
        several indicators that no dataflow serves, while others have rows
        (the rows are returned; #467); subnational_required: one of several
        indicators skipped because its first dataflow is subnational.
        ``df.attrs['query_status']`` is set on every call: "ok" with rows;
        "partial" when some of several indicators have rows and others none,
        with ``df.attrs['failed_indicators']`` (code -> that indicator's own
        status, message, ...); a year, country or selection status for an
        empty result, else "no_data" (diagnose tells why). Until 3.1.0
        "ok" and "partial" were set only with diagnose (#467).

    Note:
        TIME PERIOD CONVERSION: The UNICEF API returns periods in formats like 
        "2020" (annual) or "2020-03" (monthly). Monthly periods are automatically 
        converted to decimal years: "2020-01" → 2020.0833, "2020-06" → 2020.5, 
        "2020-11" → 2020.9167. Formula: decimal_year = year + month/12
    
    Raises:
        SDMXNotFoundError: No dataflow serves the indicator (R: an error of
            class unicef_not_found; Stata: r(677)). With several indicators,
            only when none has rows and one or more is served by no
            dataflow; the error names each of those. An indicator that is
            served, but not for the requested countries or disaggregation
            values, gives an empty frame instead, marked
            attrs["query_status"] = "country_not_found" or
            "filtered_to_empty", with a warning; "country_unknown" when none
            of the requested codes is in the shipped country list (an
            unknown code among known ones is named in a warning and still
            requested).
        SDMXBadRequestError: Invalid parameters
        SDMXServerError: API server error
    
    Examples:
        >>> from unicefdata import unicefData
        >>> 
        >>> # Basic usage - under-5 mortality for year range
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     countries=["ALB", "USA", "BRA"],
        ...     year="2015:2023"
        ... )
        >>> 
        >>> # Single year
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     countries=["ALB", "USA"],
        ...     year=2020
        ... )
        >>> 
        >>> # Non-contiguous years
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     year="2015,2018,2020"
        ... )
        >>> 
        >>> # Circa mode - find closest available year
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     year=2015,
        ...     circa=True  # Returns closest to 2015 for each country
        ... )
        >>> 
        >>> # Get latest value per country (cross-sectional)
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     latest=True
        ... )
        >>> 
        >>> # Wide format with region metadata
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     format="wide",
        ...     add_metadata=["region", "income_group"]
        ... )
        >>> 
        >>> # Multiple indicators merged automatically
        >>> df = unicefData(
        ...     indicator=["CME_MRY0T4", "NT_ANT_HAZ_NE2_MOD"],
        ...     format="wide_indicators",
        ...     latest=True
        ... )
    
    See Also:
        - get_sdmx(): Low-level function with direct SDMX control
        - list_dataflows(): List available dataflows
        - search_indicators(): Find indicator codes
    """
    if quiet:
        # Everything this call prints goes nowhere, and the defaults note is
        # filtered; warnings about the request itself still reach the caller.
        # (redirect_stdout swaps sys.stdout for the whole process while the
        # call runs.)
        args = dict(locals())
        args["quiet"] = False
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", DefaultsAppliedWarning)
            return unicefData(**args)

    # Ensure metadata is synced (one-time check)
    # This ensures dataflows.yaml, codelists.yaml, and indicators.yaml exist
    # Individual dataflow schemas are fetched lazily by MetadataManager
    try:
        sync = MetadataSync()
        if sync.ensure_synced(verbose=False):
            print("Initialized UNICEF metadata cache.")
    except Exception as e:
        print(f"Warning: Metadata sync failed ({e}). Proceeding without cached metadata.")

    # Handle single indicator or list
    if indicator is None:
        # An InvalidRequestError, as R's unicef_invalid_request and Stata's
        # r(198); it was "'NoneType' object is not iterable".
        raise InvalidRequestError(
            "indicator must be given: an indicator code or a list of codes.")
    if isinstance(indicator, str):
        # Normalize single string: strip whitespace and discard if empty
        normalized = indicator.strip()
        indicators = [normalized] if normalized else []
    else:
        # Normalize iterable: skip None, strip whitespace, and discard empties
        indicators = []
        for ind in indicator:
            if ind is None:
                continue
            code = str(ind).strip()
            if code:
                indicators.append(code)
    if not indicators:
        raise InvalidRequestError(
            "No valid indicator codes provided (all values were None or empty/whitespace)."
        )

    # format and pivot (spec unicefData args): an unknown format, or
    # wide_dimensions with no pivot or an attribute in it, is refused before
    # any request. Whether each pivot dimension is in the result is checked
    # on the rows (_apply_format).
    format = _check_format(format, pivot)

    # Parse the year parameter
    year_spec = parse_year(year)
    if circa and year_spec['start_year'] is None and year_spec['year_list'] is None:
        # As R and Stata (r(198)): circa needs a year to be near. It was
        # ignored, and every year came back.
        raise InvalidRequestError(
            "circa needs a year: year=2015, circa=True returns, for each "
            "country, the observation nearest 2015.")
    if raw:
        # raw=True returns the rows as served, so the steps that choose rows
        # by year do not apply. They were skipped without a word (R applied
        # them), so the same call returned different rows by language; now
        # all three refuse them (#277). A year or a range is a filter the
        # API applies, and stays.
        _raw_refused = [name for name, given in (
            ("a list of years", year_spec['year_list'] is not None
             and len(set(year_spec['year_list'])) > 1),
            ("circa", bool(circa)),
            ("latest", bool(latest)),
            ("mrv", mrv is not None),
        ) if given]
        if _raw_refused:
            raise InvalidRequestError(
                "raw=True returns the rows as served, so it does not take "
                + ", ".join(_raw_refused) + ". Use a year or a range "
                '(year="2015:2020") with raw=True, or drop raw=True.')
    if latest and mrv is not None and mrv > 0:
        # latest is mrv=1 on the rows with a value, so the two together have
        # no clear meaning; Python and R applied mrv then latest, Stata
        # latest then mrv. Refused in all three (#479).
        raise InvalidRequestError(
            "latest=True and mrv cannot be combined: latest is mrv=1 on the "
            "rows with a value (with dropna=True). Use one of them.")

    # A dataflow() the warehouse does not have is an error (R and Stata too).
    if dataflow is not None:
        _check_dataflow_exists(dataflow)
    start_year = year_spec['start_year']
    end_year = year_spec['end_year']
    year_list = year_spec['year_list']
    
    # Without dataflow=, each indicator walks its own dataflows (the spec's
    # resolver, in _fetch_indicator_with_fallback); the first indicator's
    # first is printed, as before. Until 3.1.0 that dataflow was passed in as
    # if the caller had chosen it, so every other indicator tried it second.
    detected_dataflow = dataflow
    if dataflow is None:
        detected_dataflow = resolve_dataflows(
            indicators[0], metadata=INDICATORS_METADATA, sequences=FALLBACK_SEQUENCES)[0]
        print(f"Auto-detected dataflow '{detected_dataflow}'")
    
    print("")
    
    # Resolve effective AGE filter. When the caller asks to pivot or widen
    # the AGE dimension (Stata's `wide(age)`), promote to 'all' so the
    # downstream auto-collapse in _clean_dataframe doesn't silently drop
    # specific age bands. Explicit caller-supplied `age` overrides this.
    effective_age = age
    if effective_age is None and pivot is not None:
        pivot_list = pivot if isinstance(pivot, list) else [pivot]
        if any(str(p).lower() == "age" for p in pivot_list):
            effective_age = "all"

    # Canonical short spellings (alignment plan G1/G2): each pairs with its
    # long form; both accepted everywhere, conflicting values refused loudly
    # rather than one silently winning.
    if wealth is not None:
        if wealth_quintile is not None:
            raise ValueError("pass either wealth= or wealth_quintile=, not both")
        wealth_quintile = wealth
    if disability is not None:
        if disability_status is not None:
            raise ValueError("pass either disability= or disability_status=, not both")
        disability_status = disability

    # First-class disaggregation overrides (#C4): non-None values replace the
    # default collapse-to-total for their dimension during post-fetch cleaning.
    # maternal_edu feeds the MATERNAL_EDU_LVL column - already iterated by the
    # collapse loop in sdmx_client - and is DISTINCT from education_level
    # (EDUCATION_LEVEL): two SDMX dimensions, two parameters (G1 resolution).
    dim_filters = {
        col: val
        for col, val in {
            "wealth_quintile": wealth_quintile,
            "residence": residence,
            "maternal_edu_lvl": maternal_edu,
            "education_level": education_level,
            "disability_status": disability_status,
        }.items()
        if val is not None
    }

    # Use get_sdmx() for the actual data fetch
    # This provides the low-level SDMX query with fallback logic
    # Every year is asked for with circa, as in Stata: it needs the years
    # around the target to find the nearest. Asked for 2016 alone, the API
    # answered 404 and the result was year_not_found, naming the nearest year
    # without returning it. diagnose with a year list also needs them.
    wide_years = circa or (diagnose and year_list is not None)
    fetch_start_year = None if wide_years else start_year
    fetch_end_year = None if wide_years else end_year

    result = _fetch_with_fallback(
        indicators=indicators,
        dataflow=dataflow,
        countries=countries,
        start_year=fetch_start_year,
        end_year=fetch_end_year,
        sex=sex,
        age=effective_age,
        dim_filters=dim_filters,
        totals=totals,
        max_retries=max_retries,
        tidy=not raw,
        diagnose=diagnose,
        fallback_dataflows=fallback_dataflows,
        cascade_on_empty=cascade_on_empty,
        subnational=subnational,
    )
    # When the data came back, in UTC: travels with the frame as
    # attrs['retrieved_at'] so a caller can cite it (R: attr "retrieved_at";
    # Stata stamps char _dta[unicefdata_timestamp], in the local clock).
    retrieved_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    fetched_flows = list(result.attrs.get("dataflows") or ([detected_dataflow] if detected_dataflow else []))
    # Their dimensions, for the series key of circa, latest and mrv (#274)
    series_dims = _dataflow_dimensions(fetched_flows) if (circa or latest or mrv) else []

    # Codes not in the shipped country list (CL_COUNTRY). They were requested
    # anyway - the warehouse adds codes between syncs - and are named in a
    # warning. When none of the requested codes is known and nothing came
    # back, the status is country_unknown rather than country_not_found: the
    # code is the likelier problem. The same in R and Stata.
    try:
        unknown_codes = (_client or UNICEFSDMXClient()).unknown_area_codes(countries)
    except Exception:  # pragma: no cover - the check never breaks a fetch
        unknown_codes = []
    requested_codes = [countries] if isinstance(countries, str) else list(countries or [])
    if (unknown_codes and result.empty
            and result.attrs.get("query_status") == "country_not_found"
            and len(unknown_codes) == len({str(c).strip().upper() for c in requested_codes})):
        result.attrs["query_status"] = "country_unknown"
        result.attrs["message"] = _empty_message("country_unknown", indicators[0], unknown_codes)
    defaults_notes = list(result.attrs.get("defaults_notes") or [])
    # One per indicator with no rows, among several (read before the
    # processing below, which may drop attrs).
    missing_notes = list(result.attrs.get("missing_notes") or [])
    # The warning codes ({code, message, hint}: dimension_absent, #463;
    # filter_not_served, #468; circa_year_used, #469, added after circa;
    # source_priority_used, #480, and no_total_served, #470, added after
    # latest), attached again at each
    # return below. Only when there is one: an empty list would say that
    # none applies.
    found_warnings = list(result.attrs.get("warnings") or [])
    # The status of the download (ok, or partial with failed_indicators when
    # some of several indicators have no rows), attached again at each return
    # below, on every call (#467): the processing may drop attrs.
    fetch_status = result.attrs.get("query_status") if not result.empty else None
    fetch_message = result.attrs.get("message")
    fetch_failed = result.attrs.get("failed_indicators")

    def _set_status(frame: pd.DataFrame) -> None:
        # Rows: ok, or partial with failed_indicators. No rows: the status
        # found on the way (a year, country or selection status), else
        # no_data (spec query_status_rule; #467).
        for key in ("failed_indicators",):
            frame.attrs.pop(key, None)
        if not frame.empty:
            if fetch_status == "partial":
                frame.attrs["query_status"] = "partial"
                frame.attrs["message"] = fetch_message
                frame.attrs["failed_indicators"] = fetch_failed
            else:
                frame.attrs["query_status"] = "ok"
                frame.attrs.pop("message", None)
            return
        if frame.attrs.get("query_status") in (None, "ok", "partial"):
            frame.attrs["query_status"] = "no_data"
            frame.attrs["message"] = _no_data_message(", ".join(indicators))
        if fetch_failed and len(indicators) > 1:
            frame.attrs["failed_indicators"] = fetch_failed

    def _summary(frame: pd.DataFrame) -> None:
        # Before the summary: the defaults notes (one per indicator), as a
        # DefaultsAppliedWarning (quiet=True filters it), and a warning when
        # the indicator is served but not for the requested countries. The
        # warnings point at the caller's line (stacklevel 3).
        for note in defaults_notes:
            warnings.warn(note, DefaultsAppliedWarning, stacklevel=3)
        status = frame.attrs.get("query_status") if frame.empty else None
        # Several indicators: why each one with no rows has none, one warning
        # each (R: one warning each; Stata: one note each). Not when no
        # requested code is in the country list: that warning says it all.
        notes = missing_notes if status != "country_unknown" else []
        for note in notes:
            warnings.warn(note, UserWarning, stacklevel=3)
        if status in _CLASSIFIED_MISSES and not notes:
            # Why there is no row, as a warning (R: warning(); Stata: a note).
            warnings.warn(frame.attrs.get("message", "no data for the requested countries"),
                          UserWarning, stacklevel=3)
        if unknown_codes and status != "country_unknown":
            warnings.warn(
                f"Not in the country list shipped with unicefdata (CL_COUNTRY): "
                f"{', '.join(unknown_codes)}. Requested anyway; check the code "
                f"(ISO3, or an aggregate code: list_aggregates()).",
                UserWarning, stacklevel=3)
        # The summary Stata prints after a download; never breaks a fetch.
        if frame.empty:
            return
        try:
            print("\n".join(_download_summary_lines(
                frame, indicators, fetched_flows, nometadata=nometadata,
                rdm_display=rdm_metadata, fullmetadata=fullmetadata)))
        except Exception as exc:  # pragma: no cover - display only
            _logger.debug("download summary failed: %s", exc)

    print("")

    # RDM reference metadata as DataFrame attrs (default-on; rdm_metadata=
    # False disables). Built once from the queried codes and attached at each
    # return point below, because pandas does not guarantee attrs survive
    # intermediate transformations. Empty results skip silently.
    rdm_attrs: Dict[str, dict] = {}
    if rdm_metadata and not result.empty:
        try:
            rdm_attrs = _build_rdm_attrs(indicators)
        except Exception:  # enrichment must never break a successful fetch
            rdm_attrs = {}

    # If raw=True, return the data as-is without post-processing
    if raw or result.empty:
        if not raw and result.empty and format == "long":
            # An empty result keeps the core columns, so code written for a
            # non-empty one still runs (#237; R does the same).
            result = _empty_long_frame(result, simplify)
        elif not raw and result.empty:
            # And a wide one its id columns (GET-F05)
            result = _empty_wide_frame(result, format, indicators)
        if rdm_attrs:
            result.attrs['rdm_metadata'] = rdm_attrs
        result.attrs['retrieved_at'] = retrieved_at
        if found_warnings:
            result.attrs['warnings'] = found_warnings
        _set_status(result)
        _summary(result)
        return result

    # ==========================================================================
    # POST-PRODUCTION PROCESSING
    # ==========================================================================
    
    # Standardize column names for processing
    # Use short, consistent names: indicator, iso3, country, period
    # These match the R package output for cross-language consistency
    col_mapping = {
        'REF_AREA': 'iso3',
        'country_code': 'iso3',
        'INDICATOR': 'indicator', 
        'indicator_code': 'indicator',
        'TIME_PERIOD': 'period',
        'year': 'period',
        'OBS_VALUE': 'value',
        'country_name': 'country',
    }
    for old, new in col_mapping.items():
        if old in result.columns and new not in result.columns:
            result = result.rename(columns={old: new})
    
    # Ensure period is numeric
    if 'period' in result.columns:
        result['period'] = pd.to_numeric(result['period'], errors='coerce')

    result_pre_year_list = (
        result.copy()
        if diagnose and year_list is not None and not circa and 'period' in result.columns
        else None
    )
    
    # circa, latest and mrv: in a calendar year, the source the data marks
    # as preferred (data_source_priority 1) over another (0); said below as
    # source_priority_used where that year is chosen and the plain choice
    # would have returned a row set aside (#480). raw does not take these
    # options.
    priority_aside = None
    if circa or latest or mrv:
        result, priority_aside = _prefer_priority_source(result, series_dims)
        if not priority_aside.empty:
            if circa and year_list is not None:
                sp_targets = year_list
            elif circa and year is not None and year_list is None:
                sp_targets = [start_year] if start_year == end_year else [start_year, end_year]
            else:
                sp_targets = None
            priority_aside = _priority_aside_chosen(
                result, priority_aside, series_dims, year_list=year_list,
                circa_targets=sp_targets, mrv=mrv, latest=latest, dropna=dropna)

    # Filter to specific years if year_list provided (non-contiguous years)
    if year_list is not None and 'period' in result.columns:
        # For non-contiguous years, filter to exact matches OR apply circa
        if circa:
            # Apply circa: find closest available year for each target
            result = _apply_circa(result, year_list, series_dims)
            found_warnings.extend(result.attrs.pop("circa_warnings", []))
        else:
            # Strict filter to only requested years
            result = result[result['period'].isin(year_list)]
            if diagnose and result.empty and result_pre_year_list is not None and not result_pre_year_list.empty:
                years_pre = pd.to_numeric(
                    result_pre_year_list['period'],
                    errors='coerce',
                )
                avail = sorted(years_pre.dropna().unique())
                result.attrs.update(
                    _classify_year_miss(
                        avail_years=[int(y) for y in avail],
                        countries=countries,
                        year_list=year_list,
                        indicator=indicators[0],
                    )
                )
                result.attrs["query_indicator"] = indicators[0]
                result.attrs["query_countries"] = countries or []
    elif circa and year is not None and 'period' in result.columns:
        # Circa mode with single year or range
        # For ranges, circa finds closest to start and end
        target_years = [start_year] if start_year == end_year else [start_year, end_year]
        result = _apply_circa(result, target_years, series_dims)
        found_warnings.extend(result.attrs.pop("circa_warnings", []))
    
    # 0. Exact duplicates (every column identical): dropped, with a warning
    # saying how many - the same in R and Stata; keep_duplicates=True keeps
    # them. Before 3.0.0 they raised ValueError unless ignore_duplicates=True;
    # R ignored its ignore_duplicates argument and kept them, and Stata kept
    # them. ignore_duplicates is accepted and no longer needed.
    if len(result) > 0 and not keep_duplicates:
        deduped = result.drop_duplicates(keep='first')
        n_duplicates = len(result) - len(deduped)
        if n_duplicates > 0:
            result = deduped
            warnings.warn(
                f"Dropped {n_duplicates} exact duplicate rows (all values identical); "
                f"keep_duplicates=True keeps them.",
                UserWarning,
                stacklevel=2,
            )
    
    # 1. Add metadata columns
    # Allow a bare string (e.g. add_metadata="rdm") as shorthand for a list
    if isinstance(add_metadata, str):
        add_metadata = [add_metadata]
    if add_metadata:
        # Country-level options need country rows; indicator-level options
        # only need an 'indicator' column (checked inside the helper), so
        # they apply regardless of iso3 — same behavior as the R package.
        if 'iso3' in result.columns:
            result = _add_country_metadata(result, add_metadata)
        result = _add_indicator_metadata(result, add_metadata)
    
    # 2. Drop NA values
    if dropna and 'value' in result.columns:
        result = result.dropna(subset=['value'])
    
    # 3. Most Recent Values (MRV)
    if mrv is not None and mrv > 0 and 'iso3' in result.columns and 'period' in result.columns:
        result = _apply_mrv(result, mrv, series_dims)
    
    # 4. Latest value per country
    if latest and 'iso3' in result.columns and 'period' in result.columns:
        result = _apply_latest(result, series_dims)

    # The set-aside rows of the years chosen (#480), on the rows returned
    if priority_aside is not None and not priority_aside.empty:
        found_warnings.extend(_source_priority_used(priority_aside, result, series_dims))

    # A dimension with no total that splits a country-year (#470): on the
    # rows returned, before a wide layout. Not with raw (no defaults, the
    # rows as served): raw returned above, before any post-processing, so
    # no test of raw is needed here (#479).
    found_warnings.extend(
        _no_total_served(result, series_dims or _dataflow_dimensions(fetched_flows),
                         wide=format in _WIDE_FORMATS))

    # 5. Format transformation (long/wide). The served dataflows'
    # dimensions say which columns are dimensions, and their order.
    if format != "long" and 'iso3' in result.columns:
        result = _apply_format(result, format, indicators, pivot=pivot,
                               dims=series_dims or _dataflow_dimensions(fetched_flows))
    
    # 6. Simplify columns
    if simplify:
        result = _simplify_columns(result, format)

    # 7. Standardize column order for cross-platform consistency
    # Order: iso3, country, period, geo_type, indicator, indicator_name, then rest
    if result is not None and len(result) > 0 and format == "long":
        standard_order = [
            'iso3', 'country', 'period', 'geo_type', 'indicator', 'indicator_name',
            'value', 'unit', 'unit_name', 'sex', 'sex_name', 'age',
            'wealth_quintile', 'wealth_quintile_name', 'residence', 'maternal_edu_lvl',
            'lower_bound', 'upper_bound', 'obs_status', 'obs_status_name',
            'data_source', 'data_source_priority', 'ref_period', 'country_notes'
        ]

        # Get columns present in result that are in standard order
        present_standard = [col for col in standard_order if col in result.columns]
        # Get remaining columns not in standard order
        remaining = [col for col in result.columns if col not in standard_order]
        # Reorder: standard columns first, then remaining
        result = result[present_standard + remaining]

    # Attach the RDM attrs last so post-production transforms can't drop them
    if rdm_attrs:
        result.attrs['rdm_metadata'] = rdm_attrs
    result.attrs['retrieved_at'] = retrieved_at
    if found_warnings:
        result.attrs['warnings'] = found_warnings
    _set_status(result)
    _summary(result)

    return result


#: Country-level ``add_metadata`` columns, in output order. Data-driven from
#: ``_unicefdata_country_aggregates.yaml`` (Country-and-Region-Metadata ETL);
#: ``region``/``income_group``/``continent`` fall back to the embedded tables
#: in :mod:`unicefdata.utils` when the store is unavailable. Every
#: classification key yields its label column and a ``<key>_code`` companion.
_COUNTRY_META_COLS = [
    'region', 'region_code',
    'reporting_region', 'reporting_region_code',
    'programme_region', 'programme_region_code',
    'income_group', 'income_group_code',
    'continent',
    'wb_region', 'wb_region_code',
    'who_region', 'who_region_code',
    'sids', 'ldc', 'lldc',
]


def _country_metadata_maps(metadata_list: List[str]) -> Dict[str, dict]:
    """ISO3 -> value maps for the requested country-level columns.

    A classification key (``region``, ``programme_region``, ``income_group``,
    ``wb_region``, ``who_region``, ``reporting_region``) produces two maps:
    the label and the ``<key>_code`` aggregate code. ``continent`` is
    recomposed from several M49 regions and has no single code; the flags
    are booleans.
    """
    from unicefdata import aggregates as ca

    wanted = set(metadata_list)
    maps: Dict[str, dict] = {}

    def _with_fallback(primary: dict, fallback: dict) -> dict:
        # Data-driven first; embedded table only fills codes the store lacks.
        merged = dict(fallback)
        merged.update(primary)
        return merged

    if 'region' in wanted:
        maps['region'] = _with_fallback(ca.reporting_region_map(), get_country_regions())
        maps['region_code'] = ca.reporting_region_code_map()
    if 'reporting_region' in wanted:
        maps['reporting_region'] = ca.reporting_region_map()
        maps['reporting_region_code'] = ca.reporting_region_code_map()
    if 'programme_region' in wanted:
        maps['programme_region'] = ca.programme_region_map()
        maps['programme_region_code'] = ca.programme_region_code_map()
    if 'income_group' in wanted:
        maps['income_group'] = _with_fallback(ca.income_group_map(), get_income_groups())
        maps['income_group_code'] = ca.income_group_code_map()
    if 'continent' in wanted:
        maps['continent'] = _with_fallback(ca.continent_map(), get_continents())
    if 'wb_region' in wanted:
        maps['wb_region'] = ca.wb_region_map()
        maps['wb_region_code'] = ca.wb_region_code_map()
    if 'who_region' in wanted:
        maps['who_region'] = ca.who_region_map()
        maps['who_region_code'] = ca.who_region_code_map()
    if 'sids' in wanted:
        maps['sids'] = ca.sids_map()
    if 'ldc' in wanted:
        maps['ldc'] = ca.ldc_map()
    if 'lldc' in wanted:
        maps['lldc'] = ca.lldc_map()
    return maps


def _add_country_metadata(df: pd.DataFrame, metadata_list: List[str]) -> pd.DataFrame:
    """Add country-level metadata columns (see ``_COUNTRY_META_COLS``).

    ``region`` is the UNICEF *reporting* region at its top level (EAP, ECA,
    LAC, MENA, NA, SA, SSA); ``programme_region`` is the regional-office
    classification (EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO). Every
    classification key adds its label column and a ``<key>_code`` companion
    (``region_code`` = ``UNICEF_SSA``, ``income_group_code`` = ``WB_LMI``, ...).
    Aggregate rows (``geo_type == 1``) are left missing. The boolean flags
    ``sids``, ``ldc`` and ``lldc`` are ``True``/``False`` for countries and
    missing for aggregates.
    """
    maps = _country_metadata_maps(metadata_list)
    if not maps:
        return df
    iso3 = df['iso3'].astype('string')
    is_country = iso3.str.len() == 3
    for col in _COUNTRY_META_COLS:
        if col not in maps:
            continue
        mapping = maps[col]
        if col in ('sids', 'ldc', 'lldc'):
            values = iso3.map(lambda c: bool(mapping.get(c, False)) if isinstance(c, str) else None)
            df[col] = values.where(is_country, other=pd.NA)
        else:
            df[col] = iso3.map(mapping).where(is_country, other=pd.NA)
    return df


def _add_indicator_metadata(df: pd.DataFrame, metadata_list: Union[str, List[str]]) -> pd.DataFrame:
    """Add indicator-level metadata columns."""
    if 'indicator' not in df.columns:
        return df

    # Allow a bare string (e.g. "rdm") as shorthand for a one-item list
    if isinstance(metadata_list, str):
        metadata_list = [metadata_list]

    if 'indicator_name' in metadata_list or 'indicator_category' in metadata_list:
        # Get indicator info from registry
        unique_indicators = df['indicator'].unique()
        for ind in unique_indicators:
            info = get_indicator_info(ind)
            if info:
                if 'indicator_name' in metadata_list:
                    df.loc[df['indicator'] == ind, 'indicator_name'] = info.get('name', '')
                if 'indicator_category' in metadata_list:
                    df.loc[df['indicator'] == ind, 'indicator_category'] = info.get('category', '')

    # RDM-enriched registry lookups (docs/RDM_INTEGRATION_PLAN.md Phase 2).
    # "rdm" expands to the standard enrichment group; indicators without an
    # RDM record get NaN in the new columns — never an error.
    requested: List[str] = []
    for item in metadata_list:
        key = str(item).strip().lower()
        if key == 'rdm':
            requested.extend(k for k in RDM_METADATA_GROUP if k not in requested)
        elif key in RDM_METADATA_OPTIONS and key not in requested:
            requested.append(key)

    if requested:
        registry = _get_rdm_registry()
        unique_indicators = df['indicator'].unique()
        for option in requested:
            column, field = RDM_METADATA_OPTIONS[option]
            mapping = {}
            for ind in unique_indicators:
                meta = registry.get(ind)
                mapping[ind] = meta.get(field) if isinstance(meta, dict) else None
            df[column] = df['indicator'].map(mapping)

    return df


def _apply_mrv(df: pd.DataFrame, n: int, extra=()) -> pd.DataFrame:
    """Keep the observations of the N most recent periods of each series.

    A series is a country, an indicator and its dimension values
    (_series_key), as for circa and latest, in R and Stata too (#274). It
    was the country and indicator, so mrv=2 with sex="ALL" gave two rows
    across the sexes, not two years for each. Every row of those periods is
    kept: two sources in one year are both returned, and no_total_served
    says so (#473); it kept the first n rows.
    """
    key = _series_key(df, extra)
    df = df.sort_values(key + ['period'], ascending=[True] * len(key) + [False],
                        kind='mergesort', na_position='last')
    rank = df.groupby(_series_id(df, key), sort=False)['period'].rank(
        method='dense', ascending=False)
    return df[rank <= n].reset_index(drop=True)


def _apply_latest(df: pd.DataFrame, extra=()) -> pd.DataFrame:
    """Keep the latest non-missing observation of each series.

    A series as for mrv (#274): latest=True with sex="ALL" kept one row per
    country and indicator, whichever sex came first. Every row of the latest
    period: two sources in that year are both returned, and no_total_served
    says so (#473); it kept the first.
    """
    if 'value' in df.columns:
        df = df.dropna(subset=['value'])
    key = _series_key(df, extra)
    df = df.sort_values('period', ascending=False, kind='mergesort', na_position='last')
    latest = df.groupby(_series_id(df, key), sort=False)['period'].transform('max')
    df = df[df['period'] == latest]
    return df.sort_values(key, kind='mergesort', na_position='last').reset_index(drop=True)


#: The output formats (spec unicefData args.format) and the former names
#: they keep as silent aliases (decision 3's path).
_WIDE_FORMATS = ("wide", "wide_indicators", "wide_dimensions")
_FORMATS = ("long",) + _WIDE_FORMATS
_FORMAT_ALIASES = {"wide_attributes": "wide_dimensions"}

#: The disaggregation dimensions the spec's dimensions group names
#: (column_groups.dimensions), in its order, and the others the series key
#: names: the wide formats' dimension columns when no dataflow schema says
#: which they are, after those a schema names (plan step W1).
_WIDE_KNOWN_DIMS = (
    "sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl",
    "education_level", "disability_status", "head_of_house", "ethnic_group",
    "sch_type", "number_chld", "hcf_type", "ref_area_dest", "sub_domain",
    "n_correct", "survey_id", "reporting_lvl", "freq_coll",
)

#: Columns that are never a dimension of a wide format: the observation's
#: own columns, the unit, the bounds and the SDMX attributes (spec
#: column_groups.attributes). Pivoting one is invalid_request (spec pivot).
_WIDE_NOT_DIMS = frozenset({
    "iso3", "country", "period", "geo_type", "indicator", "indicator_name",
    "value", "unit", "unit_name", "unit_measure", "lower_bound", "upper_bound",
    "obs_status", "obs_status_name", "data_source", "data_source_priority",
    "ref_period", "country_notes", "time_detail", "current_age", "obs_conf",
    "obs_footnote", "series_footnote", "source_link", "coverage_time",
})

#: The id columns an empty wide result keeps (GET-F05), by format.
_WIDE_EMPTY_IDS = {
    "wide": ["iso3", "country", "geo_type"],
    "wide_indicators": ["iso3", "country", "geo_type", "period"],
    "wide_dimensions": ["iso3", "country", "geo_type", "period", "indicator"],
}


def _pivot_list(pivot) -> List[str]:
    """pivot as a list of canonical (lower-case) dimension names."""
    if pivot is None:
        return []
    items = [pivot] if isinstance(pivot, str) else list(pivot)
    out: List[str] = []
    for item in items:
        for name in str(item).replace(",", " ").split():
            name = name.strip().lower()
            if name and name not in out:
                out.append(name)
    return out


def _check_format(format, pivot) -> str:
    """The canonical name of ``format``, after the checks that need no rows.

    An unknown format, wide_dimensions with no pivot, and an attribute or a
    core column in pivot are InvalidRequestError (spec args.format, pivot):
    before 3.1.0 the first two printed a line and returned the long table,
    and the third pivoted the attribute.
    """
    fmt = _FORMAT_ALIASES.get(format, format)
    if fmt not in _FORMATS:
        raise InvalidRequestError(
            f"format={format!r} is not a format: use one of "
            f"{', '.join(_FORMATS)} (wide_attributes is an alias of "
            "wide_dimensions).")
    if fmt == "wide_dimensions":
        piv = _pivot_list(pivot)
        if not piv:
            raise InvalidRequestError(
                "format='wide_dimensions' needs pivot=: the dimension(s) to "
                'turn into columns, e.g. pivot="sex" or '
                'pivot=["sex", "wealth_quintile"].')
        bad = [p for p in piv if p in _WIDE_NOT_DIMS or p.endswith("_name")]
        if bad:
            raise InvalidRequestError(
                f"pivot={', '.join(bad)}: not a disaggregation dimension. "
                "wide_dimensions pivots dimensions (sex, age, "
                "wealth_quintile, ...), not attributes or the observation's "
                "own columns.")
    return fmt


def _wide_dims(df: pd.DataFrame, schema_dims=()) -> List[str]:
    """The disaggregation dimension columns of ``df``, in schema order.

    The served dataflows' dimensions first (``schema_dims``, from
    _dataflow_dimensions), then those of _WIDE_KNOWN_DIMS no schema named.
    Never an attribute or a core column (_WIDE_NOT_DIMS), so never
    data_source (#476 D7) or the unit.
    """
    out: List[str] = []
    for d in list(schema_dims) + list(_WIDE_KNOWN_DIMS):
        d = str(d).lower()
        if (d in df.columns and d not in out and d not in _WIDE_NOT_DIMS
                and not d.endswith("_name")):
            out.append(d)
    return out


def _held(s: pd.Series) -> pd.Series:
    """The non-missing, non-empty values of ``s``."""
    s = s[s.notna()]
    return s[s.astype(str) != ""]


def _n_values(s: pd.Series) -> int:
    """How many distinct values ``s`` holds (missing and "" not counted)."""
    return int(_held(s).nunique())


def _empty_wide_frame(frame: pd.DataFrame, format: str, indicators) -> pd.DataFrame:
    """An empty wide result: the format's id columns and ``frame``'s attrs.

    An empty result in a wide format keeps its id columns, geo_type right
    after country (GET-F05), as an empty long one keeps the core columns.
    """
    cols = list(_WIDE_EMPTY_IDS[format])
    if format == "wide" and len(set(indicators or [])) > 1:
        cols.append("indicator")
    out = pd.DataFrame({c: pd.Series(dtype=_EMPTY_LONG_COLUMNS[c]) for c in cols})
    out.attrs.update(frame.attrs)
    return out


def _cell_text(key: dict) -> str:
    """One cell for an error message: "iso3=BGD, period=2015, sex=F"."""
    return ", ".join(f"{k}={_fmt_period(v) if k == 'period' else v}"
                     for k, v in key.items() if not pd.isna(v) and str(v) != "")


def _pivot_wide(df: pd.DataFrame, ids: List[str], cell: pd.Series,
                format: str, cell_name: str) -> pd.DataFrame:
    """One row per id combination, one column per ``cell`` value; no merging.

    No wide format merges observations (plan step W; docs/ARCHITECTURE.md
    section 5.1). Until 3.1.0 this was ``pivot_table(aggfunc="first")``,
    which kept one of two rows for a cell without a word (``sex="ALL"`` in
    ``wide``: four sex-by-quintile rows became one).

    - A row with no value fills no cell (an empty cell is a missing value).
    - Rows the same in every column the layout keeps (the id columns, the
      cell and the value) are one observation, and fill their cell once.
    - Any other two rows for one cell raise InvalidRequestError naming the
      cells (``cell_name`` labels the value column: period, indicator,
      column) and the columns they differ in; format="long" returns them.
    - A row whose cell is missing (no period in ``wide``, no code for a
      pivot dimension) cannot be placed: left out, with a UserWarning.
    - Two sources in one cell (#476 D2): the row group (one row of the
      layout, its id columns) splits by source. data_source becomes an id
      column right after the dimensions; every row of a group with such a
      cell carries its own source, and the other groups an empty one. Where
      no group has one, there is no data_source column. Two rows for one
      cell with no source on either are a collision like any other.
    - An id column with no value at all is dropped (spec returns.modes.wide);
      a partly missing one is kept, missing sorting first (spec comparison).
    """
    df = df.assign(_cell=cell)
    if "value" in df.columns:
        df = df[df["value"].notna()]
    unplaced = df["_cell"].isna()
    if unplaced.any():
        warnings.warn(
            f"format={format!r}: {int(unplaced.sum())} row(s) with no "
            f"{'period' if format == 'wide' else 'code in a pivot dimension'} "
            "cannot be placed in a column and are left out; format='long' "
            "returns them.", UserWarning, stacklevel=4)
        df = df[~unplaced]
    ids = [c for c in ids if c in df.columns and _n_values(df[c]) > 0]
    if _NOT_A_SERIES_DIM in df.columns:
        src = df[_NOT_A_SERIES_DIM]
        src = src.where(src.notna() & (src.astype(str) != ""))
        df = df.assign(**{_NOT_A_SERIES_DIM: src})
        df = df.drop_duplicates(subset=ids + ["_cell", "value", _NOT_A_SERIES_DIM])
        group = pd.Series(df.groupby(ids, dropna=False, sort=False).ngroup().values,
                          index=df.index)
        # Sources per cell, a missing source counting as one
        n_src = (df[_NOT_A_SERIES_DIM].astype(object).fillna("\x00")
                 .groupby([group, df["_cell"]], dropna=False).transform("nunique"))
        tied = group[n_src > 1].unique()
        if len(tied):
            df = df.assign(**{_NOT_A_SERIES_DIM: df[_NOT_A_SERIES_DIM].where(group.isin(tied))})
            ids = ids + [_NOT_A_SERIES_DIM]
    df = df.drop_duplicates(subset=ids + ["_cell", "value"])
    clash = df.duplicated(subset=ids + ["_cell"], keep=False)
    if clash.any():
        rows = df[clash]
        groups = rows.groupby(ids + ["_cell"], dropna=False, sort=True)
        keys = [dict(zip(ids + ["_cell"], k if isinstance(k, tuple) else (k,)))
                for k in list(groups.groups)[:5]]
        quiet = {"_cell", "country", "geo_type", *_COUNTRY_META_COLS}
        cells = "; ".join(_cell_text({**{k: v for k, v in key.items() if k not in quiet},
                                      cell_name: key["_cell"]}) for key in keys)
        more = groups.ngroups - len(keys)
        first = next(iter(groups))[1]
        differ = [c for c in first.columns
                  if c not in ("value", "_cell") and first[c].nunique(dropna=False) > 1]
        raise InvalidRequestError(
            f"format={format!r} cannot hold these rows without merging two "
            f"observations into one cell: {cells}"
            + (f"; and {more} more" if more > 0 else "")
            + (f". They differ in {', '.join(differ)}" if differ else "")
            + ". format='long' returns them all.")
    row = df.groupby(ids, dropna=False, sort=False).ngroup()
    df = df.assign(_row=row.values)
    values = df.pivot(index="_row", columns="_cell", values="value")
    values.columns.name = None
    out = df.drop_duplicates("_row").set_index("_row")[ids].join(values)
    out = out.sort_values(ids, na_position="first", kind="mergesort")
    return out.reset_index(drop=True)


def _apply_format(df: pd.DataFrame, format: str, indicators: List[str],
                  pivot=None, dims=()) -> pd.DataFrame:
    """Transform a long result into a wide format (spec returns.modes).

    Args:
        df: the long result
        format: "long", "wide", "wide_indicators", "wide_dimensions"
            (or its alias "wide_attributes")
        indicators: the indicator codes requested
        pivot: for wide_dimensions, the dimension(s) to pivot
        dims: the served dataflows' dimensions (_dataflow_dimensions), for
            which columns are dimensions and their order; without them the
            spec's dimensions group (_WIDE_KNOWN_DIMS)
    """
    format = _check_format(format, pivot)
    if format == "long":
        return df
    if df.empty:
        return _empty_wide_frame(df, format, indicators)
    wdims = _wide_dims(df, dims)
    head = [c for c in ("iso3", "country", "geo_type") if c in df.columns]
    meta = [c for c in _COUNTRY_META_COLS if c in df.columns]
    several = len(set(indicators or [])) > 1 or (
        "indicator" in df.columns and df["indicator"].nunique() > 1)
    split = [d for d in wdims if _n_values(df[d]) > 1]

    if format == "wide":
        ids = head + meta + (["indicator"] if several and "indicator" in df.columns else []) + split
        cell = df["period"]
    elif format == "wide_indicators":
        # Also for one indicator: it always pivots (GET-F07)
        ids = head + ["period"] + meta + split
        cell = df["indicator"]
    else:
        piv = _pivot_list(pivot)
        absent = [p for p in piv if p not in wdims or _n_values(df[p]) == 0]
        if absent:
            raise InvalidRequestError(
                f"pivot={', '.join(absent)}: not a dimension of the result "
                f"(its dimensions: {', '.join(d for d in wdims if _n_values(df[d]) > 0) or 'none'}).")
        ids = (head + ["period", "indicator"] + meta
               + [d for d in wdims if d not in piv and _n_values(df[d]) > 0])
        codes = [df[p].where(df[p].notna() & (df[p].astype(str) != "")).astype(object)
                 for p in piv]
        if len(piv) == 1:
            cell = "value_" + codes[0].astype(str)
            cell = cell.where(codes[0].notna())
        else:
            joined = codes[0].astype(str)
            for c in codes[1:]:
                joined = joined + "_" + c.astype(str)
            missing = pd.concat([c.isna() for c in codes], axis=1).any(axis=1)
            cell = joined.where(~missing)

    out = _pivot_wide(df, ids, cell, format,
                      {"wide": "period", "wide_indicators": "indicator"}.get(format, "column"))
    if len(out) == 0:
        # No row left to place (every value missing, or no row with a period
        # or pivot code): the format's id columns, as an empty result keeps
        # (GET-F05). It returned a table with no columns; R and Stata return
        # the id columns.
        return _empty_wide_frame(df, format, indicators)
    out.attrs.update(df.attrs)
    return out


#: The columns an empty long result carries, in output order, with their types
#: (docs/ARCHITECTURE.md section 5.1; #237). The dataflow's dimension and
#: attribute columns are not known without rows, so they are left out.
_EMPTY_LONG_COLUMNS = {
    'iso3': 'str', 'country': 'str', 'period': 'float64', 'geo_type': 'int64',
    'indicator': 'str', 'indicator_name': 'str', 'value': 'float64', 'unit': 'str',
}


def _empty_long_frame(frame: pd.DataFrame, simplify: bool) -> pd.DataFrame:
    """An empty long result with the core columns and ``frame``'s attrs.

    Before #237 an empty result had no columns, so ``df["iso3"]`` raised
    ``KeyError`` on a valid empty answer. ``simplify`` keeps the same columns
    it keeps on a non-empty result.
    """
    out = pd.DataFrame({c: pd.Series(dtype=t) for c, t in _EMPTY_LONG_COLUMNS.items()})
    if simplify:
        # In the standard order, as step 7 orders a non-empty result.
        kept = _simplify_columns(out, "long").columns
        out = out[[c for c in _EMPTY_LONG_COLUMNS if c in kept]]
    out.attrs.update(frame.attrs)
    return out


def _simplify_columns(df: pd.DataFrame, format: str) -> pd.DataFrame:
    """Keep only essential columns."""
    if format == "long":
        essential = ['iso3', 'country', 'indicator', 'period', 'value']
        available = [c for c in essential if c in df.columns]
        # Also keep metadata if added
        for col in _COUNTRY_META_COLS + ['indicator_name']:
            if col in df.columns:
                available.append(col)
        return df[available]
    else:
        # For wide format, keep all pivoted columns
        return df


# =============================================================================
# Lowercase Alias (for consistency with Stata's case-insensitive commands)
# =============================================================================

# Alias for users accustomed to Stata's case-insensitive unicefdata command
unicefdata = unicefData

