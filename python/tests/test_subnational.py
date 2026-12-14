"""Subnational dataflows are restricted by default (spec `resolver.subnational`).

The same rule in R (test-subnational.R) and Stata (QA DET-14, DET-39); the
live cases GET-K02 and GET-K03 hold the three to it on the API. Offline: the
client is mocked, and a request that should not be sent fails the test.
"""
from __future__ import annotations

import importlib
import warnings
from pathlib import Path

import pandas as pd
import pytest
import yaml

from unicefdata.resolver import SUBNATIONAL_PATTERNS, drop_subnational, is_subnational
from unicefdata.sdmx_client import InvalidRequestError, SDMXNotFoundError

ROOT = Path(__file__).resolve().parents[2]
# The module, not the function the package exports under the same name.
U = importlib.import_module("unicefdata.unicefdata")


def test_patterns_are_the_spec_s():
    spec = yaml.safe_load((ROOT / "spec" / "unicefdata_api.yaml").read_text(encoding="utf-8"))
    assert tuple(spec["resolver"]["subnational"]["patterns"]) == SUBNATIONAL_PATTERNS


@pytest.mark.parametrize("flow,want", [
    ("EDUCATION_FLS_SUBNATIONAL", True),
    ("CME_SUBNATIONAL", True),
    ("cme_subnational", True),           # upper case
    ("WASH_HOUSEHOLD_SUBNAT", True),
    ("CME_SUBNAT_BGD", True),            # *_SUBNAT_*
    ("X_SUB", True),
    ("CME", False),
    ("NUTRITION", False),
    ("GLOBAL_DATAFLOW", False),
    ("SUBNATIONAL", False),              # no underscore before it
    ("", False),
    (None, False),
])
def test_is_subnational(flow, want):
    assert is_subnational(flow) is want


def test_drop_subnational_keeps_the_order():
    kept, dropped = drop_subnational(["CME", "CME_SUBNATIONAL", "GLOBAL_DATAFLOW", "X_SUBNAT"])
    assert kept == ["CME", "GLOBAL_DATAFLOW"]
    assert dropped == ["CME_SUBNATIONAL", "X_SUBNAT"]


class _NoRequest:
    """A client that fails the test if a request is sent."""

    def fetch_indicator(self, **kw):  # pragma: no cover - reached only on a bug
        raise AssertionError(f"a request was sent: {kw.get('dataflow')}")


class _Serves:
    """A client that serves one row from every dataflow, recording them."""

    def __init__(self):
        self.tried = []

    def fetch_indicator(self, **kw):
        self.tried.append(kw["dataflow"])
        df = pd.DataFrame({"indicator": [kw["indicator_code"]], "iso3": ["BGD"],
                           "period": [2020.0], "value": [1.0]})
        df.attrs["dataflow"] = kw["dataflow"]
        return df


class _NotFound:
    def __init__(self):
        self.tried = []

    def fetch_indicator(self, **kw):
        self.tried.append(kw["dataflow"])
        raise SDMXNotFoundError("mock 404")


def test_an_explicit_subnational_dataflow_is_refused_before_any_request():
    with pytest.raises(InvalidRequestError, match="subnational=True"):
        U._fetch_indicator_with_fallback(client=_NoRequest(), indicator_code="ED_FLS_NUM_GAP_SEX",
                                         dataflow="EDUCATION_FLS_SUBNATIONAL", max_retries=1)


def test_the_error_names_the_dataflow_and_is_an_invalid_request():
    with pytest.raises(InvalidRequestError) as err:
        U._fetch_indicator_with_fallback(client=_NoRequest(), indicator_code="ED_FLS_NUM_GAP_SEX",
                                         dataflow="education_fls_subnational", max_retries=1)
    assert "EDUCATION_FLS_SUBNATIONAL" in str(err.value)
    assert "restricted by default" in str(err.value)
    assert isinstance(err.value, ValueError)  # InvalidRequestError is a ValueError


def test_with_subnational_the_dataflow_is_requested_with_a_note(capsys):
    client = _Serves()
    df = U._fetch_indicator_with_fallback(client=client, indicator_code="ED_FLS_NUM_GAP_SEX",
                                          dataflow="EDUCATION_FLS_SUBNATIONAL", max_retries=1,
                                          subnational=True)
    assert client.tried == ["EDUCATION_FLS_SUBNATIONAL"]
    assert not df.empty
    assert "can be very large" in capsys.readouterr().out


def test_fallbacks_leave_subnational_dataflows_out_by_default():
    client = _NotFound()
    with pytest.raises(SDMXNotFoundError) as err:
        U._fetch_indicator_with_fallback(client=client, indicator_code="CME_MRY0T4",
                                         dataflow=None, max_retries=1)
    assert "CME_SUBNATIONAL" not in client.tried
    assert client.tried  # the others were tried
    assert "CME_SUBNATIONAL" not in err.value.tried_fallbacks  # nor listed as tried
    # ... but named as not tried, after the tried list, as in R and Stata (#462)
    msg = str(err.value)
    tried_line = next(l for l in msg.splitlines() if "Tried dataflows:" in l)
    assert "CME_SUBNATIONAL" not in tried_line
    assert "Not tried without subnational=True: CME_SUBNATIONAL" in msg


def test_fallbacks_reach_subnational_dataflows_with_subnational():
    client = _NotFound()
    with pytest.raises(SDMXNotFoundError) as err:
        U._fetch_indicator_with_fallback(client=client, indicator_code="CME_MRY0T4",
                                         dataflow=None, max_retries=1, subnational=True)
    assert "CME_SUBNATIONAL" in client.tried
    assert "Not tried" not in str(err.value)  # nothing was skipped


def test_a_call_that_finds_data_names_no_skipped_dataflow(capsys, caplog):
    """The skipped dataflows are named only when nothing is found (#462): R
    named them on every call; here they stay in the log at INFO."""
    caplog.set_level("WARNING")
    client = _Serves()
    df = U._fetch_indicator_with_fallback(client=client, indicator_code="CME_MRY0T4",
                                          dataflow=None, max_retries=1)
    assert not df.empty
    out = capsys.readouterr()
    assert "Not tried" not in out.out + out.err
    assert "Not tried" not in caplog.text


def _fetch_several(monkeypatch, client, indicators, **kw):
    monkeypatch.setattr(U, "_client", client)
    return U._fetch_with_fallback(indicators=indicators, dataflow=kw.pop("dataflow", None),
                                  max_retries=1, **kw)


def test_several_indicators_skip_the_subnational_one_with_a_warning(monkeypatch):
    # ED_FLS_NUM_GAP_SEX's first dataflow is subnational in the shipped metadata
    assert is_subnational(U.resolve_dataflows("ED_FLS_NUM_GAP_SEX")[0])
    client = _Serves()
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        out = _fetch_several(monkeypatch, client, ["ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"])
    assert list(out["indicator"].unique()) == ["CME_MRY0T4"]
    assert not any(is_subnational(d) for d in client.tried)
    msgs = [str(w.message) for w in caught]
    assert any("Skipping ED_FLS_NUM_GAP_SEX" in m and "subnational=True" in m for m in msgs)


def test_several_indicators_all_skipped_is_an_invalid_request(monkeypatch):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        with pytest.raises(InvalidRequestError, match="Every indicator requested"):
            _fetch_several(monkeypatch, _NoRequest(), ["ED_FLS_NUM_GAP_SEX", "ED_FLS_READ_GAP_SEX"])


def test_one_indicator_is_the_error_not_a_skip(monkeypatch):
    with pytest.raises(InvalidRequestError, match="contains subnational data"):
        _fetch_several(monkeypatch, _NoRequest(), ["ED_FLS_NUM_GAP_SEX"])


def test_several_indicators_with_subnational_fetch_both(monkeypatch):
    client = _Serves()
    out = _fetch_several(monkeypatch, client, ["ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"], subnational=True)
    assert set(out["indicator"]) == {"ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"}


def test_unicefData_takes_subnational_and_passes_it_down(monkeypatch):
    seen = {}

    def fake(**kw):
        seen.update(kw)
        return pd.DataFrame()

    monkeypatch.setattr(U, "_fetch_with_fallback", fake)
    for value in (False, True):
        try:
            U.unicefData("CME_MRY0T4", countries=["BGD"], subnational=value)
        except Exception:
            pass  # an empty result may raise or warn; only the argument matters here
        assert seen.get("subnational") is value
