"""#D9 (issue #100) — SDMXNotFoundError structured attributes.

.code / .dataflow / .tried_fallbacks / .last_url let callers branch without
substring-sniffing the message. The message stays positional, so existing
"not found in any dataflow" / "Tried dataflows" assertions keep passing.
"""

import re

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.sdmx_client import SDMXError, SDMXNotFoundError

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _reset():
    _umod._client = None
    _umod.MetadataSync = _FakeSync


def test_default_construction_is_backward_compatible():
    err = SDMXNotFoundError("boom")
    assert str(err) == "boom"
    assert err.args[0] == "boom"
    assert err.code is None
    assert err.dataflow is None
    assert err.tried_fallbacks == []
    assert err.last_url is None
    assert isinstance(err, SDMXError)  # base preserved


def test_structured_fields_set_via_kwargs():
    err = SDMXNotFoundError(
        "m", code="X", dataflow="CME",
        tried_fallbacks=["CME", "GLOBAL_DATAFLOW"], last_url="http://x",
    )
    assert err.code == "X"
    assert err.dataflow == "CME"
    assert err.tried_fallbacks == ["CME", "GLOBAL_DATAFLOW"]
    assert err.last_url == "http://x"


def test_tried_fallbacks_defensively_copied():
    src = ["A", "B"]
    err = SDMXNotFoundError("m", tried_fallbacks=src)
    src.append("C")
    assert err.tried_fallbacks == ["A", "B"]  # not aliased to the caller's list


@responses.activate
def test_cascade_raise_populates_structured_fields():
    _reset()
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)
    with pytest.raises(SDMXNotFoundError) as exc:
        unicefData(indicator="TOTALLY_FAKE_XYZ", countries=["BRA"])
    err = exc.value
    # Message back-compat (test_404_fallback.py relies on these substrings)
    assert "not found in any dataflow" in str(err)
    assert "Tried dataflows" in str(err)
    # Structured fields populated at the cascade-exhaustion raise site
    assert err.code == "TOTALLY_FAKE_XYZ"
    assert err.tried_fallbacks  # non-empty list of attempted dataflows
    assert err.last_url and err.last_url.startswith("https://sdmx.data.unicef.org")
    # .dataflow reflects the dataflow actually tried first (Copilot #105) —
    # the head of the cascade, not a (here absent) requested arg.
    assert err.dataflow == err.tried_fallbacks[0]
