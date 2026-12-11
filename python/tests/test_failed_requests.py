"""A failed request is an error, not an empty frame (#207); and
describe_indicator() prints the record (#210). Offline (mocked HTTP).

R raises an error (httr's http_<code>) and Stata ends with the failure's
return code (QA ERR-09); Python returned an empty frame with no status,
which a caller could not tell from a valid empty result.
"""

import importlib
import re

import pytest
import requests
import responses

from unicefdata import describe_indicator, unicefData

# The modules, not the functions the package exports under the same names.
_client_mod = importlib.import_module("unicefdata.sdmx_client")
_umod = importlib.import_module("unicefdata.unicefdata")
from unicefdata.sdmx_client import SDMXServerError, SDMXUnavailableError

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


@pytest.fixture(autouse=True)
def _offline(monkeypatch):
    monkeypatch.setattr(_umod, "_client", None)
    monkeypatch.setattr(_umod, "MetadataSync", _FakeSync)
    # The retries back off with time.sleep(2 ** attempt): not here.
    monkeypatch.setattr(_client_mod.time, "sleep", lambda s: None)


def _call():
    return unicefData(indicator="CME_MRY0T4", countries=["BGD"], year=2018,
                      dataflow="CME", quiet=True)


@responses.activate
@pytest.mark.parametrize("status", [429, 500, 502])
def test_a_refused_request_raises(status):
    responses.add(responses.GET, SDMX_ANY, body="Too Many Requests", status=status)
    with pytest.raises(SDMXServerError, match=f"HTTP {status}"):
        _call()


@responses.activate
def test_unavailable_raises_its_own_class():
    responses.add(responses.GET, SDMX_ANY, body="Service Unavailable", status=503)
    with pytest.raises(SDMXUnavailableError, match="HTTP 503"):
        _call()


@responses.activate
def test_no_connection_raises():
    responses.add(responses.GET, SDMX_ANY,
                  body=requests.exceptions.ConnectionError("refused"))
    with pytest.raises(SDMXServerError, match="no connection"):
        _call()


@responses.activate
def test_a_404_is_still_not_found():
    # Unchanged: an indicator no dataflow serves is SDMXNotFoundError.
    from unicefdata.sdmx_client import SDMXNotFoundError
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)
    with pytest.raises(SDMXNotFoundError):
        _call()


def test_describe_indicator_prints_the_record(capsys):
    rec = describe_indicator("CME_MRY0T4")
    out = capsys.readouterr().out
    assert "CME_MRY0T4" in out
    assert "Definition:" in out and rec["definition"][:40] in out
    assert isinstance(rec, dict) and rec["code"] == "CME_MRY0T4"


def test_describe_indicator_verbose_false_is_silent(capsys):
    rec = describe_indicator("CME_MRY0T4", verbose=False)
    assert capsys.readouterr().out == ""
    assert rec["code"] == "CME_MRY0T4"


def test_describe_indicator_unknown_code_prints_the_message(capsys):
    rec = describe_indicator("NO_SUCH_CODE_XYZ")
    out = capsys.readouterr().out
    assert rec.get("message") and rec["message"] in out
