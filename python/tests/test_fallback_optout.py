"""#91 — fallback_dataflows opt-out on unicefData().

Under burst load the package walks a 5-7 dataflow fallback chain even when the
caller passed an explicit ``dataflow=``, adding latency + log noise. The
``fallback_dataflows=False`` opt-out lets a caller who already knows the dataflow
try ONLY that one and stop, instead of walking the whole Tier-1/Tier-2 chain.

All tests use mocked HTTP (no network), modelled on test_first_class_dims.py.
When every dataflow 404s, ``unicefData()`` raises ``SDMXNotFoundError`` whose
``.tried_fallbacks`` lists the dataflows walked — that list is the signal we
assert on (the bug is about how many dataflows get tried, not the return value).
"""

import re

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.sdmx_client import SDMXNotFoundError

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")

# ED_CR_L1 is the issue's example: primary EDUCATION, then a long UIS walk.
INDICATOR = "ED_CR_L1"


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _reset():
    _umod._client = None
    _umod.MetadataSync = _FakeSync


def _all_404():
    # Every SDMX request 404s — simulates the indicator being absent from every
    # dataflow tried (the cascade trigger).
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)


def _dataflows_requested():
    """Distinct dataflow ids in the recorded data-request URLs.

    Data URLs look like .../data/UNICEF,<DATAFLOW>,1.0/... — pull <DATAFLOW>.
    """
    seen = []
    pat = re.compile(r"/data/UNICEF,([A-Z0-9_]+),")
    for call in responses.calls:
        m = pat.search(call.request.url)
        if m and m.group(1) not in seen:
            seen.append(m.group(1))
    return seen


@responses.activate
def test_explicit_dataflow_still_walks_by_default():
    """Current behavior (default fallback_dataflows=True): explicit dataflow=
    does NOT stop the walk — multiple dataflows get tried. This is #91."""
    _reset(); _all_404()
    with pytest.raises(SDMXNotFoundError) as exc:
        unicefData(indicator=INDICATOR, countries=["BEL"], year=2024, dataflow="EDUCATION")
    assert len(exc.value.tried_fallbacks) > 1, (
        f"expected a multi-dataflow walk by default, saw {exc.value.tried_fallbacks}"
    )
    assert len(_dataflows_requested()) > 1


@responses.activate
def test_fallback_optout_tries_only_the_explicit_dataflow():
    """fallback_dataflows=False: only the explicit dataflow is tried — no walk."""
    _reset(); _all_404()
    with pytest.raises(SDMXNotFoundError) as exc:
        unicefData(
            indicator=INDICATOR, countries=["BEL"], year=2024,
            dataflow="EDUCATION", fallback_dataflows=False,
        )
    assert exc.value.tried_fallbacks == ["EDUCATION"], (
        f"opt-out should try only EDUCATION, but walked: {exc.value.tried_fallbacks}"
    )
    assert _dataflows_requested() == ["EDUCATION"]


@responses.activate
def test_optout_default_is_true_backcompat():
    """Omitting the kwarg keeps today's behavior (walk enabled)."""
    _reset(); _all_404()
    with pytest.raises(SDMXNotFoundError) as exc:
        unicefData(indicator=INDICATOR, countries=["BEL"], year=2024, dataflow="EDUCATION")
    assert len(exc.value.tried_fallbacks) > 1


def test_schema_404_warning_dedupes(caplog):
    """#91 log-noise fix: a repeated 404 for the same dataflow warns once, then
    demotes repeats to debug (the cascade re-hits the same missing dataflows)."""
    import logging
    from unicefdata import schema_sync as _ss

    _ss.clear_404_cache()
    with caplog.at_level(logging.WARNING, logger="unicefdata.schema_sync"):
        _ss._warn_dataflow_404("UIS")
        _ss._warn_dataflow_404("UIS")  # repeat — should NOT warn again
    warnings = [r for r in caplog.records if r.levelno == logging.WARNING and "UIS" in r.message]
    assert len(warnings) == 1, f"expected one WARNING for UIS, got {len(warnings)}"
