"""Several indicators, one served by no dataflow (#467), and query_status on
every call (spec query_status_rule, statuses.partial).

The others' rows are returned, the missing one is named in a warning with
code indicator_not_served and in attrs["failed_indicators"], and the call's
status is partial, with or without diagnose. When no indicator has rows and
one or more is served by no dataflow, the call is the not-found error naming
each of them; when every one is served, the result is empty with the last
one's status. A failed request (not a 404) is an error, whatever the others
returned. One skipped for a subnational first dataflow has an entry too
(subnational_required).

The same rules in R (test-indicator-not-served.R) and Stata (QA DET-50); the
live case GET-K05 holds the three to it on the API. Offline: the client is
mocked.
"""
from __future__ import annotations

import importlib
import warnings

import pandas as pd
import pytest

from unicefdata.sdmx_client import SDMXNotFoundError, SDMXServerError

# The module, not the function the package exports under the same name.
U = importlib.import_module("unicefdata.unicefdata")

SERVED = "CME_MRY0T4"
SERVED2 = "CME_MRM0"
MISSING = "CME_NOT_AN_INDICATOR"
MISSING2 = "CME_NOT_AN_INDICATOR_2"
COUNTRY_MISS = "NT_ANT_HAZ_NE2"
FAILS = "CME_MRY1T4"


class _Client:
    """Serves SERVED and SERVED2, 404 for MISSING*, no rows for the country
    for COUNTRY_MISS, and a server error for FAILS."""

    def __init__(self):
        self.asked = []

    def fetch_indicator(self, **kw):
        code = kw["indicator_code"]
        self.asked.append((code, kw["dataflow"]))
        if code in (SERVED, SERVED2):
            df = pd.DataFrame({"indicator": [code, code], "iso3": ["BGD", "BGD"],
                               "country": ["Bangladesh", "Bangladesh"],
                               "period": [2019.0, 2020.0], "value": [30.0, 29.0]})
            df.attrs["dataflow"] = kw["dataflow"]
            return df
        if code == COUNTRY_MISS:
            df = pd.DataFrame()
            df.attrs["query_status"] = "country_not_found"
            df.attrs["message"] = f"{code}: no data for BGD in any year; other countries have data for this indicator."
            return df
        if code == FAILS:
            raise SDMXServerError("Request failed: HTTP 503 after 1 attempts")
        raise SDMXNotFoundError("mock 404")

    def unknown_area_codes(self, countries):
        return []


class _NoSync:
    def ensure_synced(self, **kwargs):
        return False


@pytest.fixture
def client(monkeypatch):
    c = _Client()
    monkeypatch.setattr(U, "_client", c)
    monkeypatch.setattr(U, "MetadataSync", _NoSync, raising=False)
    return c


def _get(indicators, **kw):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = U.unicefData(indicators, countries=["BGD"], rdm_metadata=False,
                          nometadata=True, **kw)
    return df, [str(w.message) for w in caught]


@pytest.mark.parametrize("diagnose", [False, True])
def test_one_of_two_not_served_keeps_the_others_rows(client, diagnose):
    df, said = _get([MISSING, SERVED], diagnose=diagnose)
    assert set(df["indicator"]) == {SERVED}
    assert len(df) == 2
    assert df.attrs["query_status"] == "partial"
    entry = df.attrs["failed_indicators"][MISSING]
    assert entry["query_status"] == "indicator_not_served"
    assert entry["message"].startswith(f"{MISSING}: served by no dataflow (tried: CME")
    assert entry["message"].endswith("; the other indicators are returned")
    assert list(df.attrs["failed_indicators"]) == [MISSING]
    codes = [w["code"] for w in df.attrs["warnings"]]
    assert codes[0] == "indicator_not_served"
    assert df.attrs["warnings"][0]["message"] == entry["message"]
    assert "CME_SUBNATIONAL" in df.attrs["warnings"][0]["hint"]  # not tried
    assert sum(entry["message"] == m for m in said) == 1
    assert df.attrs["message"] == f"no rows for {MISSING} (failed_indicators gives each one's status)"


def test_every_indicator_not_served_is_the_error_naming_each(client):
    with pytest.raises(SDMXNotFoundError) as err:
        _get([MISSING, MISSING2])
    msg = str(err.value)
    assert msg.startswith(f"Not Found (404): no dataflow serves {MISSING}, {MISSING2}.")
    assert "Tried dataflows:" in msg
    assert err.value.not_served == [MISSING, MISSING2]


def test_no_rows_a_country_miss_and_one_not_served_is_the_error(client):
    """D4: the error stands when nothing came back and one is not served
    (Stata DL-24 d; the #204 review)."""
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        with pytest.raises(SDMXNotFoundError) as err:
            U.unicefData([COUNTRY_MISS, MISSING], countries=["BGD"], rdm_metadata=False,
                         nometadata=True)
    assert f"no dataflow serves {MISSING}." in str(err.value)
    assert COUNTRY_MISS not in str(err.value).splitlines()[0]
    # the served one's reason is said before the error, as in R and Stata
    assert any(f"{COUNTRY_MISS}: no data for BGD in any year" in str(w.message) for w in caught)


def test_no_rows_every_one_served_is_empty_with_the_last_status(client):
    df, said = _get([COUNTRY_MISS, COUNTRY_MISS])
    assert df.empty
    assert df.attrs["query_status"] == "country_not_found"


def test_a_country_miss_beside_rows_is_partial_on_every_call(client):
    df, said = _get([COUNTRY_MISS, SERVED])
    assert set(df["indicator"]) == {SERVED}
    assert df.attrs["query_status"] == "partial"
    assert df.attrs["failed_indicators"][COUNTRY_MISS]["query_status"] == "country_not_found"
    assert "warnings" not in df.attrs or not any(
        w["code"] == "indicator_not_served" for w in df.attrs["warnings"])


def test_a_failed_request_is_an_error_whatever_the_others_returned(client):
    """D5: an outage never looks like complete data (spec errors.api_failure)."""
    with pytest.raises(SDMXServerError):
        _get([SERVED, FAILS])


def test_a_subnational_skip_beside_rows_has_its_own_entry(client):
    df, said = _get(["ED_FLS_NUM_GAP_SEX", SERVED])
    assert set(df["indicator"]) == {SERVED}
    assert df.attrs["query_status"] == "partial"
    entry = df.attrs["failed_indicators"]["ED_FLS_NUM_GAP_SEX"]
    assert entry["query_status"] == "subnational_required"
    assert entry["message"] == ("Skipping ED_FLS_NUM_GAP_SEX: subnational dataflow "
                                "EDUCATION_FLS_SUBNATIONAL requires subnational=True")
    assert df.attrs["warnings"][0]["code"] == "subnational_required"
    assert df.attrs["warnings"][0]["hint"] == "add subnational=True to fetch EDUCATION_FLS_SUBNATIONAL"


@pytest.mark.parametrize("indicators", [[SERVED], [SERVED, SERVED2]])
def test_ok_on_every_call_without_diagnose(client, indicators):
    df, said = _get(indicators)
    assert not df.empty
    assert df.attrs["query_status"] == "ok"
    assert "failed_indicators" not in df.attrs
    assert "message" not in df.attrs


@pytest.mark.parametrize("fmt", ["wide", "wide_indicators"])
def test_partial_survives_the_wide_formats(client, fmt):
    df, said = _get([MISSING, SERVED], format=fmt)
    assert df.attrs["query_status"] == "partial"
    assert list(df.attrs["failed_indicators"]) == [MISSING]


def test_raw_is_partial_too(client):
    df, said = _get([MISSING, SERVED], raw=True)
    assert df.attrs["query_status"] == "partial"
    assert df.attrs["failed_indicators"][MISSING]["query_status"] == "indicator_not_served"


def test_one_indicator_not_served_is_still_the_error(client):
    with pytest.raises(SDMXNotFoundError) as err:
        _get([MISSING])
    assert "not found in any dataflow" in str(err.value)
    assert not hasattr(err.value, "not_served")


class _Empty:
    """Every dataflow answers with no rows."""

    def fetch_indicator(self, **kw):
        return pd.DataFrame()


def test_a_server_side_empty_with_a_year_is_no_data():
    df = U._fetch_indicator_with_fallback(client=_Empty(), indicator_code=SERVED,
                                          dataflow="CME", start_year=2020, end_year=2020,
                                          max_retries=1)
    assert df.empty
    assert df.attrs["query_status"] == "no_data"
    assert df.attrs["message"] == f"{SERVED}: the request returned no data; diagnose tells why"


def test_every_dataflow_empty_is_no_data_not_a_404_message():
    """The status was indicator_not_found, with the not-found error's
    "Not Found (404)" message, though every dataflow answered (#467)."""
    df = U._fetch_indicator_with_fallback(client=_Empty(), indicator_code=SERVED,
                                          dataflow=None, max_retries=1)
    assert df.attrs["query_status"] == "no_data"
    assert "404" not in df.attrs["message"]
