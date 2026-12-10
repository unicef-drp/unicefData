"""#C4 (issue #98) — first-class disaggregation kwargs on unicefData().

wealth_quintile / residence / education_level / disability_status override the
default collapse-to-total during post-fetch cleaning, mirroring sex=. The
selection rule (one code, several, ALL; fail closed) is tested in
test_selection_parity.py. All tests use
mocked HTTP responses (no network), modelled on test_query_status.py.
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


def _csv(dim_col, values):
    header = (
        f"DATAFLOW,REF_AREA,INDICATOR,SEX,{dim_col},TIME_PERIOD,"
        "OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    )
    rows = "".join(
        f"CME,BRA,CME_MRY0T4,_T,{v},2020,{10 + i},D_PER_1000,AVAILABLE,SURVEY\n"
        for i, v in enumerate(values)
    )
    return header + rows


WEALTH_CSV = _csv("WEALTH_QUINTILE", ["_T", "Q1", "Q2"])
RESIDENCE_CSV = _csv("RESIDENCE", ["_T", "U", "R"])
EDUCATION_CSV = _csv("EDUCATION_LEVEL", ["_T", "ISCED11_1", "ISCED11_2"])
DISABILITY_CSV = _csv("DISABILITY_STATUS", ["_T", "PWD"])


@responses.activate
def test_wealth_quintile_override():
    _reset(); _mock(WEALTH_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", wealth_quintile="Q1")
    assert "wealth_quintile" in df.columns
    assert set(df["wealth_quintile"].unique()) == {"Q1"}


@responses.activate
def test_wealth_quintile_default_collapses_to_total():
    # CME_MRY0T4 has WEALTH_QUINTILE in disaggregations_with_totals -> default _T.
    _reset(); _mock(WEALTH_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME")
    assert set(df["wealth_quintile"].unique()) == {"_T"}


@responses.activate
def test_residence_override():
    _reset(); _mock(RESIDENCE_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", residence="U")
    assert "residence" in df.columns
    assert set(df["residence"].unique()) == {"U"}


@responses.activate
def test_education_level_override():
    _reset(); _mock(EDUCATION_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", education_level="ISCED11_1")
    assert "education_level" in df.columns
    assert set(df["education_level"].unique()) == {"ISCED11_1"}


@responses.activate
def test_disability_status_override():
    _reset(); _mock(DISABILITY_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", disability_status="PWD")
    assert "disability_status" in df.columns
    assert set(df["disability_status"].unique()) == {"PWD"}


@responses.activate
def test_requested_value_absent_returns_empty():
    # Fail closed, as in Stata and R: Q5 is not served, so the answer is no
    # rows - not every quintile (the behaviour before 3 Dec 2026), and not an
    # "indicator not found" from walking the dataflow cascade.
    _reset(); _mock(WEALTH_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", wealth_quintile="Q5")
    assert df.empty
    assert df.attrs.get("query_status") == "filtered_to_empty"


@responses.activate
def test_no_dim_kwargs_unchanged_behaviour():
    # Regression: with no first-class dim kwargs, behaviour is the pre-#C4 default.
    _reset(); _mock(RESIDENCE_CSV)
    df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME")
    # RESIDENCE is not in CME_MRY0T4's totals metadata, but _T is served, and
    # the default is _T wherever it is served (3 Dec 2026; before, a dimension
    # the metadata did not list was left unfiltered: _T, U and R).
    assert set(df["residence"].unique()) == {"_T"}


# A year filter adds startPeriod=/endPeriod= to the query string; the no-year
# retry has neither. Match on startPeriod to 404 the year-filtered request only.
YEAR_FILTERED = re.compile(r"https://sdmx\.data\.unicef\.org/.*startPeriod.*")


@responses.activate
def test_year_retry_preserves_dim_filters():
    """Copilot #112: a year-filtered 404 falls back to a no-year retry, and the
    first-class dim filter must survive that retry.

    Survey dataflows 404 a specific country+year that has no data; the fetch then
    retries without period params and filters client-side. Before the
    ``dim_filters=`` fix on that retry call, wealth_quintile/residence/etc. were
    silently dropped on the retry path, so a filtered request quietly returned
    every disaggregation instead of the requested one. Exercises the initial-404
    -> no-year-200 path the other tests never hit.
    """
    _reset()
    # Year-filtered request 404s. Registered first so it wins for any URL with
    # startPeriod; the no-year retry (no startPeriod) falls through to the 200.
    responses.add(responses.GET, YEAR_FILTERED, body="Not Found", status=404)
    responses.add(responses.GET, CME_PATTERN, body=WEALTH_CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        year=2020, wealth_quintile="Q1",
    )
    assert "wealth_quintile" in df.columns
    # Without dim_filters= on the retry call this would be {"_T", "Q1", "Q2"}.
    assert set(df["wealth_quintile"].unique()) == {"Q1"}
