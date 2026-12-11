"""First-class ``age=`` kwarg on unicefData().

``age`` mirrors ``sex``: it overrides the AGE auto-collapse heuristic that
otherwise picks one "total" band. It accepts an SDMX AGE code, a list of codes,
or the literal ``'all'`` (keep every AGE row -- the Stata ``wide(age)``
equivalent). When ``pivot`` names ``age`` and no explicit ``age`` is given, it is
auto-promoted to ``'all'`` so the pivot has multiple rows to widen.

All tests use mocked HTTP responses (no network), modelled on
test_first_class_dims.py.
"""

import re

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData

BASE_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data"
SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")
CME_PATTERN = re.compile(rf"{re.escape(BASE_URL)}/UNICEF,.*CME_MRY0T4.*")


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _reset():
    _umod._client = None
    _umod.MetadataSync = _FakeSync


def _mock(csv_body):
    responses.add(responses.GET, CME_PATTERN, body=csv_body, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)


def _age_csv(values):
    header = (
        "DATAFLOW,REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,"
        "OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    )
    rows = "".join(
        f"CME,BRA,CME_MRY0T4,_T,{v},2020,{10 + i},D_PER_1000,AVAILABLE,SURVEY\n"
        for i, v in enumerate(values)
    )
    return header + rows


# Mirrors HVA_EPI_INF_RT: sub-ranges only, no _T total. The pre-fix heuristic
# matched Y0T14 from its hardcoded total_ages list and dropped Y15T19.
BANDS_CSV = _age_csv(["Y0T14", "Y15T19"])


@responses.activate
def test_age_default_collapses_to_a_single_band():
    """Unchanged pre-existing behaviour when age= is not passed."""
    _reset(); _mock(BANDS_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME")
    assert set(df["age"].unique()) == {"Y0T14"}


@responses.activate
def test_age_all_keeps_every_band():
    _reset(); _mock(BANDS_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", age="all")
    assert set(df["age"].unique()) == {"Y0T14", "Y15T19"}


@responses.activate
def test_age_all_is_case_insensitive():
    _reset(); _mock(BANDS_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", age="ALL")
    assert set(df["age"].unique()) == {"Y0T14", "Y15T19"}


@responses.activate
def test_age_pins_to_a_band_the_heuristic_would_drop():
    """The regression this feature fixes: Y15T19 was previously unreachable."""
    _reset(); _mock(BANDS_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", age="Y15T19")
    assert set(df["age"].unique()) == {"Y15T19"}


@responses.activate
def test_age_accepts_a_list_of_bands():
    _reset(); _mock(BANDS_CSV)
    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        age=["Y0T14", "Y15T19"],
    )
    assert set(df["age"].unique()) == {"Y0T14", "Y15T19"}


@responses.activate
def test_unmatched_age_returns_empty_not_miscollapsed():
    """An age= present in no row must not silently fall back to the heuristic.

    Pinned with fallback_dataflows=False; the default (True) is covered by
    test_unmatched_age_does_not_walk_the_dataflow_cascade.
    """
    _reset(); _mock(BANDS_CSV)
    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        age="Y99T99", fallback_dataflows=False,
    )
    assert df.empty


@responses.activate
def test_unmatched_age_does_not_walk_the_dataflow_cascade():
    """An unmatched age= is "none of the data matches", not "no such indicator".

    Until 3 Dec 2026 the emptied frame looked like an empty dataflow, so the
    cascade walked every fallback and raised SDMXNotFoundError although the
    indicator exists and only the AGE band does not. The frame now says why it
    is empty and the cascade returns it.
    """
    _reset(); _mock(BANDS_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", age="Y99T99")
    assert df.empty
    assert df.attrs.get("query_status") == "filtered_to_empty"


@responses.activate
def test_pivot_age_auto_promotes_to_all():
    """pivot='age' with no explicit age= must not collapse before widening.

    Asserted on the fetched frame (format='long') rather than the widened one:
    _apply_format's pivot_table() drops rows whose other disaggregation dims are
    NaN, which empties the wide_attributes output for this fixture. That is a
    pre-existing _apply_format limitation, independent of the age parameter.
    """
    _reset(); _mock(BANDS_CSV)
    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        format="long", pivot="age",
    )
    # Without auto-promotion the heuristic would collapse this to {"Y0T14"}.
    assert set(df["age"].unique()) == {"Y0T14", "Y15T19"}


@responses.activate
def test_explicit_age_overrides_pivot_auto_promotion():
    _reset(); _mock(BANDS_CSV)
    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        format="long", pivot="age", age="Y0T14",
    )
    assert set(df["age"].unique()) == {"Y0T14"}


# A year filter adds startPeriod=/endPeriod= to the query string; the no-year
# retry has neither. Match on startPeriod to 404 the year-filtered request only.
YEAR_FILTERED = re.compile(r"https://sdmx\.data\.unicef\.org/.*startPeriod.*")


@responses.activate
def test_year_retry_preserves_age_filter():
    """The age filter must survive the year-filtered-404 -> no-year-retry path.

    Mirrors test_year_retry_preserves_dim_filters: the retry call sites in
    _fetch_indicator_with_fallback each have to forward age_filter=, or a
    filtered request quietly returns the auto-collapsed band instead.
    """
    _reset()
    responses.add(responses.GET, YEAR_FILTERED, body="Not Found", status=404)
    responses.add(responses.GET, CME_PATTERN, body=BANDS_CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        year=2020, age="Y15T19",
    )
    # Without age_filter= on the retry call this would collapse to {"Y0T14"}.
    assert set(df["age"].unique()) == {"Y15T19"}


@responses.activate
def test_age_and_sex_filters_compose():
    _reset()
    body = (
        "DATAFLOW,REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,"
        "OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
        "CME,BRA,CME_MRY0T4,F,Y0T14,2020,10,D_PER_1000,AVAILABLE,SURVEY\n"
        "CME,BRA,CME_MRY0T4,F,Y15T19,2020,11,D_PER_1000,AVAILABLE,SURVEY\n"
        "CME,BRA,CME_MRY0T4,M,Y0T14,2020,12,D_PER_1000,AVAILABLE,SURVEY\n"
        "CME,BRA,CME_MRY0T4,M,Y15T19,2020,13,D_PER_1000,AVAILABLE,SURVEY\n"
    )
    _mock(body)
    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        sex="F", age="Y15T19",
    )
    assert set(df["sex"].unique()) == {"F"}
    assert set(df["age"].unique()) == {"Y15T19"}
