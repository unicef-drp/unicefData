"""One selection rule for every disaggregation, the same in R and Stata.

    None                                -> the dimension's default (its total)
    "Q1" / ["Q1","Q5"] / "Q1+Q5" /
    "Q1 Q5" / "Q1,Q5" / "q1+q5"         -> those codes
    "ALL" (any case, anywhere)          -> every value served, total included
    codes not served                    -> dropped, with a warning
    no code served                      -> 0 rows (fail closed)
    "_T" alone, not served              -> the default (never 0 rows)
    a dimension the data does not have  -> ignored, with a warning

Before 3 Dec 2026 wealth_quintile="Q1+Q5" compared the whole string with each
code, matched nothing, and returned every quintile. Mocked HTTP; no network.
The R twin is r/tests/testthat/test-selection-parity.R; the Stata one is QA
DL-14 in stata/qa/run_tests.do.
"""

import re
import warnings

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.sdmx_client import _parse_selection, _words_to_codes

BASE_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data"
SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")
CME_PATTERN = re.compile(rf"{re.escape(BASE_URL)}/UNICEF,.*CME_MRY0T4.*")


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _reset():
    _umod._client = None
    _umod.MetadataSync = _FakeSync


def _mock(csv_body):
    responses.add(responses.GET, CME_PATTERN, body=csv_body, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)


def _csv():
    """BRA 2020: every sex x wealth cell (F/M/_T x Q1..Q5/_T), 18 rows."""
    header = (
        "DATAFLOW,REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,"
        "OBS_VALUE,UNIT_MEASURE,OBS_STATUS,DATA_SOURCE\n"
    )
    rows, i = "", 0
    for sex in ["_T", "F", "M"]:
        for wq in ["_T", "Q1", "Q2", "Q3", "Q4", "Q5"]:
            rows += f"CME,BRA,CME_MRY0T4,{sex},{wq},2020,{10 + i},D_PER_1000,AVAILABLE,SURVEY\n"
            i += 1
    return header + rows


CSV = _csv()


def _get(**kw):
    _reset(); _mock(CSV)
    return unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", **kw)


@pytest.mark.parametrize("value,expected", [
    (None, None),
    ("", None),
    ("Q1", ["Q1"]),
    ("Q1+Q5", ["Q1", "Q5"]),
    ("Q1 Q5", ["Q1", "Q5"]),
    ("Q1, Q5", ["Q1", "Q5"]),
    (["Q1", "Q5"], ["Q1", "Q5"]),
    (["Q1+Q2", "Q5"], ["Q1", "Q2", "Q5"]),
    ("all", ["ALL"]),
    (["Q1", "All"], ["ALL"]),
])
def test_parse_selection(value, expected):
    assert _parse_selection(value) == expected


@responses.activate
def test_default_is_the_total():
    df = _get()
    assert set(df["wealth_quintile"]) == {"_T"} and set(df["sex"]) == {"_T"}


@pytest.mark.parametrize("value", ["Q1+Q5", "Q1 Q5", "Q1,Q5", ["Q1", "Q5"], "q1+q5"])
@responses.activate
def test_several_codes_every_spelling(value):
    df = _get(wealth=value)
    assert set(df["wealth_quintile"]) == {"Q1", "Q5"}
    assert len(df) == 2  # sex still defaults to _T


@responses.activate
def test_all_keeps_every_value_with_the_total():
    df = _get(wealth="ALL")
    assert set(df["wealth_quintile"]) == {"_T", "Q1", "Q2", "Q3", "Q4", "Q5"}


@responses.activate
def test_all_on_two_dimensions():
    df = _get(sex="all", wealth="ALL")
    assert len(df) == 18


@responses.activate
def test_sex_list_and_wealth_list_compose():
    df = _get(sex="F+M", wealth=["Q1", "Q5"])
    assert len(df) == 4
    assert set(df["sex"]) == {"F", "M"}


@responses.activate
def test_partly_unserved_keeps_the_served_and_warns():
    # A UserWarning, as R warns and Stata prints in red (4 Dec 2026; it was a
    # log line).
    with pytest.warns(UserWarning, match="Q9 not in the data"):
        df = _get(wealth="Q1+Q9")
    assert set(df["wealth_quintile"]) == {"Q1"}


@responses.activate
def test_a_warning_made_an_error_is_raised_not_retried():
    # warnings.simplefilter("error"): the warning is raised to the caller,
    # not taken for a failed response and retried into an empty frame
    # (#203 review).
    import warnings
    from unicefdata.sdmx_client import DefaultsAppliedWarning
    with warnings.catch_warnings():
        warnings.simplefilter("error", UserWarning)
        warnings.simplefilter("ignore", DefaultsAppliedWarning)
        with pytest.raises(UserWarning, match="Q9 not in the data"):
            _get(wealth="Q1+Q9")


@responses.activate
def test_none_served_fails_closed():
    with pytest.warns(UserWarning, match="returning 0 rows"):
        df = _get(wealth="Q9")
    assert df.empty
    assert df.attrs.get("query_status") == "filtered_to_empty"


@responses.activate
def test_unserved_total_behaves_like_the_default():
    # residence is not in this frame at all; _T asked of it is a no-op, and a
    # _T asked of a served dimension that lacks one keeps everything.
    df = _get(sex="_T", wealth="_T")
    assert len(df) == 1


@responses.activate
def test_dimension_the_data_lacks_is_ignored_with_a_warning():
    # A UserWarning, as R's warning() and Stata's note (it was a log line).
    with pytest.warns(UserWarning, match="has no residence dimension"):
        df = _get(residence="U")
    assert len(df) == 1


# --- Residence words (#239) ------------------------------------------------
# URBAN, RURAL and TOTAL are what users type; the API serves U, R and _T. They
# were passed on unchanged and returned 0 rows in all three languages. Live
# cases R02 and R03 in tests/fixtures/selection_cases.txt check the same on
# real data; the R twin is in r/tests/testthat/test-selection-parity.R.

@pytest.mark.parametrize("col,codes,expected", [
    ("residence", ["URBAN", "RURAL"], ["U", "R"]),
    ("RESIDENCE", ["urban"], ["U"]),
    ("residence", ["Total"], ["_T"]),
    ("residence", ["U", "URBAN"], ["U"]),
    ("residence", ["ALL"], ["ALL"]),
    ("residence", None, None),
    ("wealth_quintile", ["TOTAL"], ["TOTAL"]),
])
def test_words_to_codes(col, codes, expected):
    assert _words_to_codes(col, codes) == expected


def _residence_csv():
    """BRA 2020, residence _T, U and R."""
    return _csv_dim("RESIDENCE", ["_T", "U", "R"])


@pytest.mark.parametrize("value,expected", [
    ("URBAN", {"U"}),
    ("RURAL", {"R"}),
    ("URBAN RURAL", {"U", "R"}),
    ("urban+Rural", {"U", "R"}),
    (["URBAN", "R"], {"U", "R"}),
    ("TOTAL", {"_T"}),
    ("total", {"_T"}),
])
@responses.activate
def test_residence_words_mean_the_codes(value, expected):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = _get_csv(_residence_csv(), residence=value)
    assert set(df["residence"]) == expected
    assert not [w for w in caught if "not in the data" in str(w.message)]


@responses.activate
def test_residence_words_in_raw():
    df = _get_csv(_residence_csv(), residence="URBAN", raw=True)
    assert set(df["RESIDENCE"]) == {"U"}


@responses.activate
def test_total_on_a_dimension_the_data_lacks_is_not_warned():
    # As residence="_T": a total asked of a dimension the data lacks is a no-op.
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = _get(residence="TOTAL")
    assert len(df) == 1
    assert not [w for w in caught if "has no residence dimension" in str(w.message)]


# --- Defaults where _T is not served -------------------------------------
# No selection: _T wherever it is served, whatever the metadata says; where it
# is not, age takes the first of _T Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE, disability
# PD, and any other dimension keeps every value. The live cases in
# tests/fixtures/selection_cases.txt check the same on real indicators.

def _csv_dim(col, codes):
    header = "DATAFLOW,REF_AREA,INDICATOR,SEX,%s,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n" % col
    return header + "".join(
        f"CME,BRA,CME_MRY0T4,_T,{c},2020,{10 + i},PCNT\n" for i, c in enumerate(codes)
    )


def _get_csv(body, **kwargs):
    _reset(); _mock(body)
    return unicefData(indicator="CME_MRY0T4", countries=["BRA"], dataflow="CME", **kwargs)


@pytest.mark.parametrize("served,expected", [
    (["_T", "Y0T4", "M0T11"], {"_T"}),
    (["Y0T4", "M0T11", "M12T23"], {"Y0T4"}),
    (["Y15T19", "Y15T49", "Y20T24"], {"Y15T49"}),
    (["Y2T4", "Y3T4"], {"Y2T4", "Y3T4"}),
])
@responses.activate
def test_age_default(served, expected):
    df = _get_csv(_csv_dim("AGE", served))
    assert set(df["age"]) == expected


@pytest.mark.parametrize("served,expected", [
    (["_T", "PD", "PWD"], {"_T"}),
    (["PD", "PWD"], {"PD"}),
])
@responses.activate
def test_disability_default(served, expected):
    df = _get_csv(_csv_dim("DISABILITY_STATUS", served))
    assert set(df["disability_status"]) == expected


@responses.activate
def test_total_default_does_not_depend_on_the_metadata():
    # CME_MRY0T4's metadata lists no RESIDENCE total; _T is served, so it is
    # the default all the same.
    df = _get_csv(_csv_dim("RESIDENCE", ["_T", "U", "R"]))
    assert set(df["residence"]) == {"_T"}


@responses.activate
def test_no_total_served_keeps_every_value():
    df = _get_csv(_csv_dim("RESIDENCE", ["U", "R"]))
    assert set(df["residence"]) == {"U", "R"}


# --- Reshaped output: the same selection, then the pivot ------------------

@responses.activate
def test_wide_attributes_pivots_the_selection():
    # CME_MRY0T4 has no age, residence or maternal education: before 3 Dec
    # 2026 those all-missing columns sat in the pivot index and pandas dropped
    # every row - wide_attributes returned 0 rows.
    df = _get(wealth="Q1+Q5", format="wide_attributes", pivot="wealth_quintile")
    assert len(df) == 1
    assert {"value_Q1", "value_Q5"} <= set(df.columns)
    assert not {"value_Q2", "value__T"} & set(df.columns)


@responses.activate
def test_wide_attributes_default_is_the_total():
    df = _get(format="wide_attributes", pivot="wealth_quintile")
    assert "value__T" in df.columns
    assert not {"value_Q1", "value_Q5"} & set(df.columns)


# --- The user is told when a default drops values -------------------------
# One line per dimension a default narrowed, with the values left out, then
# how to get them. The same note in R and Stata. Since 3.0.0 it is a
# DefaultsAppliedWarning (it was printed with no switch); test_cli_alignment.py
# covers quiet=True.

def _note(get, *args, **kw):
    """The defaults notes the call issued, joined."""
    import warnings
    from unicefdata.sdmx_client import DefaultsAppliedWarning
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        get(*args, **kw)
    return "\n".join(str(w.message) for w in caught
                     if issubclass(w.category, DefaultsAppliedWarning))


@responses.activate
def test_default_note_lists_the_other_values(capsys):
    out = _note(_get)
    assert "Note: CME_MRY0T4 - defaults applied; other values are available:" in out
    assert "  sex: _T (default); also F M" in out
    assert "  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5" in out
    assert out.index("  sex:") < out.index("  wealth:")
    assert 'Select them with the option, e.g. sex="F", or "ALL" for every value.' in out
    assert "defaults applied" not in capsys.readouterr().out


@responses.activate
def test_default_note_names_only_the_defaulted_dimensions():
    out = _note(_get, sex="ALL")
    assert "  wealth: _T (default)" in out and "  sex:" not in out


@responses.activate
def test_no_default_note_when_everything_is_selected():
    assert "defaults applied" not in _note(_get, sex="ALL", wealth="Q1")


@responses.activate
def test_default_note_for_a_fallback_default():
    out = _note(_get_csv, _csv_dim("DISABILITY_STATUS", ["PD", "PWD"]))
    assert "  disability: PD (default); also PWD" in out


def test_default_note_for_a_dimension_without_an_option():
    from unicefdata.sdmx_client import _format_default_note
    out = _format_default_note("WS_SCH_W-I", [("sch_type", "_T", ["PRE_SCH", "PRI_SCH"]),
                                              ("residence", "_T", ["R", "U"])])
    assert out.splitlines() == [
        "Note: WS_SCH_W-I - defaults applied; other values are available:",
        "  residence: _T (default); also R U",
        "  sch_type: _T (default); also PRE_SCH PRI_SCH",
        '  Select them with the option, e.g. residence="R", or "ALL" for every value.',
        "  sch_type: no option; raw=True returns every value.",
    ]
