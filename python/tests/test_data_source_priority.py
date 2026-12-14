"""data_source_priority is returned when the dataflow serves it (#480).

DATA_SOURCE_PRIORITY is an attribute of MNCH, NUTRITION and CAUSE_OF_DEATH.
In NUTRITION a 0 marks a second survey in the same calendar year that the
custodian does not prefer; each such year has exactly one 1. It was dropped
from the default output, so the choice could not be made after the
download. Now it comes right after data_source, as text, in all three
languages (R test-data-source-priority.R, Stata QA DET-48); a dataflow that
does not serve it gets no such column. Offline.
"""
import warnings
from unittest.mock import MagicMock

import requests

from unicefdata import unicefData

NUT = (
    "REF_AREA,INDICATOR,SEX,AGE,WEALTH_QUINTILE,RESIDENCE,MATERNAL_EDU_LVL,HEAD_OF_HOUSE,"
    "TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE,DATA_SOURCE_PRIORITY,OBS_STATUS\n"
    "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2018-02,69.6,PCNT,Pakistan DHS 2017-18,1,A\n"
    "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2018-09,68.4,PCNT,Pakistan NNS 2018,0,A\n"
    "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2013-01,70.1,PCNT,Pakistan DHS 2012-13,1,A\n"
)
CME = (
    "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE\n"
    "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B,UN IGME 2024\n"
)


def _get(monkeypatch, csv, indicator, country):
    def get(self, url, *a, **k):
        resp = MagicMock()
        resp.status_code = 200
        resp.text = csv
        resp.content = csv.encode()
        resp.raise_for_status = MagicMock()
        return resp

    monkeypatch.setattr(requests.Session, "get", get)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return unicefData(indicator, countries=[country])


def test_returned_after_data_source(monkeypatch):
    df = _get(monkeypatch, NUT, "NT_BF_CBF_12_15", "PAK")
    cols = list(df.columns)
    assert cols[cols.index("data_source") + 1] == "data_source_priority"
    got = sorted(zip(df["period"].round(3), df["data_source_priority"]))
    assert got == [(2013.083, "1"), (2018.167, "1"), (2018.75, "0")]


def test_absent_when_the_dataflow_does_not_serve_it(monkeypatch):
    df = _get(monkeypatch, CME, "CME_MRY0T4", "BGD")
    assert "data_source" in df.columns
    assert "data_source_priority" not in df.columns
