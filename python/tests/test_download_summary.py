"""The summary printed after a download - the same as Stata's and R's.

A header (indicator, dataflow, name, description, observations, where to find
the full metadata), then the indicator's RDM reference metadata and the links
to the full record. nometadata=True prints a brief header and no RDM block;
rdm_metadata=False drops the RDM block only; fullmetadata=True prints every
paragraph. R: test-download-summary.R; Stata: QA DL-18.
"""
import re

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.unicefdata import _download_summary_lines

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")
CME = re.compile(r"https://sdmx\.data\.unicef\.org/ws/public/sdmxapi/rest/data/UNICEF,CME,.*")

CSV = (
    "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n"
    "CME,BGD,CME_MRY0T4,_T,2020,30,D_PER_1000\n"
    "CME,BGD,CME_MRY0T4,_T,2021,29,D_PER_1000\n"
)


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _get(capsys, **kw):
    _umod._client = None
    _umod.MetadataSync = _FakeSync
    responses.add(responses.GET, CME, body=CSV, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)
    capsys.readouterr()
    unicefData(indicator="CME_MRY0T4", countries=["BGD"], dataflow="CME", **kw)
    return capsys.readouterr().out


@responses.activate
def test_default_prints_the_header_and_the_rdm_block(capsys):
    out = _get(capsys)
    assert " Indicator: CME_MRY0T4  |  Dataflow: CME" in out
    assert " Name:         Under-five mortality rate" in out
    assert " Observations: 2" in out
    assert ' Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes' in out
    assert "  RDM Reference Metadata: CME_MRY0T4" in out
    assert "    SDG:       yes  (target 3.2.1)" in out
    assert "    Why it matters" in out
    assert re.search(r"    Computation method \(paragraph 1 of \d+ - fullmetadata=True for all\)", out)
    assert '    Tip: describe_indicator("CME_MRY0T4") for the full RDM record' in out
    assert "    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4" in out


@responses.activate
def test_nometadata_prints_a_brief_header_only(capsys):
    out = _get(capsys, nometadata=True)
    assert "Indicator: CME_MRY0T4 (Dataflow: CME)" in out
    assert "Observations: 2" in out
    assert '  Use info("CME_MRY0T4") for detailed metadata' in out
    assert "RDM Reference Metadata" not in out and "Name:" not in out


@responses.activate
def test_rdm_metadata_false_keeps_the_header_drops_the_block(capsys):
    out = _get(capsys, rdm_metadata=False)
    assert " Name:         Under-five mortality rate" in out
    assert "RDM Reference Metadata" not in out


def test_fullmetadata_prints_every_paragraph():
    import pandas as pd
    frame = pd.DataFrame({"indicator": ["CME_MRY0T4"], "value": [1.0]})
    short = _download_summary_lines(frame, ["CME_MRY0T4"], ["CME"])
    full = _download_summary_lines(frame, ["CME_MRY0T4"], ["CME"], fullmetadata=True)
    assert any("paragraph 1 of" in line for line in short)
    assert not any("paragraph 1 of" in line for line in full)
    assert len(full) > len(short)


def test_lines_stay_within_78_characters():
    import pandas as pd
    frame = pd.DataFrame({"indicator": ["CME_MRY0T4"], "value": [1.0]})
    lines = _download_summary_lines(frame, ["CME_MRY0T4"], ["CME"], fullmetadata=True)
    # The tip line names a function and is not wrapped, as in Stata.
    assert all(len(line) <= 78 for line in lines if not line.startswith(" Tip:"))


def test_indicator_without_rdm_record_gets_the_header_only():
    import pandas as pd
    frame = pd.DataFrame({"indicator": ["NOT_A_CODE"], "value": [1.0]})
    lines = _download_summary_lines(frame, ["NOT_A_CODE"], ["CME"])
    assert " Indicator: NOT_A_CODE  |  Dataflow: CME" in lines
    assert not any("RDM Reference Metadata" in line for line in lines)
