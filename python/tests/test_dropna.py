"""unicefData(dropna=...) is honoured (spec args dropna: default false).

Until this fix the client's fetch (fetch_indicator, whose own default is
dropna=True) dropped every row with no value or no period on every call,
whatever unicefData's dropna said. R and Stata keep those rows unless dropna
is set, and then drop the rows with no value only. A row with no period
("2015-Q1") stays in all three; circa, latest and mrv never take one (#479).
Mocked HTTP; no network.
"""

import re
import warnings

import pandas as pd
import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")
CME = re.compile(r"https://sdmx\.data\.unicef\.org/ws/public/sdmxapi/rest/data/UNICEF,CME,.*CME_MRY0T4.*")
HEADER = ("DATAFLOW,REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,"
          "OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n")


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _csv(rows):
    return HEADER + "".join(f"CME,BRA,CME_MRY0T4,_T,_T,{p},{v},D_PER_1000,A,SURVEY\n"
                            for p, v in rows)


#: 2018 with a value, 2019 with none, and a period that does not convert
MIXED = _csv([("2018", "15.0"), ("2019", ""), ("2015-Q1", "16.0")])
NONE = _csv([("2018", ""), ("2019", "")])


def _get(body, **kw):
    _umod._client = None
    _umod.MetadataSync = _FakeSync
    responses.add(responses.GET, CME, body=body, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", **kw)


@responses.activate
def test_by_default_rows_with_no_value_or_no_period_are_kept():
    df = _get(MIXED)
    assert len(df) == 3
    assert df["value"].isna().sum() == 1 and df["period"].isna().sum() == 1
    assert df.loc[df["period"] == 2019, "value"].isna().all()


@responses.activate
def test_dropna_drops_the_rows_with_no_value_only():
    """As in R and Stata: the row with no period has a value, so it stays."""
    df = _get(MIXED, dropna=True)
    assert len(df) == 2 and df["value"].notna().all()
    assert df["period"].isna().sum() == 1


@responses.activate
def test_rows_that_all_lack_a_value_are_the_result_not_a_miss():
    """They were dropped at the fetch, so the result was empty and the next
    dataflow was tried. Now they are returned, from the one request, as R and
    Stata return them."""
    df = _get(NONE)
    assert len(df) == 2 and df["value"].isna().all()
    assert df.attrs["query_status"] == "ok"
    data_urls = [c.request.url for c in responses.calls if "/rest/data/" in c.request.url]
    assert data_urls and all("/rest/data/UNICEF,CME," in u for u in data_urls)


@responses.activate
def test_dropna_on_rows_that_all_lack_a_value_returns_no_row():
    df = _get(NONE, dropna=True)
    assert df.empty and list(df.columns[:3]) == ["iso3", "country", "period"]
    assert df.attrs["query_status"] == "no_data"


@responses.activate
def test_a_wide_format_on_rows_that_all_lack_a_value_keeps_its_id_columns():
    """Reachable end to end now (W1 follow-up, #494): GET-F05's id columns."""
    df = _get(NONE, format="wide")
    assert list(df.columns) == ["iso3", "country", "geo_type"] and df.empty
    assert df.attrs["query_status"] == "no_data"


@responses.activate
@pytest.mark.parametrize("dropna,expected", [(False, [2019.0]), (True, [2018.0])])
def test_mrv_counts_periods_and_dropna_applies_first(dropna, expected):
    """mrv=1 is the most recent period, with or without a value; with dropna,
    the most recent value (spec: dropna applies before them; #479)."""
    df = _get(MIXED, mrv=1, dropna=dropna)
    assert df["period"].tolist() == expected


@responses.activate
def test_latest_is_the_most_recent_value_without_dropna_too():
    """latest is mrv = 1 on the rows with a value (#479)."""
    df = _get(MIXED, latest=True)
    assert df["period"].tolist() == [2018.0] and df["value"].tolist() == [15.0]
