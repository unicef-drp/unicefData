"""#D7 (issue #99) — codelist_value_label(dim, code, lang).

Resolves dim -> CL_<DIM> -> {code: label}; echoes the code on any miss. Reads
the populated codelist labels from the r/inst metadata root (the bundled python
copy ships codelists: {}). lang is accepted for API stability but is a no-op
(synced labels are English-only).
"""

from unicefdata import codelist_value_label as exported_label
from unicefdata.dimensions import codelist_value_label


def test_wealth_quintile_labels():
    assert codelist_value_label("WEALTH_QUINTILE", "Q1") == "Lowest"
    assert codelist_value_label("WEALTH_QUINTILE", "Q5") == "Highest"


def test_residence_labels():
    # Label wording is metadata-vintage dependent (e.g. "Urban area" on one
    # vintage vs "Urbana" on another) — assert a meaningful label resolved,
    # not an exact string.
    u = codelist_value_label("RESIDENCE", "U")
    r = codelist_value_label("RESIDENCE", "R")
    assert u != "U" and "urban" in u.lower()
    assert r != "R" and "rural" in r.lower()


def test_age_labels():
    assert codelist_value_label("AGE", "Y15T19") == "15 to 19 years old"
    assert codelist_value_label("AGE", "_T") == "Total"


def test_dim_is_case_insensitive():
    assert codelist_value_label("wealth_quintile", "Q1") == "Lowest"


def test_unknown_code_echoes_input():
    assert codelist_value_label("WEALTH_QUINTILE", "NOPE") == "NOPE"


def test_unknown_dimension_echoes_code():
    # SEX has no codelist on the UNICEF SDMX API -> graceful echo, not an error.
    assert codelist_value_label("SEX", "M") == "M"
    assert codelist_value_label("NOT_A_DIM", "X") == "X"


def test_lang_param_is_accepted_but_noop():
    # lang is accepted for API stability but currently has no effect.
    assert codelist_value_label("RESIDENCE", "U", lang="fr") == codelist_value_label("RESIDENCE", "U")


def test_exported_from_package_top_level():
    assert exported_label is codelist_value_label
