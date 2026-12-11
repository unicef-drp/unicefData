"""Offline tests of scripts/conformance.py (plan step A2): the comparison rule,
to_long on the L1 fixtures, the relation keys, the plan (runner cache and each
language's spelling), and the expect checks on fixed results. No network."""
from __future__ import annotations

import csv
import importlib.util
import io
import json
import sys
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "scripts" / "conformance.py"


@pytest.fixture(scope="module")
def cf():
    spec = importlib.util.spec_from_file_location("unicefdata_conformance", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["unicefdata_conformance"] = mod
    spec.loader.exec_module(mod)
    return mod


@pytest.fixture(scope="module")
def spec_doc(cf):
    return cf.load_spec()


def table(cf, text: str):
    rows = list(csv.reader(io.StringIO(text)))
    return cf.Table(rows[0], rows[1:])


# --------------------------------------------------------------------------
# conformance.comparison
def test_close_tolerance_and_missing(cf):
    assert cf.close("1.0", "1", 1e-9)
    assert cf.close("100", "100.00000001", 1e-9)          # 1e-10 relative
    assert not cf.close("100", "100.001", 1e-9)
    assert cf.close("", "", 1e-9)                          # missing equals missing
    assert not cf.close("", "0", 1e-9)                     # and nothing else
    assert not cf.close("F", "f", 1e-9)                    # codes are identical or not


def test_compare_rows_ignores_order_and_counts_rows(cf):
    a = table(cf, "iso3,period,value\nBGD,2020,1.5\nBGD,2021,2\n")
    b = table(cf, "iso3,period,value\nBGD,2021,2.0000000000001\nBGD,2020,1.5\n")
    assert cf.compare_rows(a, b, ["iso3", "period", "value"], 1e-9) == []
    c = table(cf, "iso3,period,value\nBGD,2020,1.5\n")
    assert cf.compare_rows(a, c, ["iso3", "period", "value"], 1e-9) == ["2 rows vs 1"]
    d = table(cf, "iso3,period,value\nBGD,2020,1.6\nBGD,2021,2\n")
    assert "value" in cf.compare_rows(a, d, ["iso3", "period", "value"], 1e-9)[0]


# --------------------------------------------------------------------------
# to_long on the L1 fixtures: every expected wide table turns back into the long input
def _fixture_cases(spec_doc):
    man = spec_doc["conformance"]["offline_fixtures"]["wide"]
    return [(man, o) for o in man["outputs"]]


@pytest.mark.parametrize("which", range(5))
def test_to_long_on_l1_fixtures(cf, spec_doc, which):
    man, o = _fixture_cases(spec_doc)[which]
    folder = REPO_ROOT / man["dir"]
    long_t = cf.Table.read(folder / man["input"])
    wide_t = cf.Table.read(folder / o["file"])
    inds = o.get("indicators") or sorted(set(long_t.column("indicator")))
    keep = [i for i, row in enumerate(long_t.rows) if row[long_t.index("indicator")] in inds]
    long_sub = cf.Table(long_t.columns, [long_t.rows[i] for i in keep])
    long_obs = cf.to_long(long_sub, {"indicator": inds})
    args = {"indicator": inds, "format": o["format"]}
    if o.get("pivot"):
        args["pivot"] = o["pivot"]
    codes = {p: sorted({v for v in long_sub.column(p) if v}) for p in o.get("pivot") or []}
    wide_obs = cf.to_long(wide_t, args, codes)
    assert cf.compare_obs(wide_obs, long_obs, "same", 1e-9) == []


def test_to_long_wide_dimensions_needs_value_columns(cf):
    t = table(cf, "iso3,period,indicator,CME_MRY0T4_F\nBGD,2020,CME_MRY0T4,30\n")
    with pytest.raises(cf.RunnerError, match="value_"):
        cf.to_long(t, {"indicator": "CME_MRY0T4", "format": "wide_dimensions", "pivot": "sex"})


def test_to_long_strips_year_prefixes(cf):
    for name in ("2020", "y2020", "yr2020"):
        t = table(cf, f"iso3,country,geo_type,{name}\nBGD,Bangladesh,0,31.5\n")
        obs = cf.to_long(t, {"indicator": "CME_MRY0T4", "format": "wide"})
        assert obs == [{"iso3": "BGD", "country": "Bangladesh", "geo_type": "0",
                        "indicator": "CME_MRY0T4", "period": "2020", "value": "31.5"}]


# --------------------------------------------------------------------------
# relation keys: one pair that holds and one that does not, for each
def _obs(*rows):
    return [{"iso3": i, "period": p, "indicator": "X", "value": v} for i, p, v in rows]


def test_relation_same(cf):
    a = _obs(("BGD", "2020", "1"), ("BGD", "2021", "2"))
    assert cf.compare_obs(a, list(reversed(a)), "same", 1e-9) == []
    assert cf.compare_obs(a, a[:1], "same", 1e-9)


def test_relation_subset(cf):
    a = _obs(("BGD", "2020", "1"))
    b = _obs(("BGD", "2020", "1"), ("BGD", "2021", "2"))
    assert cf.compare_obs(a, b, "subset", 1e-9) == []
    assert cf.compare_obs(b, a, "subset", 1e-9)


def test_relation_union(cf):
    w01 = _obs(("BGD", "2020", "1"))
    q03 = _obs(("NPL", "2020", "3"))
    assert cf.compare_obs(w01 + q03, w01 + q03, "union", 1e-9) == []
    assert cf.compare_obs(w01, w01 + q03, "union", 1e-9)


def test_relation_drops_a_single_valued_dimension_one_side_lacks(cf):
    a = [{"iso3": "BGD", "period": "2020", "sex": "_T", "value": "1"}]
    b = [{"iso3": "BGD", "period": "2020", "value": "1"}]
    assert cf.compare_obs(a, b, "same", 1e-9) == []
    a2 = a + [{"iso3": "BGD", "period": "2020", "sex": "F", "value": "2"}]
    assert any("several values" in p for p in cf.compare_obs(a2, b, "same", 1e-9))


def test_relation_value_tolerance(cf):
    a = _obs(("BGD", "2020", "31.4"))
    assert cf.compare_obs(a, _obs(("BGD", "2020", "31.40000000001")), "same", 1e-9) == []
    assert cf.compare_obs(a, _obs(("BGD", "2020", "31.5")), "same", 1e-9)


# --------------------------------------------------------------------------
# the plan: runner cache, the long twin, each language's spelling
def _case(cid, args, expect=None):
    return {"id": cid, "verb": "unicefData", "live": True, "args": args, "expect": expect or {"status": "ok"},
            "_file": "get"}


def test_plan_sends_each_distinct_request_once(cf):
    cases = [_case("GET-A", {"indicator": "X", "countries": ["BGD"]}),
             _case("GET-B", {"indicator": "X", "countries": ["BGD"]}),
             _case("GET-C", {"indicator": "X", "countries": ["BGD"], "format": "wide"},
                   {"rows": {"distinct_in_long": ["iso3"]}})]
    plan = cf.make_plan(cases)
    assert len(plan["calls"]) == 2           # GET-C's long twin is GET-A's request
    assert plan["cases"]["GET-A"]["call"] == plan["cases"]["GET-B"]["call"]
    assert plan["cases"]["GET-C"]["long_call"] == plan["cases"]["GET-A"]["call"]


def test_plan_states(cf):
    cases = [_case("GET-P", {"indicator": {"pending": "later"}}),
             {"id": "COV-X", "verb": "unicef_coverage", "live": True, "args": {"indicator": "X"},
              "expect": {}, "_file": "coverage"},
             {**_case("GET-O", {"indicator": "X"}), "live": False}]
    plan = cf.make_plan(cases)
    assert plan["cases"]["GET-P"]["state"] == "pending"
    assert plan["cases"]["COV-X"]["state"] == "verb_not_built"
    assert "GET-O" not in plan["cases"]       # offline cases are not run here


def test_plan_brings_relation_partners(cf):
    cases = [_case("GET-A", {"indicator": "X"}, {"same_as": "GET-B"}), _case("GET-B", {"indicator": "Y"}),
             _case("GET-Z", {"indicator": "Z"})]
    plan = cf.make_plan(cases, {"GET-A"})
    assert set(plan["cases"]) == {"GET-A", "GET-B"}


def test_spellings(cf):
    args = {"indicator": "CME_MRY0T4", "countries": ["BGD"], "wealth": "Q1 Q5",
            "format": "wide_dimensions", "pivot": "wealth_quintile", "fallback_dataflows": False}
    assert cf.spell_python(args)["format"] == "wide_attributes"
    assert cf.spell_r(args) == ('list(indicator = c("CME_MRY0T4"), countries = c("BGD"), wealth = "Q1 Q5", '
                                'format = "wide_attributes", pivot = c("wealth_quintile"), fallback_dataflows = FALSE)')
    assert cf.spell_stata(args) == "indicator(CME_MRY0T4) countries(BGD) wealth(Q1 Q5) wide_attributes(wealth) nofallback"
    with pytest.raises(cf.NotBuilt):
        cf.spell_python({"indicator": "X", "verbose": True})
    assert cf.not_built({"not_built": "why"}) and not cf.not_built({"indicator": "X"})


def test_stata_spells_a_subnational_dataflow_with_subnational(cf):
    """Stata refuses a subnational dataflow without subnational; Python and R have no gate (GET-K02)."""
    fls = {"indicator": "ED_FLS_NUM_GAP_SEX", "countries": ["BGD"], "dataflow": "EDUCATION_FLS_SUBNATIONAL"}
    assert cf.spell_stata(fls) == ("indicator(ED_FLS_NUM_GAP_SEX) countries(BGD) "
                                   "dataflow(EDUCATION_FLS_SUBNATIONAL) subnational")
    assert "subnational" not in cf.spell_r(fls)
    assert cf.is_subnational("WASH_HOUSEHOLD_SUBNAT") and cf.is_subnational("cme_subnational")
    assert not cf.is_subnational("NUTRITION") and not cf.is_subnational("CME")


def test_every_live_data_call_case_can_be_spelled(cf, spec_doc):
    plan = cf.make_plan(cf.load_cases(spec_doc))
    for c in plan["calls"]:
        for lang in cf.LANGS:
            assert not cf.not_built(c[lang]), (c["id"], lang, c[lang])


# --------------------------------------------------------------------------
# the expect checks, on results written as a runner writes them
def _results(tmp_path, cf, cases, lang_results):
    """Write a plan and fake runner output; return the Checker."""
    plan = cf.make_plan(cases)
    out = tmp_path
    cf.write_plan(plan, out)
    for lang, by_case in lang_results.items():
        folder = out / lang
        folder.mkdir()
        (folder / "_plan").write_text(cf.plan_hash(plan) + "\n", encoding="utf-8")
        for case_id, (meta, csv_text) in by_case.items():
            cid = plan["cases"][case_id]["call"]
            (folder / f"{cid}.json").write_text(json.dumps({"outcome": "ok", **meta}), encoding="utf-8")
            if csv_text is not None:
                (folder / f"{cid}.csv").write_text(csv_text, encoding="utf-8")
    results = cf.load_results(out, plan)
    return cf.Checker(cf.load_spec(), cases, plan, results)


LONG = ("iso3,country,period,geo_type,indicator,value,sex,wealth_quintile\n"
        "BGD,Bangladesh,2020,0,X,30,_T,_T\nBGD,Bangladesh,2021,0,X,29,_T,_T\n")


def test_checks_pass_and_fail(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X", "countries": ["BGD"]},
                   {"status": "ok", "distinct": {"sex": ["_T"], "residence": ["_T"]}, "years": [2020, 2021],
                    "rows": 2, "columns": {"starts_with": ["iso3", "country", "period"]}})]
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok"}, LONG)}})
    checks = {k: v for k, v, _ in ck.check_case("python", "GET-A")}
    # residence is absent but single-valued and not selected: allowed
    assert checks == {"status": "pass", "distinct": "pass", "years": "pass", "rows": "pass", "columns": "pass"}

    cases[0]["expect"] = {"status": "partial", "distinct": {"sex": ["F", "M"]}, "rows": 3}
    checks = {k: v for k, v, _ in ck.check_case("python", "GET-A")}
    assert checks == {"status": "fail", "distinct": "fail", "rows": "fail"}


def test_missing_envelope_field_is_not_built(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X"}, {"envelope": {"defaults_applied": {"includes": {}}},
                                                 "warnings": ["no_total_served"]})]
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok", "envelope": {}}, LONG)}})
    checks = {k: v for k, v, _ in ck.check_case("python", "GET-A")}
    assert checks == {"envelope": "not_built", "warnings": "not_built"}


def test_error_cases(tmp_path, cf):
    cases = [_case("GET-E", {"indicator": "NOPE"}, {"error": "not_found"})]
    ck = _results(tmp_path, cf, cases, {"r": {"GET-E": ({"outcome": "error", "error_kind": "not_found"}, None)},
                                        "stata": {"GET-E": ({"outcome": "error", "error_kind": "other"}, None)}})
    assert ck.check_case("r", "GET-E") == [("error", "pass", "")]
    assert ck.check_case("stata", "GET-E")[0][1] == "fail"
    assert ck.cross("GET-E", ["r", "stata"])         # the two disagree on the kind


def test_cross_language_finds_a_value_difference(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X"})]
    other = LONG.replace("29", "28")
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok"}, LONG)},
                                        "r": {"GET-A": ({"query_status": "ok"}, LONG)},
                                        "stata": {"GET-A": ({"query_status": "ok"}, other)}})
    assert ck.cross("GET-A", ["python", "r"]) == []
    probs = ck.cross("GET-A", ["python", "r", "stata"])
    assert probs and "value" in probs[0]


def test_results_of_another_plan_are_left_out(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X"})]
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok"}, LONG)}})
    assert "python" in ck.results
    (tmp_path / "python" / "_plan").write_text("something else\n", encoding="utf-8")
    plan = json.loads((tmp_path / "plan.json").read_text(encoding="utf-8"))
    assert "python" not in cf.load_results(tmp_path, plan)


def test_cross_language_notes_an_empty_or_single_valued_column(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X"})]
    with_empty = LONG.replace("wealth_quintile\n", "wealth_quintile,ref_period\n").replace("_T,_T\n", "_T,_T,\n")
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok"}, with_empty)},
                                        "stata": {"GET-A": ({"query_status": "ok"}, LONG)}})
    assert ck.cross("GET-A", ["python", "stata"]) == []
    assert ck.notes["GET-A"] == ["column ref_period only in ['python'] (empty)"]


def test_cross_language_requires_the_core_columns(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X"})]
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok"}, "iso3,period,value\n")},
                                        "stata": {"GET-A": ({"query_status": "ok"}, "\n")}})
    assert any("iso3" in p for p in ck.cross("GET-A", ["python", "stata"]))


def test_same_as_leaves_out_a_column_beyond_the_spec(tmp_path, cf):
    cases = [_case("GET-A", {"indicator": "X"}, {"same_as": "GET-B"}),
             _case("GET-B", {"indicator": "X", "circa": True})]
    circa = LONG.replace("wealth_quintile\n", "wealth_quintile,target_year\n").replace("_T,_T\n", "_T,_T,2020\n")
    ck = _results(tmp_path, cf, cases, {"python": {"GET-A": ({"query_status": "ok"}, LONG),
                                                   "GET-B": ({"query_status": "ok"}, circa)}})
    assert ck.check_case("python", "GET-A") == [("same_as", "pass", "")]
