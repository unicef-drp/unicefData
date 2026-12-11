"""
Schema sample values: Python and R apply the same rules (#302 part 2).

Both languages are checked against the same expected output,
tests/fixtures/api_responses/sample_data_parity.expected.yaml;
r/tests/testthat/test-sample-parity.R checks R against its copy.
"""

from pathlib import Path

import yaml

from unicefdata import schema_sync
from unicefdata.schema_sync import summarise_sample, summarise_sample_csv

REPO_ROOT = Path(__file__).resolve().parents[2]
SHARED = REPO_ROOT / "tests" / "fixtures" / "api_responses"
R_COPY = REPO_ROOT / "r" / "tests" / "fixtures" / "api_responses"
NAMES = ("sample_data_parity.csv", "sample_data_parity.expected.yaml")


def _load():
    text = (SHARED / NAMES[0]).read_text(encoding="utf-8")
    want = yaml.safe_load((SHARED / NAMES[1]).read_text(encoding="utf-8"))
    return text, want


def test_sample_summary_matches_expected():
    text, want = _load()
    cat = want["categorical_cols"]
    assert summarise_sample_csv(text, categorical_cols=cat) == want["full"]
    assert summarise_sample_csv(text, max_rows=3, categorical_cols=cat) == want["max_rows_3"]


def test_sample_block_matches_expected():
    """The `sample:` block says how the values were drawn (#305)."""
    text, want = _load()
    cat = want["categorical_cols"]
    assert summarise_sample(text, categorical_cols=cat)["sample"] == want["sample_full"]
    assert summarise_sample(text, max_rows=3, categorical_cols=cat)["sample"] == want["sample_max_rows_3"]
    got = summarise_sample(text, categorical_cols=cat, start_period="2020")
    assert got["sample"] == want["sample_start_period"]


def test_is_exhaustive_needs_a_complete_sample():
    """A sample cut by rows or by period lists no column as exhaustive (#305)."""
    text, want = _load()
    cat = want["categorical_cols"]
    full = summarise_sample_csv(text, categorical_cols=cat)
    assert full["INDICATOR"]["is_exhaustive"] is True
    for kwargs in ({"max_rows": 3}, {"start_period": "2020"}):
        got = summarise_sample_csv(text, categorical_cols=cat, **kwargs)
        flags = {c: v["is_exhaustive"] for c, v in got.items() if "is_exhaustive" in v}
        assert flags and not any(flags.values()), (kwargs, flags)
        # The values themselves do not change with the period flag
        if "start_period" in kwargs:
            assert {c: v.get("values") for c, v in got.items()} == \
                {c: v.get("values") for c, v in full.items()}


def test_exactly_max_rows_is_not_truncated():
    text = "INDICATOR\nA\nB\n\n"
    got = summarise_sample(text, max_rows=2)
    assert got["sample"]["truncated"] is False and got["sample"]["rows_read"] == 2
    assert got["columns"]["INDICATOR"]["is_exhaustive"] is True
    got = summarise_sample(text + "C\n", max_rows=2)
    assert got["sample"]["truncated"] is True
    assert got["columns"]["INDICATOR"]["values"] == ["A", "B"]
    assert got["columns"]["INDICATOR"]["is_exhaustive"] is False


def test_r_reads_the_same_fixture():
    """The R tests read r/tests/fixtures; it must be the same bytes."""
    for name in NAMES:
        assert (SHARED / name).read_bytes() == (R_COPY / name).read_bytes(), name


def test_coded_columns_stay_text():
    text = "OBS_CONF,SERIES_YEAR,IN_AGGREGATE\nF,20232024,TRUE\nF,2020,FALSE\n"
    got = summarise_sample_csv(text, categorical_cols=["OBS_CONF", "SERIES_YEAR"])
    assert got["OBS_CONF"]["values"] == ["F"]
    assert got["SERIES_YEAR"]["values"] == ["2020", "20232024"]
    assert got["IN_AGGREGATE"] == {
        "type": "categorical", "values": ["FALSE", "TRUE"],
        "total_count": 2, "is_exhaustive": True,
    }


class _FakeResponse:
    status_code = 200
    encoding = None

    def __init__(self, text):
        self.text = text

    def raise_for_status(self):
        pass


def test_sync_writes_the_sample_block(tmp_path, monkeypatch):
    """A synced schema says how its values were drawn, and the 2020 cut
    leaves no list marked exhaustive (#305). No network."""
    text = (SHARED / NAMES[0]).read_text(encoding="utf-8")
    urls = []
    monkeypatch.setattr(schema_sync, "get_dataflow_list", lambda: [
        {"id": "CME", "name": "Child mortality", "version": "1.0", "agency": "UNICEF"}])
    monkeypatch.setattr(schema_sync, "get_dataflow_schema", lambda df_id, version: {
        "dimensions": [{"id": "REF_AREA", "position": 1, "codelist": "CL_COUNTRY"},
                       {"id": "INDICATOR", "position": 2, "codelist": "CL_INDICATOR"},
                       {"id": "SEX", "position": 3, "codelist": "CL_SEX"}],
        "time_dimension": "TIME_PERIOD", "primary_measure": "OBS_VALUE",
        "attributes": [{"id": "OBS_CONF", "codelist": "CL_OBS_CONF"}]})
    monkeypatch.setattr(schema_sync.requests, "get",
                        lambda url, **kw: urls.append(url) or _FakeResponse(text))
    monkeypatch.setattr(schema_sync.time, "sleep", lambda s: None)

    schema_sync.sync_dataflow_schemas(output_dir=str(tmp_path), verbose=False)
    got = yaml.safe_load((tmp_path / "dataflows" / "CME.yaml").read_text(encoding="utf-8"))

    assert urls and urls[0].endswith("startPeriod=2020")
    assert got["sample"] == {"start_period": "2020", "max_rows": 10000,
                             "rows_read": 14, "truncated": False, "top_n": 10}
    dims = {d["id"]: d for d in got["dimensions"] + got["attributes"]}
    assert dims["INDICATOR"]["values"] == ["CME_MRM0", "CME_MRY0T4", "cme_lower"]
    assert [dims[c]["is_exhaustive"] for c in ("REF_AREA", "INDICATOR", "SEX", "OBS_CONF")] \
        == [False] * 4


def test_empty_response_summarises_to_nothing():
    assert summarise_sample_csv("") == {}
    assert summarise_sample("")["sample"] == {
        "max_rows": 10000, "rows_read": 0, "truncated": False, "top_n": 10}
