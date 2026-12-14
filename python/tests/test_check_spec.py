"""Offline tests of scripts/check_spec.py: the shipped spec and cases pass,
and bad specs and bad cases are refused.

The checker is the A1 acceptance test (internal/ARCHITECTURE_IMPLEMENTATION_PLAN.md):
every verb has arguments, typed columns, a sort and an envelope; every case
names a known verb, known columns and a known status or error; each of the 50
selection rows maps to one case. Each test below breaks one of those and
checks that the checker says so.
"""
import copy
import importlib.util
import shutil
import sys
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]
CHECKER = REPO_ROOT / "scripts" / "check_spec.py"


@pytest.fixture(scope="module")
def cs():
    spec = importlib.util.spec_from_file_location("unicefdata_check_spec", CHECKER)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


@pytest.fixture(scope="module")
def real_spec(cs):
    return cs.load_yaml(cs.SPEC_FILE)


@pytest.fixture
def spec(real_spec):
    return copy.deepcopy(real_spec)


def problems_with(problems, text):
    return [p for p in problems if text in p]


def a_case(**over):
    case = {"id": "IND-99", "verb": "unicef_indicators", "args": {"search": "water"}, "vintage": "pinned",
            "live": False, "expect": {"status": "ok", "total": 1}, "why": "a test case"}
    case.update(over)
    return case


def check_one(cs, spec, case, verb="unicef_indicators", prefix="IND-", ids=None):
    """ids: other case ids -> their verb (a set means: of the same verb)."""
    ids = ids or {}
    known = dict(ids) if isinstance(ids, dict) else {i: verb for i in ids}
    known[case.get("id")] = verb
    return cs.check_case(spec, case, verb, prefix, known)


# --------------------------------------------------------------------------
# the shipped files
# --------------------------------------------------------------------------
def test_the_shipped_spec_and_cases_pass(cs, capsys):
    assert cs.main([]) == 0
    out = capsys.readouterr().out
    assert "63 of 63 selection rows mapped" in out
    assert "W01  -> GET-W01" in out and "Y08  -> GET-Y08" in out


def test_the_shipped_spec_has_no_problems(cs, real_spec):
    assert cs.check_spec(real_spec) == []


def test_the_case_counts_follow_the_plan(cs, real_spec):
    problems, summary = cs.check_cases(real_spec, cs.CASES_DIR, cs.SELECTION_FILE, out=lambda *a: None)
    assert problems == []
    assert summary["unicefData"]["cases"] == 99            # 63 converted (K03, resolver.subnational) + 13 new (K04, #462; K05, #467; N11, #479) + 8 wide + 15 relation (L4)
    assert summary["unicef_dataflows"]["cases"] == 4
    assert summary["unicef_coverage"]["live"] == 3
    assert summary["unicef_plan:resolver"]["cases"] == 9    # the resolver, through unicef_plan
    assert summary["_selection"] == {**summary["_selection"], "rows": 63, "mapped": 63}


# --------------------------------------------------------------------------
# bad specs
# --------------------------------------------------------------------------
def test_a_missing_verb_is_refused(cs, spec):
    del spec["verbs"]["unicef_plan"]
    assert problems_with(cs.check_spec(spec), "unicef_plan is missing")


def test_a_verb_the_design_does_not_have_is_refused(cs, spec):
    spec["verbs"]["unicef_search"] = copy.deepcopy(spec["verbs"]["unicef_countries"])
    assert problems_with(cs.check_spec(spec), "unicef_search is not a verb of the design")


def test_a_verb_without_arguments_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["args"] = {}
    assert problems_with(cs.check_spec(spec), "unicef_countries: no arguments")


def test_an_argument_without_a_type_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["args"]["search"] = {"default": None}
    assert problems_with(cs.check_spec(spec), "args.search: no known type")


def test_a_default_outside_its_enum_is_refused(cs, spec):
    spec["verbs"]["unicef_indicators"]["args"]["fallback"]["default"] = "sometimes"
    assert problems_with(cs.check_spec(spec), "is not in its enum")


def test_a_column_without_a_type_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["returns"]["columns"][0] = {"name": "iso3"}
    assert problems_with(cs.check_spec(spec), "iso3 has no known type")


def test_an_unknown_type_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["returns"]["columns"][2]["type"] = "int"
    assert problems_with(cs.check_spec(spec), "geo_type has no known type")


def test_a_table_without_columns_is_refused(cs, spec):
    spec["verbs"]["unicef_aggregates"]["returns"]["columns"] = []
    assert problems_with(cs.check_spec(spec), "unicef_aggregates.columns: no columns")


def test_a_table_without_a_sort_is_refused(cs, spec):
    del spec["verbs"]["unicef_dataflows"]["returns"]["sort"]
    assert problems_with(cs.check_spec(spec), "unicef_dataflows: no sort")


def test_a_sort_on_a_column_the_table_lacks_is_refused(cs, spec):
    spec["verbs"]["unicef_dataflows"]["returns"]["sort"] = ["code"]
    assert problems_with(cs.check_spec(spec), "sort key 'code'")


def test_a_record_without_fields_is_refused(cs, spec):
    spec["verbs"]["unicef_coverage"]["returns"]["fields"] = []
    assert problems_with(cs.check_spec(spec), "unicef_coverage.fields: no columns or fields")


def test_a_missing_output_mode_is_refused(cs, spec):
    del spec["verbs"]["unicefData"]["returns"]["modes"]["wide_dimensions"]
    assert problems_with(cs.check_spec(spec), "output mode wide_dimensions is missing")


def test_a_verb_without_an_envelope_is_refused(cs, spec):
    del spec["verbs"]["unicef_indicator_card"]["envelope"]
    assert problems_with(cs.check_spec(spec), "unicef_indicator_card: no envelope")


def test_an_envelope_without_spec_version_is_refused(cs, spec):
    spec["verbs"]["unicef_indicator_card"]["envelope"]["always"].remove("spec_version")
    assert problems_with(cs.check_spec(spec), "always lacks ['spec_version']")


def test_a_discovery_table_without_paging_fields_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["envelope"]["always"].remove("total")
    assert problems_with(cs.check_spec(spec), "a discovery table lacks ['total']")


def test_an_undefined_envelope_field_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["envelope"]["always"].append("row_count")
    assert problems_with(cs.check_spec(spec), "row_count is not defined in envelope_fields")


def test_an_undefined_status_or_warning_is_refused(cs, spec):
    spec["verbs"]["unicef_countries"]["statuses"].append("empty")
    spec["verbs"]["unicef_countries"]["warnings"] = ["too_many"]
    problems = cs.check_spec(spec)
    assert problems_with(problems, "status 'empty' is not defined")
    assert problems_with(problems, "warning 'too_many' is not in warning_codes")


def test_an_error_without_its_three_spellings_is_refused(cs, spec):
    del spec["errors"]["not_found"]["stata"]
    assert problems_with(cs.check_spec(spec), "errors.not_found: needs python, r and stata")


def test_expect_keys_must_match_the_checker(cs, spec):
    spec["conformance"]["expect_keys"]["approximately"] = "anything"
    assert problems_with(cs.check_spec(spec), "only in spec ['approximately']")


def test_a_vintage_without_a_date_is_refused(cs, spec):
    spec["vintage"]["id"] = "latest"
    assert problems_with(cs.check_spec(spec), "is not a date")


def test_a_frozen_vintage_is_a_folder_of_root_vintages(cs, spec):
    """D7 (#234): the cases read a frozen vintage from metadata/vintages/<id>."""
    spec["vintage"]["frozen"] = True
    spec["vintage"]["path"] = "python/unicefdata/metadata/current"
    assert problems_with(cs.check_spec(spec), "frozen, so path must be metadata/vintages/")
    spec["vintage"]["id"] = "1999-01-01"
    spec["vintage"]["path"] = "metadata/vintages/1999-01-01"
    assert problems_with(cs.check_spec(spec), "metadata/vintages/1999-01-01 does not exist")


def test_a_spec_without_the_resolver_is_refused(cs, spec):
    spec["resolver"] = {"reads": ["_dataflow_fallback_sequences.yaml"]}
    assert problems_with(cs.check_spec(spec), "resolver: needs the files it reads and its steps")
    del spec["resolver"]
    assert problems_with(cs.check_spec(spec), "spec: no resolver")


def test_conformance_files_must_match_the_checker(cs, spec):
    del spec["conformance"]["files"]["resolver"]
    assert problems_with(cs.check_spec(spec), "conformance.files differs from check_spec.CASE_FILES")


def test_an_order_entry_outside_the_mode_is_refused(cs, spec):
    long = spec["verbs"]["unicefData"]["returns"]["modes"]["long"]
    long["order"] = long["order"] + ["category", "@other_flags"]
    problems = cs.check_spec(spec)
    assert problems_with(problems, "order entry 'category' is not a column of the mode")
    assert problems_with(problems, "order entry '@other_flags' names no group of the mode")


# --------------------------------------------------------------------------
# bad cases
# --------------------------------------------------------------------------
def test_a_good_case_passes(cs, spec):
    assert check_one(cs, spec, a_case()) == []


def test_an_unknown_verb_is_refused(cs, spec):
    assert problems_with(check_one(cs, spec, a_case(verb="unicef_search")), "unknown verb")


def test_a_case_in_another_verbs_file_is_refused(cs, spec):
    case = a_case(verb="unicef_countries", args={})
    assert problems_with(check_one(cs, spec, case), "in the file for unicef_indicators")


def test_an_unknown_argument_is_refused(cs, spec):
    case = a_case(args={"query": "water"})
    assert problems_with(check_one(cs, spec, case), "takes no argument 'query'")


def test_an_argument_outside_its_enum_is_refused(cs, spec):
    case = a_case(args={"search": "water", "fields": ["name", "summary"]})
    assert problems_with(check_one(cs, spec, case), "is not in its enum")


def test_a_missing_required_argument_is_refused(cs, spec):
    case = a_case(id="COV-99", verb="unicef_coverage", args={}, live=True)
    assert problems_with(check_one(cs, spec, case, "unicef_coverage", "COV-"), "required argument indicator")


def test_a_case_with_neither_status_nor_error_is_refused(cs, spec):
    case = a_case(expect={"total": 1})
    assert problems_with(check_one(cs, spec, case), "names no status and no error")


def test_an_unknown_status_is_refused(cs, spec):
    case = a_case(expect={"status": "empty"})
    assert problems_with(check_one(cs, spec, case), "unknown status 'empty'")


def test_a_status_the_verb_does_not_set_is_refused(cs, spec):
    case = a_case(expect={"status": "year_not_found"})
    assert problems_with(check_one(cs, spec, case), "does not set status 'year_not_found'")


def test_an_unknown_error_is_refused(cs, spec):
    case = a_case(expect={"error": "timeout"})
    assert problems_with(check_one(cs, spec, case), "unknown error 'timeout'")


def test_an_unknown_column_is_refused(cs, spec):
    case = a_case(expect={"status": "ok", "columns": ["code", "category"]})
    assert problems_with(check_one(cs, spec, case), "unknown column 'category'")


def test_an_unknown_column_in_values_is_refused(cs, spec):
    case = a_case(expect={"status": "ok", "values": [{"column": "category", "all_equal": "CME"}]})
    assert problems_with(check_one(cs, spec, case), "unknown column 'category'")


def test_a_data_call_column_is_checked_against_its_output_mode(cs, spec):
    case = {"id": "GET-Z01", "verb": "unicefData", "args": {"indicator": "CME_MRY0T4", "raw": True},
            "vintage": "pinned", "live": True, "why": "raw",
            "expect": {"status": "ok", "columns": {"includes": ["iso3"]}}}
    assert problems_with(check_one(cs, spec, case, "unicefData", "GET-"), "unknown column 'iso3' for unicefData (raw)")


def test_raw_column_names_are_compared_case_insensitively(cs, spec):
    case = {"id": "GET-Z03", "verb": "unicefData", "args": {"indicator": "CME_MRY0T4", "raw": True},
            "vintage": "pinned", "live": True, "why": "raw names as served, in any case",
            "expect": {"status": "ok", "columns": {"includes": ["REF_AREA", "ref_area", "Sex", "obs_value"]},
                       "distinct": {"wealth_quintile": ["Q1"]}}}
    assert check_one(cs, spec, case, "unicefData", "GET-") == []


def test_columns_on_a_record_verb_are_refused(cs, spec):
    case = a_case(id="CARD-99", verb="unicef_indicator_card", args={"code": "X"},
                  expect={"status": "ok", "columns": ["code"]})
    assert problems_with(check_one(cs, spec, case, "unicef_indicator_card", "CARD-"), "use fields, not columns")


def test_an_unknown_record_field_is_refused(cs, spec):
    case = a_case(id="CARD-99", verb="unicef_indicator_card", args={"code": "X"},
                  expect={"status": "ok", "fields": {"category": "CME"}})
    assert problems_with(check_one(cs, spec, case, "unicef_indicator_card", "CARD-"), "unknown field 'category'")


def test_an_unknown_envelope_field_is_refused(cs, spec):
    case = a_case(expect={"status": "ok", "envelope": {"n_countries": 1}})
    assert problems_with(check_one(cs, spec, case), "envelope has no field 'n_countries'")


def test_an_unknown_warning_code_is_refused(cs, spec):
    case = a_case(expect={"status": "no_match", "warnings": ["nothing_found"]})
    assert problems_with(check_one(cs, spec, case), "unknown warning code 'nothing_found'")


def test_an_unknown_expectation_key_is_refused(cs, spec):
    case = a_case(expect={"status": "ok", "approximately": 50})
    assert problems_with(check_one(cs, spec, case), "unknown expectation 'approximately'")


def test_another_vintage_is_refused(cs, spec):
    assert problems_with(check_one(cs, spec, a_case(vintage="2026-03-25")), "the one pinned vintage")


def test_a_live_verb_must_be_marked_live(cs, spec):
    case = a_case(id="COV-99", verb="unicef_coverage", args={"indicator": "CME_MRY0T4"}, live=False)
    assert problems_with(check_one(cs, spec, case, "unicef_coverage", "COV-"), "live must be true")


def test_a_wrong_id_prefix_is_refused(cs, spec):
    assert problems_with(check_one(cs, spec, a_case(id="DF-99")), "id must start with IND-")


def test_a_case_without_why_is_refused(cs, spec):
    assert problems_with(check_one(cs, spec, a_case(why="")), "no why")


def test_same_as_must_name_a_case(cs, spec):
    case = a_case(expect={"status": "ok", "same_as": "IND-404"})
    assert problems_with(check_one(cs, spec, case), "same_as names no case")


def test_malformed_values_keys_and_rows_are_refused(cs, spec):
    case = a_case(expect={"status": "ok", "values": [{"column": "tier", "equals": 1, "missing": True}],
                          "keys": {"column": "code", "codes": ["A"], "sha256": "x"}, "rows": -1,
                          "network": "allowed"})
    problems = check_one(cs, spec, case)
    assert problems_with(problems, "values[0] needs a column and exactly one of")
    assert problems_with(problems, "keys needs a column and one of")
    assert problems_with(problems, "rows must be a non-negative integer")
    assert problems_with(problems, "network can only be forbidden")


def test_distinct_in_long_is_for_the_data_call_and_its_long_columns(cs, spec):
    case = a_case(expect={"status": "ok", "rows": {"distinct_in_long": ["code"]}})
    assert problems_with(check_one(cs, spec, case), "rows must be an integer, or {distinct_in_long")
    get = {"id": "GET-Z02", "verb": "unicefData", "vintage": "pinned", "live": True, "why": "wide",
           "args": {"indicator": "CME_MRY0T4", "format": "wide"},
           "expect": {"status": "ok", "rows": {"distinct_in_long": ["iso3", "yr2020"]}}}
    assert problems_with(check_one(cs, spec, get, "unicefData", "GET-"), "names 'yr2020', not a long-format column")


# --------------------------------------------------------------------------
# relations between cases (layer L4) and the offline fixtures (layer L1)
# --------------------------------------------------------------------------
def a_get(**over):
    case = {"id": "GET-Z09", "verb": "unicefData", "vintage": "pinned", "live": True, "why": "a relation",
            "args": {"indicator": "CME_MRY0T4", "countries": ["BGD"]}, "expect": {"status": "ok"}}
    case.update(over)
    return case


def test_relations_must_name_existing_cases_of_the_same_verb(cs, spec):
    ids = {"GET-W01": "unicefData", "IND-01": "unicef_indicators"}
    case = a_get(expect={"status": "ok", "subset_of": "GET-NOPE", "same_data_as": "IND-01",
                         "union_of": ["GET-W01", "GET-Z09"]})
    problems = check_one(cs, spec, case, "unicefData", "GET-", ids)
    assert problems_with(problems, "subset_of names no case ('GET-NOPE')")
    assert problems_with(problems, "same_data_as names IND-01, a case of unicef_indicators")
    assert problems_with(problems, "union_of names the case itself")


def test_union_of_needs_two_cases_and_the_data_relations_are_for_the_data_call(cs, spec):
    case = a_get(expect={"status": "ok", "union_of": ["GET-W01"]})
    assert problems_with(check_one(cs, spec, case, "unicefData", "GET-", {"GET-W01": "unicefData"}),
                         "union_of must list two or more case ids")
    ind = a_case(expect={"status": "ok", "total": 1, "subset_of": "IND-01"})
    assert problems_with(check_one(cs, spec, ind, ids={"IND-01"}), "subset_of is for unicefData cases")


def test_a_changed_fixture_file_is_refused(cs, spec, tmp_path):
    man = spec["conformance"]["offline_fixtures"]["wide"]
    shutil.copytree(cs.ROOT / man["dir"], tmp_path / man["dir"])
    assert cs.check_fixtures(spec, tmp_path) == []
    f = tmp_path / man["dir"] / "wide_indicators.csv"
    f.write_bytes(f.read_bytes().replace(b",120,", b",121,", 1))
    (tmp_path / man["dir"] / "wide.csv").unlink()
    problems = cs.check_fixtures(spec, tmp_path)
    assert problems_with(problems, "wide_indicators.csv: differs from what make_wide_fixtures.py builds")
    assert problems_with(problems, "wide.csv: missing")


def test_a_fixture_manifest_entry_must_be_a_wide_mode_with_its_pivot(cs, spec):
    outs = spec["conformance"]["offline_fixtures"]["wide"]["outputs"]
    outs.append({"file": "x.csv", "format": "long"})
    outs.append({"file": "y.csv", "format": "wide", "pivot": ["sex"]})
    problems = cs.check_fixtures(spec)
    assert problems_with(problems, "x.csv: format must be a wide mode")
    assert problems_with(problems, "y.csv: pivot goes with wide_dimensions, and only there")


# --------------------------------------------------------------------------
# pending expectations
# --------------------------------------------------------------------------
def test_a_pending_value_passes_and_is_counted(cs, spec):
    case = a_case(expect={"status": "ok", "total": {"pending": "C2 decides"}})
    assert check_one(cs, spec, case) == []
    assert cs.pending_paths(case) == [("expect.total", "C2 decides")]


def test_a_pending_status_counts_as_naming_a_status(cs, spec):
    case = a_case(expect={"status": {"pending": "not settled"}})
    assert check_one(cs, spec, case) == []


def test_pending_without_a_reason_or_beside_a_value_is_refused(cs, spec):
    case = a_case(expect={"status": "ok", "total": {"pending": "", "value": 3}})
    assert problems_with(check_one(cs, spec, case), "must be the only key of its mapping")


# --------------------------------------------------------------------------
# the 62 selection rows
# --------------------------------------------------------------------------
@pytest.fixture
def cases_copy(cs, tmp_path):
    dst = tmp_path / "conformance"
    shutil.copytree(cs.CASES_DIR, dst)
    return dst


def _edit_get(path, edit):
    cases = yaml.safe_load((path / "get.yaml").read_text(encoding="utf-8"))
    edit(cases)
    (path / "get.yaml").write_text(yaml.safe_dump(cases, sort_keys=False), encoding="utf-8")


def test_an_unmapped_selection_row_is_refused(cs, real_spec, cases_copy):
    _edit_get(cases_copy, lambda cases: cases.__setitem__(slice(None), [c for c in cases if c["id"] != "GET-C04"]))
    problems, _ = cs.check_cases(real_spec, cases_copy, cs.SELECTION_FILE)
    assert problems_with(problems, "selection row C04: maps to 0 cases, not 1")


def test_a_row_mapped_twice_is_refused(cs, real_spec, cases_copy):
    def dup(cases):
        extra = copy.deepcopy(next(c for c in cases if c["id"] == "GET-W01"))
        extra["id"] = "GET-W01B"
        cases.append(extra)
    _edit_get(cases_copy, dup)
    problems, _ = cs.check_cases(real_spec, cases_copy, cs.SELECTION_FILE)
    assert problems_with(problems, "selection row W01: maps to 2 cases, not 1")


def test_a_converted_case_that_drifts_from_its_row_is_refused(cs, real_spec, cases_copy):
    def drift(cases):
        case = next(c for c in cases if c["id"] == "GET-W03")
        case["args"]["wealth"] = "Q1"
        case["expect"]["distinct"]["wealth_quintile"] = ["Q1"]
    _edit_get(cases_copy, drift)
    problems, _ = cs.check_cases(real_spec, cases_copy, cs.SELECTION_FILE)
    assert problems_with(problems, "case GET-W03: args")
    assert problems_with(problems, "case GET-W03: expect.distinct")


def test_a_converted_case_must_keep_its_row_id(cs, real_spec, cases_copy):
    _edit_get(cases_copy, lambda cases: next(c for c in cases if c["id"] == "GET-S01").__setitem__("id", "GET-S99"))
    problems, _ = cs.check_cases(real_spec, cases_copy, cs.SELECTION_FILE)
    assert problems_with(problems, "its case is GET-S99, not GET-S01")


def test_a_missing_case_file_is_refused(cs, real_spec, cases_copy):
    (cases_copy / "plan.yaml").unlink()
    (cases_copy / "resolver.yaml").unlink()
    problems, _ = cs.check_cases(real_spec, cases_copy, cs.SELECTION_FILE)
    assert problems_with(problems, "plan.yaml: missing")
    assert problems_with(problems, "resolver.yaml: missing")


def test_main_exits_1_on_a_bad_case_and_2_on_a_missing_spec(cs, cases_copy, tmp_path, capsys):
    _edit_get(cases_copy, lambda cases: cases[0]["expect"].__setitem__("status", "fine"))
    assert cs.main(["--cases", str(cases_copy)]) == 1
    assert "check_spec: FAIL" in capsys.readouterr().out
    assert cs.main(["--spec", str(tmp_path / "nope.yaml")]) == 2


def test_a_spec_that_does_not_parse_exits_2(cs, tmp_path):
    bad = tmp_path / "spec.yaml"
    bad.write_text("verbs: [unclosed\n", encoding="utf-8")
    assert cs.main(["--spec", str(bad)]) == 2


# --------------------------------------------------------------------------
# convert_row, the rule the converted cases follow
# --------------------------------------------------------------------------
def _row(case, indicator="CME_MRY0T4", country="BGD", option="", request="", expect="", why=""):
    return {"case": case, "indicator": indicator, "country": country, "option": option,
            "request": request, "expect": expect, "why": why}


def test_convert_row_options(cs):
    args, _ = cs.convert_row(_row("C08", option="nofallback", request="NUTRITION", expect="error=not_found"))
    assert args == {"indicator": "CME_MRY0T4", "countries": ["BGD"], "dataflow": "NUTRITION",
                    "fallback_dataflows": False}
    args, expect = cs.convert_row(_row("Y08", option="circa", request="", expect="error=invalid"))
    assert args["circa"] is True and "year" not in args and expect == {"error": "invalid_request"}
    args, _ = cs.convert_row(_row("Y02", option="circa;sex", request="2016;ALL", expect="years=2015 sex=F+M+_T"))
    assert args["year"] == 2016 and args["sex"] == "ALL"
    args, _ = cs.convert_row(_row("C06", option="raw", request="1", expect="sex=_T"))
    assert args["raw"] is True


def test_convert_row_expectations(cs):
    _, e = cs.convert_row(_row("M01", indicator="NT_ANT_HAZ_NE2", option="maternal_edu", request="ISCED11_1",
                               expect="maternal_edu=ISCED11_1 wealth=_T disability=PD"))
    assert e["distinct"] == {"maternal_edu_lvl": ["ISCED11_1"], "wealth_quintile": ["_T"], "disability_status": ["PD"]}
    assert e["status"] == "ok"
    _, e = cs.convert_row(_row("W08", option="wealth", request="Q9", expect="rows=0 warn=not_in_the_data"))
    assert e["status"] == "filtered_to_empty" and e["warning_text"] == "not in the data"
    assert e["warnings"] == ["filter_not_served"]
    _, e = cs.convert_row(_row("C15", indicator="A B", option="year", request="2009",
                               expect="indicator=B warn=x"))
    assert e["status"] == "partial"
    _, e = cs.convert_row(_row("C19", indicator="A B", option="year", request="2018", expect="indicator=A+B"))
    assert e["status"] == "ok"


# --------------------------------------------------------------------------
# the gate step
# --------------------------------------------------------------------------
def test_the_gate_step_reports_each_problem(tmp_path, monkeypatch):
    spec = importlib.util.spec_from_file_location("unicefdata_gate_for_spec", REPO_ROOT / "scripts" / "gate.py")
    gate = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = gate
    spec.loader.exec_module(gate)
    assert "spec" in gate.STEP_NAMES and not dict((s[0], s[1]) for s in gate.STEPS)["spec"]

    def fake_run(cmd, log, **kw):
        if "compute_expectations.py" in str(cmd[1]):
            log.write_text("Computed values in the cases:\n"
                           "  IND-01   (derived)                      ok\n"
                           "  IND-08   n_indicators                   DIFFERS: case 821, computed 822\n"
                           "\n1 of 2 computed values match their cases\n", encoding="utf-8")
            return 1
        log.write_text("| all               |   124 |   73 |      21 |\n\nProblems:\n"
                       "  case IND-03: unknown status 'fine'\n  selection row C04: maps to 0 cases, not 1\n"
                       "\ncheck_spec: FAIL (2 problems)\n", encoding="utf-8")
        return 1
    monkeypatch.setattr(gate, "run", fake_run)
    ctx = gate.Ctx(out=tmp_path, python=sys.executable, rscript="", r_libs="", stata="", base="", stata_timeout=1)
    res = gate.step_spec(ctx)
    assert res.ran == 124
    assert [f[0] for f in res.failures] == ["check_spec::case IND-03", "check_spec::selection row C04",
                                            "compute_expectations::IND-08 n_indicators"]
    assert res.failures[2][1] == "case 821, computed 822"
