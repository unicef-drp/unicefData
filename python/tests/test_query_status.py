"""Tests for query status codes on empty results.

Verifies that unicefData() sets df.attrs["query_status"] correctly.
All tests use mocked HTTP responses — no network calls.

See docs/QUERY_STATUS_CODES.md for the full spec.
"""

import re
import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.sdmx_client import SDMXError, SDMXNotFoundError


BASE_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data"
SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")

MNCH_BRA_CSV = (
    "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    "MNCH,BRA,MNCH_CSEC,_T,2015,55.5,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2016,55.6,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2017,55.8,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2018,56.1,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2019,56.4,PCT,AVAILABLE,SURVEY\n"
)

MNCH_BRA_GAP_CSV = (
    "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    "MNCH,BRA,MNCH_CSEC,_T,2015,55.5,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2019,56.4,PCT,AVAILABLE,SURVEY\n"
)

MNCH_BRA_YEAR_LIST_GAP_CSV = (
    "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    "MNCH,BRA,MNCH_CSEC,_T,2015,55.5,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2017,55.8,PCT,AVAILABLE,SURVEY\n"
    "MNCH,BRA,MNCH_CSEC,_T,2019,56.4,PCT,AVAILABLE,SURVEY\n"
)

EMPTY_CSV = "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS\n"

MNCH_ARG_CSV = (
    "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    "MNCH,ARG,MNCH_CSEC,_T,2020,32.1,PCT,AVAILABLE,SURVEY\n"
)


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _reset():
    """Reset module state and disable metadata sync before each test."""
    _umod._client = None
    _umod.MetadataSync = _FakeSync


def _mock(csv_body, url_pattern=None):
    """Register mocked response + catch-all 404."""
    if url_pattern and csv_body:
        responses.add(responses.GET, url_pattern, body=csv_body, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)


MNCH_PATTERN = re.compile(rf"{re.escape(BASE_URL)}/UNICEF,MNCH.*MNCH_CSEC.*")


@responses.activate
def test_ok():
    _reset()
    _mock(MNCH_BRA_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], dataflow="MNCH", diagnose=True)
    assert len(df) > 0
    assert df.attrs.get("query_status") == "ok"


@responses.activate
def test_year_not_found_gap():
    _reset()
    _mock(MNCH_BRA_GAP_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2017, dataflow="MNCH", diagnose=True)
    assert len(df) == 0
    assert df.attrs["query_status"] == "year_not_found"
    assert 2015 in df.attrs["available_years"]
    assert 2019 in df.attrs["available_years"]
    assert df.attrs["nearest_year"] in (2015, 2019)


@responses.activate
def test_year_beyond_range_future():
    _reset()
    _mock(MNCH_BRA_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2025, dataflow="MNCH", diagnose=True)
    assert len(df) == 0
    assert df.attrs["query_status"] == "year_beyond_range"
    assert df.attrs["nearest_year"] == 2019
    assert "outside" in df.attrs["message"].lower()


@responses.activate
def test_year_beyond_range_past():
    _reset()
    _mock(MNCH_BRA_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2010, dataflow="MNCH", diagnose=True)
    assert len(df) == 0
    assert df.attrs["query_status"] == "year_beyond_range"
    assert df.attrs["nearest_year"] == 2015
    assert df.attrs["available_years"] == [2015, 2016, 2017, 2018, 2019]


@responses.activate
def test_country_not_found():
    _reset()
    # Both fetches return ARG-only data
    responses.add(responses.GET, MNCH_PATTERN, body=MNCH_ARG_CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, MNCH_PATTERN, body=MNCH_ARG_CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], dataflow="MNCH", diagnose=True)
    assert len(df) == 0
    assert df.attrs["query_status"] == "country_not_found"
    assert "ARG" in df.attrs.get("available_countries", [])


@responses.activate
def test_indicator_not_found():
    _reset()
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)
    with pytest.raises(SDMXNotFoundError):
        unicefData(indicator="COMPLETELY_FAKE_XYZ", countries=["BRA"], diagnose=True)


@responses.activate
def test_attrs_survive():
    _reset()
    _mock(MNCH_BRA_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2025, dataflow="MNCH", diagnose=True)
    for key in ["query_status", "query_indicator", "query_countries", "available_years", "nearest_year", "message"]:
        assert key in df.attrs, f"Missing attr: {key}"
    assert isinstance(df.attrs["available_years"], list)
    assert isinstance(df.attrs["message"], str)
    assert len(df.attrs["message"]) > 0


@responses.activate
def test_year_range_beyond():
    _reset()
    _mock(MNCH_BRA_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year="2025:2028", dataflow="MNCH", diagnose=True)
    assert len(df) == 0
    assert df.attrs["query_status"] == "year_beyond_range"
    assert "2025" in df.attrs["message"]


@responses.activate
def test_year_list_not_found_gap():
    _reset()
    _mock(MNCH_BRA_YEAR_LIST_GAP_CSV, MNCH_PATTERN)
    df = unicefData(
        indicator="MNCH_CSEC",
        countries=["BRA"],
        year="2016,2018",
        dataflow="MNCH",
        diagnose=True,
    )
    assert len(df) == 0
    assert df.attrs["query_status"] == "year_not_found"
    assert df.attrs["available_years"] == [2015, 2017, 2019]
    # 2016 and 2018 are each a year from 2015, 2017 and 2019: the earlier on a
    # tie, as in R and Stata.
    assert df.attrs["nearest_year"] == 2015


# ---------------------------------------------------------------------------
# diagnose=False (default) — no status attrs, server-side filter
# ---------------------------------------------------------------------------

@responses.activate
def test_default_no_diagnose_returns_data():
    """diagnose=False with matching data → data returned, no status attrs."""
    _reset()
    _mock(MNCH_BRA_CSV, MNCH_PATTERN)
    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], dataflow="MNCH")
    assert len(df) > 0
    # No query_status attr when diagnose=False
    assert df.attrs.get("query_status") in ("ok", None)


@responses.activate
def test_default_no_diagnose_empty_no_attrs():
    """diagnose=False with empty result → empty DataFrame, no status attrs."""
    _reset()
    # Return empty CSV for any query
    responses.add(responses.GET, MNCH_PATTERN, body=EMPTY_CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2020, dataflow="MNCH")
    assert len(df) == 0
    # No diagnostic attrs when diagnose=False
    assert "available_years" not in df.attrs
    assert "nearest_year" not in df.attrs


@responses.activate
def test_default_404_with_year_tries_fallback_with_the_years():
    """404 with years, and the retry has none of them: the fallback dataflows
    are still tried, and one that has the year serves it (as in R)."""
    _reset()
    global_pattern = re.compile(rf"{re.escape(BASE_URL)}/UNICEF,GLOBAL_DATAFLOW.*MNCH_CSEC.*")
    # MNCH: 404 with the year, then 2015-2019 without it (no 2022)
    responses.add(responses.GET, MNCH_PATTERN, body="Not Found", status=404)
    responses.add(responses.GET, MNCH_PATTERN, body=MNCH_BRA_CSV, status=200, content_type="text/csv")
    # GLOBAL_DATAFLOW, the last resort: has 2022
    responses.add(
        responses.GET, global_pattern, status=200, content_type="text/csv",
        body=(
            "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
            "GLOBAL_DATAFLOW,BRA,MNCH_CSEC,_T,2022,57.0,PCT,AVAILABLE,SURVEY\n"
        ),
    )
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2022, dataflow="MNCH")
    assert len(df) == 1
    assert df.attrs.get("dataflow") == "GLOBAL_DATAFLOW"


@responses.activate
def test_year_miss_after_the_country_filter_tries_fallback_with_the_years():
    """Rows in the years only for another country, and the retry without
    them has none of the years for BRA: the fallback dataflows are still
    tried, as after a 404 (#203 review)."""
    _reset()
    global_pattern = re.compile(rf"{re.escape(BASE_URL)}/UNICEF,GLOBAL_DATAFLOW.*MNCH_CSEC.*")
    # MNCH: ARG only in 2022, then BRA 2015-2019 without the year
    responses.add(
        responses.GET, MNCH_PATTERN, status=200, content_type="text/csv",
        body=(
            "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
            "MNCH,ARG,MNCH_CSEC,_T,2022,30.0,PCT,AVAILABLE,SURVEY\n"
        ),
    )
    responses.add(responses.GET, MNCH_PATTERN, body=MNCH_BRA_CSV, status=200, content_type="text/csv")
    responses.add(
        responses.GET, global_pattern, status=200, content_type="text/csv",
        body=(
            "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
            "GLOBAL_DATAFLOW,BRA,MNCH_CSEC,_T,2022,57.0,PCT,AVAILABLE,SURVEY\n"
        ),
    )
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2022, dataflow="MNCH")
    assert len(df) == 1
    assert df.attrs.get("dataflow") == "GLOBAL_DATAFLOW"


@responses.activate
def test_a_failed_retry_without_the_years_is_an_error_not_no_data():
    """The retry without the years fails (server error): an error, not an
    empty frame claiming no data in any year (#203 review)."""
    _reset()
    responses.add(
        responses.GET, MNCH_PATTERN, status=200, content_type="text/csv",
        body=(
            "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
            "MNCH,ARG,MNCH_CSEC,_T,2022,30.0,PCT,AVAILABLE,SURVEY\n"
        ),
    )
    responses.add(responses.GET, MNCH_PATTERN, body="Server Error", status=500)
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    with pytest.raises(SDMXError):
        unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2022, dataflow="MNCH")


@responses.activate
def test_default_404_with_year_retries_without():
    """diagnose=False: 404 with year filter → retry without → return filtered data."""
    _reset()
    # First call with year filter → 404 (survey dataflow quirk)
    responses.add(responses.GET, MNCH_PATTERN, body="Not Found", status=404)
    # Retry without year filter → returns data
    responses.add(responses.GET, MNCH_PATTERN, body=MNCH_BRA_CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)

    df = unicefData(indicator="MNCH_CSEC", countries=["BRA"], year=2017, dataflow="MNCH")
    # Should have data (2017 exists in MNCH_BRA_CSV)
    assert len(df) > 0

