"""
raw=True refuses a list of years, circa, latest and mrv (#277, decision 5).

raw returns the rows as served. R applied these four after the selections,
while Python and Stata skipped them without a word, so one call returned
different rows by language. All three now refuse the combination before any
request (InvalidRequestError; R unicef_invalid_request; Stata r(198)). A
year or a range is a filter the API applies, and still works with raw.
Shared live cases C20-C24 of tests/fixtures/selection_cases.txt. Offline:
the HTTP layer is mocked, and the refusals must come before any request.
"""

import importlib
import warnings

import pytest
import responses

from unicefdata import unicefData
from unicefdata.sdmx_client import InvalidRequestError
from tests.test_selection_parity import _csv, _mock

_umod = importlib.import_module("unicefdata.unicefdata")


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


@pytest.fixture(autouse=True)
def _offline(monkeypatch):
    monkeypatch.setattr(_umod, "_client", None)
    monkeypatch.setattr(_umod, "MetadataSync", _FakeSync)


def _call(**kwargs):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return unicefData(indicator="CME_MRY0T4", countries=["BRA"],
                          dataflow="CME", raw=True, quiet=True, **kwargs)


@pytest.mark.parametrize("kwargs,named", [
    ({"year": [2015, 2020]}, "a list of years"),
    ({"year": "2015,2020"}, "a list of years"),
    ({"year": 2016, "circa": True}, "circa"),
    ({"latest": True}, "latest"),
    ({"mrv": 2}, "mrv"),
])
@responses.activate
def test_raw_refuses_before_any_request(kwargs, named):
    with pytest.raises(InvalidRequestError, match=named):
        _call(**kwargs)
    # Refused before the request: nothing was sent.
    assert len(responses.calls) == 0


@responses.activate
def test_raw_names_every_refused_option():
    with pytest.raises(InvalidRequestError) as exc:
        _call(year="2015,2020", latest=True, mrv=3)
    msg = str(exc.value)
    for named in ("a list of years", "latest", "mrv"):
        assert named in msg


@pytest.mark.parametrize("year", [2020, "2015:2020", (2015, 2020), [2020], "2020,2020"])
@responses.activate
def test_raw_keeps_a_year_or_a_range(year):
    _mock(_csv())
    df = _call(year=year)
    assert len(df) == 18
    assert "REF_AREA" in df.columns


@pytest.mark.parametrize("kwargs", [
    {"year": [2015, 2020]}, {"year": 2016, "circa": True}, {"latest": True}, {"mrv": 2},
])
@responses.activate
def test_without_raw_the_options_still_work(kwargs):
    _mock(_csv())
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME",
                   quiet=True, **kwargs)
