"""
The SDMX CSV is read with fixed column types, not guessed ones (#350).

``pd.read_csv`` without ``dtype`` guesses each column's type chunk by chunk.
COUNTRY_NOTES is empty in most rows and text in a few, so on a large
response (the CME fetches of example 09) different chunks got different
types: a DtypeWarning, and a column of floats (NaN) and strings mixed.
``read_sdmx_csv`` reads every column as text, then makes OBS_VALUE and the
bounds numbers (docs/ARCHITECTURE.md, section 5) and an annual TIME_PERIOD a
number, as before. Offline: the HTTP layer is mocked.
"""

import importlib
import warnings
from io import StringIO

import pandas as pd
import pytest
import responses

from unicefdata import unicefData
from unicefdata.sdmx_client import read_sdmx_csv
from tests.test_selection_parity import _mock

_umod = importlib.import_module("unicefdata.unicefdata")

HEADER = ("DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,LOWER_BOUND,"
          "UPPER_BOUND,UNIT_MEASURE,UNIT_MULTIPLIER,COUNTRY_NOTES\n")

# Rows past which pandas' chunked type guessing splits a column (measured
# with pandas 2.x: about 100,000 rows of this width warn, 50,000 do not).
N_BIG = 120_000


def _csv(n, notes_from, period=lambda i: str(1950 + i % 70)):
    rows = "".join(
        f"CME,BRA,CME_MRY0T4,_T,{period(i)},{i / 10},{i / 10 - 1},{i / 10 + 1},"
        f"D_PER_1000,0,{'Revised estimate' if i >= notes_from else ''}\n"
        for i in range(n)
    )
    return HEADER + rows


BIG = _csv(N_BIG, N_BIG - 10)


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


@pytest.fixture(autouse=True)
def _offline(monkeypatch):
    monkeypatch.setattr(_umod, "_client", None)
    monkeypatch.setattr(_umod, "MetadataSync", _FakeSync)


def _dtype_warnings(fn):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        out = fn()
    return out, [w for w in caught if issubclass(w.category, pd.errors.DtypeWarning)]


def test_fixture_makes_pandas_guess_mixed_types():
    # Guards the fixture: without dtype, pandas warns on it.
    _, warned = _dtype_warnings(lambda: pd.read_csv(StringIO(BIG)))
    assert warned


def test_read_sdmx_csv_types_without_warning():
    df, warned = _dtype_warnings(lambda: read_sdmx_csv(BIG))
    assert not warned
    for col in ("OBS_VALUE", "LOWER_BOUND", "UPPER_BOUND"):
        assert pd.api.types.is_float_dtype(df[col]), col
    assert pd.api.types.is_integer_dtype(df["TIME_PERIOD"])
    notes = df["COUNTRY_NOTES"]
    assert notes.dropna().map(type).eq(str).all()
    assert notes.notna().sum() == 10
    # Text attributes stay text, even when they look like numbers
    assert df["UNIT_MULTIPLIER"].map(type).eq(str).all()


def test_read_sdmx_csv_monthly_period_stays_as_served():
    df = read_sdmx_csv(_csv(3, 99, period=lambda i: f"2020-0{i + 1}"))
    assert list(df["TIME_PERIOD"]) == ["2020-01", "2020-02", "2020-03"]
    assert pd.api.types.is_float_dtype(df["OBS_VALUE"])


@responses.activate
def test_large_fetch_prints_no_dtype_warning():
    _mock(BIG)
    df, warned = _dtype_warnings(lambda: unicefData(
        indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
        raw=True, quiet=True))
    assert not warned, [str(w.message) for w in warned]
    assert len(df) == N_BIG
    assert df["COUNTRY_NOTES"].dropna().map(type).eq(str).all()


@responses.activate
def test_default_output_types_follow_the_spec():
    _mock(_csv(5, 3))
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        df = unicefData(indicator="CME_MRY0T4", countries=["BRA"],
                        dataflow="CME", quiet=True)
    for col in ("period", "value", "lower_bound", "upper_bound"):
        assert pd.api.types.is_float_dtype(df[col]), col
    assert df["country_notes"].dropna().map(type).eq(str).all()
    assert df["country_notes"].notna().sum() == 2
