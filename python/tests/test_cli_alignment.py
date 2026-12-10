"""3.0.0: the same answer from Python, R and Stata on the error and edge paths.

- An indicator no dataflow serves is an error (R: class unicef_not_found;
  Stata: r(677)).
- An indicator served, but not for the requested countries: an empty frame
  marked query_status "country_not_found", with a warning (it raised
  "Indicator ... not found" after walking every fallback). When none of the
  requested codes is in the shipped country list, "country_unknown"; an
  unknown code among known ones is named in a warning and still requested.
- A selection that matches nothing: "filtered_to_empty", also with raw=True.
- raw=True keeps the served columns and applies no default, but the
  countries and the caller's own selections apply (it ignored both).
- Exact duplicate rows are dropped with a warning; keep_duplicates=True
  keeps them (they raised ValueError unless ignore_duplicates=True).
- The defaults note is a DefaultsAppliedWarning, and quiet=True prints
  nothing.

R: test-cli-alignment.R; Stata: QA DL-19 and DL-20. All HTTP is mocked.
"""
import re
import warnings

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.sdmx_client import DefaultsAppliedWarning, SDMXNotFoundError

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")
CME = re.compile(r"https://sdmx\.data\.unicef\.org/ws/public/sdmxapi/rest/data/UNICEF,CME,.*")

HEADER = "DATAFLOW,REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n"
ROWS = [
    "CME,BGD,CME_MRY0T4,_T,_T,2020,30,D_PER_1000",
    "CME,BGD,CME_MRY0T4,F,_T,2020,28,D_PER_1000",
    "CME,BGD,CME_MRY0T4,M,_T,2020,32,D_PER_1000",
    "CME,BGD,CME_MRY0T4,_T,Q1,2020,40,D_PER_1000",
    "CME,BGD,CME_MRY0T4,_T,Q5,2020,20,D_PER_1000",
    "CME,IND,CME_MRY0T4,_T,_T,2020,31,D_PER_1000",
]
CSV = HEADER + "\n".join(ROWS) + "\n"
# The same rows with the first one twice.
CSV_DUP = HEADER + "\n".join([ROWS[0]] + ROWS) + "\n"


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _mock(body=CSV):
    _umod._client = None
    _umod.MetadataSync = _FakeSync
    responses.add(responses.GET, CME, body=body, status=200, content_type="text/csv")
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)


def _get(**kw):
    kw.setdefault("indicator", "CME_MRY0T4")
    kw.setdefault("dataflow", "CME")
    kw.setdefault("countries", ["BGD"])
    kw.setdefault("nometadata", True)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData(**kw)
    return df, caught


def _messages(caught, category=Warning):
    return [str(w.message) for w in caught if issubclass(w.category, category)]


# --- errors and empty results ------------------------------------------------

@responses.activate
def test_an_indicator_no_dataflow_serves_raises():
    _umod._client = None
    _umod.MetadataSync = _FakeSync
    responses.add(responses.GET, SDMX_ANY, body="Not Found", status=404)
    with pytest.raises(SDMXNotFoundError):
        unicefData(indicator="XXXXX_INVALID", countries=["BGD"], nometadata=True)


@responses.activate
def test_a_country_with_no_data_is_an_empty_frame_not_an_error():
    # TUV is in the shipped country list; the data serve BGD and IND only.
    _mock()
    df, caught = _get(countries=["TUV"])
    assert df.empty
    assert df.attrs["query_status"] == "country_not_found"
    assert any("no data for TUV in any year" in m for m in _messages(caught, UserWarning))


@responses.activate
def test_an_unknown_country_code_is_country_unknown():
    # ZZZ is in no shipped list: the code, not the data, is the likelier problem.
    _mock()
    df, caught = _get(countries=["ZZZ"])
    assert df.empty
    assert df.attrs["query_status"] == "country_unknown"
    msgs = _messages(caught, UserWarning)
    assert sum("not in the country list shipped with unicefdata" in m for m in msgs) == 1


@responses.activate
def test_an_unknown_code_among_known_ones_is_named_and_kept():
    _mock()
    df, caught = _get(countries=["BGD", "ZZZ"])
    assert not df.empty and set(df["iso3"]) == {"BGD"}
    assert "query_status" not in df.attrs or df.attrs["query_status"] not in ("country_unknown", "country_not_found")
    assert any("(CL_COUNTRY): ZZZ" in m for m in _messages(caught, UserWarning))


@responses.activate
def test_a_known_code_in_lower_case_is_not_unknown():
    _mock()
    df, caught = _get(countries=["bgd"])
    assert not df.empty
    assert not any("CL_COUNTRY" in m for m in _messages(caught, UserWarning))


def test_a_code_only_in_the_region_list_is_known():
    # WB_MI and UNDEV_054 are in CL_WORLD_REGIONS, not CL_COUNTRY: as in R and Stata
    from unicefdata.sdmx_client import UNICEFSDMXClient
    client = UNICEFSDMXClient()
    assert client.unknown_area_codes(["WB_MI", "UNDEV_054", "zzz"]) == ["zzz"]


@responses.activate
def test_a_selection_that_matches_nothing_is_filtered_to_empty():
    _mock()
    df, _ = _get(wealth="Q9")
    assert df.empty
    assert df.attrs["query_status"] == "filtered_to_empty"


# --- raw ---------------------------------------------------------------------

@responses.activate
def test_raw_keeps_the_countries_and_applies_no_default():
    _mock()
    df, _ = _get(raw=True)
    assert set(df["REF_AREA"]) == {"BGD"}
    assert len(df) == 5
    assert set(df["SEX"]) == {"_T", "F", "M"}
    assert set(df["WEALTH_QUINTILE"]) == {"_T", "Q1", "Q5"}


@responses.activate
def test_raw_applies_the_selections_the_caller_made():
    _mock()
    df, _ = _get(raw=True, wealth="Q1")
    assert list(df["WEALTH_QUINTILE"]) == ["Q1"]


@responses.activate
def test_raw_applies_sex_T_when_the_caller_passes_it():
    _mock()
    df, _ = _get(raw=True, sex="_T")  # given, so it applies; the default does not
    assert set(df["SEX"]) == {"_T"}
    assert len(df) == 3


@responses.activate
def test_raw_selection_that_matches_nothing_is_filtered_to_empty():
    _mock()
    df, _ = _get(raw=True, wealth="Q9")
    assert df.empty
    assert df.attrs["query_status"] == "filtered_to_empty"


# --- duplicates ----------------------------------------------------------------

@responses.activate
def test_exact_duplicates_are_dropped_with_a_warning():
    _mock(CSV_DUP)
    df, caught = _get(sex="ALL", wealth="ALL")
    assert len(df) == 5
    assert any("Dropped 1 exact duplicate" in m for m in _messages(caught, UserWarning))


@responses.activate
def test_keep_duplicates_keeps_them():
    _mock(CSV_DUP)
    df, caught = _get(sex="ALL", wealth="ALL", keep_duplicates=True)
    assert len(df) == 6
    assert not any("duplicate" in m for m in _messages(caught))


@responses.activate
def test_ignore_duplicates_is_accepted():
    _mock(CSV_DUP)
    df, _ = _get(sex="ALL", wealth="ALL", ignore_duplicates=True)
    assert len(df) == 5


# --- the note and quiet --------------------------------------------------------

@responses.activate
def test_the_defaults_note_is_a_warning_not_a_print(capsys):
    _mock()
    capsys.readouterr()
    df, caught = _get()
    notes = _messages(caught, DefaultsAppliedWarning)
    assert len(notes) == 1
    assert notes[0].startswith("Note: CME_MRY0T4 - defaults applied; other values are available:")
    assert "  sex: _T (default); also F M" in notes[0]
    assert "  wealth: _T (default); also Q1 Q5" in notes[0]
    assert "defaults applied" not in capsys.readouterr().out


@responses.activate
def test_quiet_prints_nothing_but_keeps_warnings_about_the_request(capsys):
    _mock(CSV_DUP)
    capsys.readouterr()
    df, caught = _get(quiet=True, nometadata=False, wealth="ALL")
    assert capsys.readouterr().out == ""
    assert not _messages(caught, DefaultsAppliedWarning)
    assert any("exact duplicate" in m for m in _messages(caught, UserWarning))
    # sex _T (the default, its note filtered) x wealth _T Q1 Q5, the repeated
    # _T/_T row dropped
    assert len(df) == 3
