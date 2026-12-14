"""Header contract of stata/src/py/build_dataflow_metadata.py.

The partial-fetch guard (.github/scripts/partial_fetch_guard.sh) accepts a
failed dataflow query only when the SAME run recorded a clean HTTP 404 for it.
These tests pin the header lines that carry that evidence, and the abort rule
that used to let a run of registered shells hide every dataflow after them.
No network: fetch_url_with_retry is replaced by a URL-keyed fake.
"""
import importlib.util
import socket
import urllib.error
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
GENERATOR = REPO_ROOT / "stata" / "src" / "py" / "build_dataflow_metadata.py"

STR_NS = "http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure"
COM_NS = "http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common"
SERIES_XML = b'<DataSet><Series INDICATOR="A" REF_AREA="X"/><Series INDICATOR="B" REF_AREA="Y"/></DataSet>'


def _load_generator():
    spec = importlib.util.spec_from_file_location("build_dataflow_metadata", GENERATOR)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _dataflow_list_xml(flows):
    items = "".join(
        f'<str:Dataflow id="{df_id}" version="1.0" agencyID="UNICEF">'
        f'<com:Name xml:lang="en">{name}</com:Name></str:Dataflow>'
        for df_id, name in flows
    )
    return f'<root xmlns:str="{STR_NS}" xmlns:com="{COM_NS}">{items}</root>'.encode()


def _fake_fetch(flows, behaviour):
    """behaviour: dataflow id -> 'data' | 'timeout' | an HTTP status int."""
    def fetch(url, timeout=60, max_retries=3, verbose=False):
        if "/dataflow/" in url:
            return _dataflow_list_xml(flows)
        df_id = url.split("/data/UNICEF,")[1].split(",")[0]
        what = behaviour[df_id]
        if what == "data":
            return SERIES_XML
        if what == "timeout":
            raise socket.timeout("timed out")
        raise urllib.error.HTTPError(url, what, "Not Found" if what == 404 else "Server Error", {}, None)
    return fetch


def _header(outdir):
    text = (Path(outdir) / "_unicefdata_dataflow_metadata.yaml").read_text(encoding="utf-8")
    head = text.split("\ndataflows:\n", 1)[0]
    return {line.strip().split(":", 1)[0]: line.split(":", 1)[1].strip()
            for line in head.splitlines() if line.startswith("  ") and ":" in line}


@pytest.fixture
def gen(monkeypatch):
    mod = _load_generator()
    monkeypatch.setattr(mod.time, "sleep", lambda *_: None)
    return mod


def test_header_records_nodata_and_draft_subsets(gen, monkeypatch, tmp_path):
    flows = [("CME", "Child mortality"), ("HAZARD_EXPOSURE", "[DRAFT] Hazard exposure"),
             ("PT_CONFLICT", "Children Exposed to Conflict"), ("ZZ_TIMEOUT", "Never answers")]
    monkeypatch.setattr(gen, "fetch_url_with_retry", _fake_fetch(flows, {
        "CME": "data", "HAZARD_EXPOSURE": 404, "PT_CONFLICT": 404, "ZZ_TIMEOUT": "timeout"}))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    h = _header(tmp_path)
    assert h["total_dataflows"] == "4"
    assert h["successful_queries"] == "1"
    assert h["failed_dataflows"] == "[HAZARD_EXPOSURE, PT_CONFLICT, ZZ_TIMEOUT]"
    assert h["nodata_dataflows"] == "[HAZARD_EXPOSURE, PT_CONFLICT]"
    assert h["draft_dataflows"] == "[HAZARD_EXPOSURE]"


def test_six_consecutive_404s_do_not_abort(gen, monkeypatch, tmp_path):
    shells = [(f"SHELL_{i}", f"[DRAFT] Shell {i}") for i in range(6)]
    flows = shells + [("CME", "Child mortality")]
    behaviour = {df_id: 404 for df_id, _ in shells}
    behaviour["CME"] = "data"
    monkeypatch.setattr(gen, "fetch_url_with_retry", _fake_fetch(flows, behaviour))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    h = _header(tmp_path)
    assert h["successful_queries"] == "1"
    failed = h["failed_dataflows"].strip("[]").split(", ")
    assert len(failed) == 6
    assert 1 + len(failed) == int(h["total_dataflows"])  # books balance: nothing skipped


def test_five_consecutive_timeouts_abort_and_books_do_not_balance(gen, monkeypatch, tmp_path, capsys):
    dead = [(f"DEAD_{i}", f"Dead {i}") for i in range(5)]
    flows = [("CME", "Child mortality")] + dead + [("WT", "Water")]
    behaviour = {df_id: "timeout" for df_id, _ in dead}
    behaviour.update({"CME": "data", "WT": "data"})
    monkeypatch.setattr(gen, "fetch_url_with_retry", _fake_fetch(flows, behaviour))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    h = _header(tmp_path)
    assert h["total_dataflows"] == "7"
    assert h["successful_queries"] == "1"
    assert h["failed_dataflows"].count("DEAD_") == 5
    assert h["nodata_dataflows"] == "[]"
    assert "1 dataflows not queried" in capsys.readouterr().err
    # 1 + 5 != 7: exactly the imbalance the guard's truncation assertion blocks on.


def test_six_consecutive_429s_do_not_abort(gen, monkeypatch, tmp_path):
    # #199: on main (4 Dec) a run of 429s counted toward the abort and the
    # rest of the dataflows were never queried. Rate-limited dataflows are
    # failures the guard sees, not an outage that stops the loop.
    limited = [(f"LIMITED_{i}", f"Limited {i}") for i in range(6)]
    flows = limited + [("CME", "Child mortality")]
    behaviour = {df_id: 429 for df_id, _ in limited}
    behaviour["CME"] = "data"
    monkeypatch.setattr(gen, "fetch_url_with_retry", _fake_fetch(flows, behaviour))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    h = _header(tmp_path)
    assert h["successful_queries"] == "1"
    assert h["failed_dataflows"].count("LIMITED_") == 6
    assert h["nodata_dataflows"] == "[]"  # a 429 is not evidence of "nothing published"
    assert h["total_dataflows"] == "7"


class _Response:
    def __init__(self, body):
        self.body = body

    def read(self):
        return self.body

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


def _urlopen(answers, calls):
    """answers: a list, one per call: bytes, or (status, headers dict)."""
    def urlopen(req, timeout=60):
        calls.append(req.full_url)
        what = answers[len(calls) - 1]
        if isinstance(what, bytes):
            return _Response(what)
        status, headers = what
        raise urllib.error.HTTPError(req.full_url, status, "Too Many Requests", headers, None)
    return urlopen


@pytest.fixture
def waits(gen, monkeypatch):
    log = []
    monkeypatch.setattr(gen.time, "sleep", log.append)
    return log


def test_429_is_retried_with_retry_after(gen, monkeypatch, waits):
    calls = []
    monkeypatch.setattr(gen.urllib.request, "urlopen",
                        _urlopen([(429, {"Retry-After": "7"}), b"ok"], calls))
    assert gen.fetch_url_with_retry("https://example.invalid/x") == b"ok"
    assert len(calls) == 2
    assert waits == [7.0]


@pytest.mark.parametrize("header, expected", [
    ({}, [2.0, 4.0]),                                            # no Retry-After: backoff
    ({"Retry-After": "Wed, 21 Oct 2026 07:28:00 GMT"}, [2.0, 4.0]),  # an HTTP date: backoff
    ({"Retry-After": "3600"}, [60.0, 60.0]),                     # capped
    ({"Retry-After": "-5"}, [0.0, 0.0]),
    ({"Retry-After": "nan"}, [2.0, 4.0]),
])
def test_429_wait(gen, monkeypatch, waits, header, expected):
    calls = []
    monkeypatch.setattr(gen.urllib.request, "urlopen",
                        _urlopen([(429, header), (429, header), b"ok"], calls))
    assert gen.fetch_url_with_retry("https://example.invalid/x") == b"ok"
    assert waits == expected


def test_429_on_every_attempt_is_raised(gen, monkeypatch, waits):
    calls = []
    monkeypatch.setattr(gen.urllib.request, "urlopen", _urlopen([(429, {})] * 3, calls))
    with pytest.raises(urllib.error.HTTPError) as e:
        gen.fetch_url_with_retry("https://example.invalid/x")
    assert e.value.code == 429
    assert len(calls) == gen.MAX_RETRIES
    assert len(waits) == gen.MAX_RETRIES - 1  # no wait after the last attempt


@pytest.mark.parametrize("status", [404, 500, 503])
def test_other_http_errors_are_not_retried(gen, monkeypatch, waits, status):
    calls = []
    monkeypatch.setattr(gen.urllib.request, "urlopen", _urlopen([(status, {})] * 3, calls))
    with pytest.raises(urllib.error.HTTPError):
        gen.fetch_url_with_retry("https://example.invalid/x")
    assert len(calls) == 1
    assert waits == []


def test_429_wait_stops_at_the_run_budget(gen, monkeypatch, waits):
    # A wait that would take the run past MAX_RATE_LIMIT_WAIT is not slept:
    # the 429 is raised at once, and the run is told its budget is spent.
    monkeypatch.setattr(gen, "_rate_limit_waited", gen.MAX_RATE_LIMIT_WAIT - 10)
    monkeypatch.setattr(gen, "_rate_limit_spent", False)
    calls = []
    monkeypatch.setattr(gen.urllib.request, "urlopen",
                        _urlopen([(429, {"Retry-After": "30"})] * 3, calls))
    with pytest.raises(urllib.error.HTTPError):
        gen.fetch_url_with_retry("https://example.invalid/x")
    assert len(calls) == 1
    assert waits == []
    assert gen._rate_limit_spent is True


def test_a_spent_429_budget_ends_the_run_with_its_list(gen, monkeypatch, tmp_path, capsys, waits):
    # The workflow step's 15 minutes cover three runs: a server that keeps
    # refusing must end the run with the YAML and its failed dataflows,
    # not have the step killed (#377 review).
    flows = [(f"LIMITED_{i}", f"Limited {i}") for i in range(30)] + [("CME", "Child mortality")]
    monkeypatch.setattr(gen, "fetch_dataflow_list",
                        lambda agency="UNICEF", verbose=False:
                        [{"id": i, "version": "1.0", "name": n} for i, n in flows])

    def dims(df_id, df_version, agency="UNICEF", verbose=False):
        try:
            gen.fetch_url_with_retry("https://example.invalid/" + df_id)
        except urllib.error.HTTPError as e:
            return None, e.code
        return {"INDICATOR": ["X"]}, 200
    monkeypatch.setattr(gen, "fetch_dataflow_dimensions", dims)
    monkeypatch.setattr(gen.urllib.request, "urlopen",
                        lambda req, timeout=60: (_ for _ in ()).throw(
                            urllib.error.HTTPError(req.full_url, 429, "Too Many Requests",
                                                   {"Retry-After": "60"}, None)))
    gen.build_consolidated_metadata(str(tmp_path), verbose=False)
    assert sum(w for w in waits if w >= 1) <= gen.MAX_RATE_LIMIT_WAIT
    assert "still rate-limited" in capsys.readouterr().err
    h = _header(tmp_path)
    assert h["total_dataflows"] == "31"
    assert "LIMITED_0" in h["failed_dataflows"]
    assert h["successful_queries"] == "0"


# --- #492: the listed version has no data, the default version does ---------
#
# On 2026-12-14 the API listed UNICEF_REGIONS_CLASSIFICATION only at version
# 2.0, whose data query answered 404, while version 1.0 (the one the packages
# request) still returned 518 series. The weekly refresh recorded it as a
# failure and the guard blocked the sync.

def _versioned_list_xml(flows):
    items = "".join(
        f'<str:Dataflow id="{df_id}" version="{version}" agencyID="UNICEF">'
        f'<com:Name xml:lang="en">{name}</com:Name></str:Dataflow>'
        for df_id, version, name in flows
    )
    return f'<root xmlns:str="{STR_NS}" xmlns:com="{COM_NS}">{items}</root>'.encode()


def _versioned_fetch(flows, behaviour, calls, definitions=None):
    """behaviour: (dataflow id, version) -> 'data' | 'timeout' | an HTTP status.
    definitions: (dataflow id, version) -> the name its definition carries, or
    'timeout'. calls collects (id, version) for every data query and
    ('definition', id, version) for every one-dataflow definition query."""
    def fetch(url, timeout=60, max_retries=3, verbose=False):
        if "/dataflow/" in url:
            tail = url.split("/dataflow/UNICEF")[1].split("?")[0]
            if not tail:  # the dataflow list
                return _versioned_list_xml(flows)
            _, df_id, version = tail.split("/")
            calls.append(("definition", df_id, version))
            name = (definitions or {})[(df_id, version)]
            if name == "timeout":
                raise socket.timeout("timed out")
            return _versioned_list_xml([(df_id, version, name)])
        df_id, version = url.split("/data/UNICEF,")[1].split("/")[0].split(",")
        calls.append((df_id, version))
        what = behaviour[(df_id, version)]
        if what == "data":
            return SERIES_XML
        if what == "timeout":
            raise socket.timeout("timed out")
        raise urllib.error.HTTPError(url, what, "Not Found" if what == 404 else "Server Error", {}, None)
    return fetch


def _body(outdir):
    import yaml
    text = (Path(outdir) / "_unicefdata_dataflow_metadata.yaml").read_text(encoding="utf-8")
    return yaml.safe_load(text)["dataflows"]


def test_listed_version_404_reads_the_default_version(gen, monkeypatch, tmp_path):
    # The list names the listed version; the block must carry the name of the
    # version whose data it describes (14 Dec: 2.0 is "... 2027").
    flows = [("CME", "1.0", "Child mortality"),
             ("UNICEF_REGIONS_CLASSIFICATION", "2.0", "UNICEF Regions classification 2027")]
    calls = []
    monkeypatch.setattr(gen, "fetch_url_with_retry", _versioned_fetch(flows, {
        ("CME", "1.0"): "data",
        ("UNICEF_REGIONS_CLASSIFICATION", "2.0"): 404,
        ("UNICEF_REGIONS_CLASSIFICATION", "1.0"): "data"}, calls, {
        ("UNICEF_REGIONS_CLASSIFICATION", "1.0"): "UNICEF Regions classification"}))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    assert calls == [("CME", "1.0"), ("UNICEF_REGIONS_CLASSIFICATION", "2.0"),
                     ("UNICEF_REGIONS_CLASSIFICATION", "1.0"),
                     ("definition", "UNICEF_REGIONS_CLASSIFICATION", "1.0")]
    h = _header(tmp_path)
    assert h["successful_queries"] == "2"
    assert h["failed_dataflows"] == "[]"
    assert h["nodata_dataflows"] == "[]"
    assert h["version_fallback_dataflows"] == "[UNICEF_REGIONS_CLASSIFICATION]"
    body = _body(tmp_path)
    regions = body["UNICEF_REGIONS_CLASSIFICATION"]
    assert regions["version"] == "1.0"          # the version whose data was read
    assert regions["name"] == "UNICEF Regions classification"  # and that version's name
    assert body["CME"]["name"] == "Child mortality"
    assert regions["listed_version"] == "2.0"   # the note: the list's version had no data
    assert regions["dimensions"]["INDICATOR"]["values"] == ["A", "B"]
    assert "listed_version" not in body["CME"]


@pytest.mark.parametrize("fallback", [404, 500, "timeout"])
def test_fallback_without_data_keeps_the_listed_404(gen, monkeypatch, tmp_path, fallback):
    # The default version did not return data either: the listed version's
    # clean 404 stands, so the guard still sees the same-run evidence and
    # still blocks an undeclared dataflow.
    flows = [("CME", "1.0", "Child mortality"), ("NEWFLOW", "2.0", "New flow")]
    calls = []
    monkeypatch.setattr(gen, "fetch_url_with_retry", _versioned_fetch(flows, {
        ("CME", "1.0"): "data", ("NEWFLOW", "2.0"): 404, ("NEWFLOW", "1.0"): fallback}, calls))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    assert ("NEWFLOW", "1.0") in calls
    h = _header(tmp_path)
    assert h["successful_queries"] == "1"
    assert h["failed_dataflows"] == "[NEWFLOW]"
    assert h["nodata_dataflows"] == "[NEWFLOW]"
    assert h["version_fallback_dataflows"] == "[]"
    assert "NEWFLOW" not in _body(tmp_path)


@pytest.mark.parametrize("listed, status, n_queries, nodata", [
    ("1.0", 404, 1, "[FLOW]"),   # the listed version IS the default: nothing to fall back to
    ("2.0", 500, 1, "[]"),       # not a clean 404: an outage, not a missing version
    ("2.0", "timeout", 1, "[]"),
])
def test_no_fallback_unless_a_non_default_version_answers_404(
        gen, monkeypatch, tmp_path, listed, status, n_queries, nodata):
    flows = [("FLOW", listed, "Flow"), ("CME", "1.0", "Child mortality")]
    calls = []
    behaviour = {("FLOW", listed): status, ("CME", "1.0"): "data"}
    monkeypatch.setattr(gen, "fetch_url_with_retry", _versioned_fetch(flows, behaviour, calls))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    assert [c for c in calls if c[0] == "FLOW"] == [("FLOW", listed)] * n_queries
    h = _header(tmp_path)
    assert h["failed_dataflows"] == "[FLOW]"
    assert h["nodata_dataflows"] == nodata
    assert h["version_fallback_dataflows"] == "[]"


def test_a_listed_non_default_version_with_data_is_kept(gen, monkeypatch, tmp_path):
    # SDG_PROG_ASSESSMENT is listed at 1.1 and answers there: no fallback query,
    # and the recorded version is the listed one.
    flows = [("SDG_PROG_ASSESSMENT", "1.1", "SDG progress assessment")]
    calls = []
    monkeypatch.setattr(gen, "fetch_url_with_retry", _versioned_fetch(flows, {
        ("SDG_PROG_ASSESSMENT", "1.1"): "data"}, calls))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    assert calls == [("SDG_PROG_ASSESSMENT", "1.1")]
    flow = _body(tmp_path)["SDG_PROG_ASSESSMENT"]
    assert flow["version"] == "1.1"
    assert "listed_version" not in flow
    assert _header(tmp_path)["version_fallback_dataflows"] == "[]"


def test_fallback_keeps_the_listed_name_when_the_default_name_cannot_be_read(
        gen, monkeypatch, tmp_path, capsys):
    # The data was read, so the dataflow is a success either way; only its
    # name is uncertain, and the run says so.
    flows = [("REGIONS", "2.0", "Regions 2027")]
    calls = []
    monkeypatch.setattr(gen, "fetch_url_with_retry", _versioned_fetch(flows, {
        ("REGIONS", "2.0"): 404, ("REGIONS", "1.0"): "data"}, calls, {
        ("REGIONS", "1.0"): "timeout"}))
    assert gen.build_consolidated_metadata(str(tmp_path), verbose=False) is True
    assert calls[-1] == ("definition", "REGIONS", "1.0")
    flow = _body(tmp_path)["REGIONS"]
    assert flow["version"] == "1.0"
    assert flow["name"] == "Regions 2027"
    assert "keeping the name of version 2.0: Regions 2027" in capsys.readouterr().err
    assert _header(tmp_path)["version_fallback_dataflows"] == "[REGIONS]"


def test_fetch_dataflow_name_picks_the_requested_version(gen, monkeypatch):
    calls = []
    flows = []
    monkeypatch.setattr(gen, "fetch_url_with_retry", _versioned_fetch(flows, {}, calls, {
        ("X", "1.0"): "X one"}))
    assert gen.fetch_dataflow_name("X", "1.0") == "X one"
    assert calls == [("definition", "X", "1.0")]
    # an answer that holds another version is not this version's name
    monkeypatch.setattr(gen, "fetch_url_with_retry",
                        lambda url, **kw: _versioned_list_xml([("X", "2.0", "X two")]))
    assert gen.fetch_dataflow_name("X", "1.0") is None
