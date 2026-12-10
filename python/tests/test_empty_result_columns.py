"""
An empty result keeps its columns (#237).

Before the fix, a call that returned no rows gave a DataFrame with no columns,
so ``df["iso3"]`` raised ``KeyError`` on a valid empty answer. The empty long
result now carries the core columns of docs/ARCHITECTURE.md section 5.1, with
their types, and keeps its attrs (query_status, message). Offline: the HTTP
layer is mocked with the same 18-row frame as test_selection_parity.py.
"""

import warnings

import pandas as pd
import pytest
import responses

import importlib

from unicefdata import unicefData

# Not "import unicefdata.unicefdata as _umod": the package exports a function
# of that name, so the import binds the function, not the module.
_umod = importlib.import_module("unicefdata.unicefdata")
from tests.test_selection_parity import _csv, _mock

CORE = ["iso3", "country", "period", "geo_type", "indicator", "indicator_name",
        "value", "unit"]


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


@pytest.fixture(autouse=True)
def _offline(monkeypatch):
    monkeypatch.setattr(_umod, "_client", None)
    monkeypatch.setattr(_umod, "MetadataSync", _FakeSync)


def _get(**kwargs):
    _mock(_csv())
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return unicefData(indicator="CME_MRY0T4", countries=["BRA"],
                          dataflow="CME", quiet=True, **kwargs)


@responses.activate
def test_c04_empty_result_has_the_core_columns():
    # Selection case C04: a selection that matches nothing.
    df = _get(wealth="Q9")
    assert df.empty
    assert df.attrs.get("query_status") == "filtered_to_empty"
    assert df.attrs.get("message")
    assert list(df.columns) == CORE


@responses.activate
def test_empty_result_column_types():
    df = _get(wealth="Q9")
    for col in ("period", "value"):
        assert pd.api.types.is_float_dtype(df[col]), col
    assert pd.api.types.is_integer_dtype(df["geo_type"])
    for col in ("iso3", "country", "indicator", "indicator_name", "unit"):
        assert pd.api.types.is_string_dtype(df[col]) or df[col].dtype == object, col


@responses.activate
def test_code_for_the_normal_case_runs_on_the_empty_one():
    df = _get(wealth="Q9")
    # A count by country, the kind of line #237 saw fail with KeyError.
    assert df.groupby("iso3").size().empty
    assert df.loc[df["geo_type"] == 0, ["iso3", "value"]].empty


@responses.activate
def test_empty_core_columns_are_a_prefix_of_the_non_empty_ones():
    full = _get()
    empty = _get(wealth="Q9")
    assert len(full) > 0
    assert list(full.columns)[:len(CORE)] == CORE
    assert list(empty.columns) == CORE


@responses.activate
def test_simplify_keeps_the_same_columns_as_on_a_non_empty_result():
    full = _get(simplify=True)
    empty = _get(wealth="Q9", simplify=True)
    assert empty.empty
    assert list(empty.columns) == list(full.columns)


@responses.activate
def test_raw_empty_result_is_unchanged():
    # raw returns the data as served; an empty raw result is not touched.
    df = _get(wealth="Q9", raw=True)
    assert df.empty
    assert "iso3" not in df.columns
