"""Country aggregates: the shipped store, the offline query surface, the
``add_metadata`` enrichment it drives, and the ``crm_client`` builder.

Everything here is offline. The store under test is the one that ships
(``unicefdata/metadata/current/_unicefdata_country_aggregates.yaml``); the
builder is exercised on a synthetic CSV so the hierarchy rules (root
dropping, parent inference, label choice) are pinned independently of the
live ETL.
"""

from __future__ import annotations

import hashlib
import textwrap
from pathlib import Path

import pandas as pd
import pytest

from unicefdata import aggregates as ca
from unicefdata import crm_client
from unicefdata.sdmx_client import SDMXBadRequestError, UNICEFSDMXClient
from unicefdata.unicefdata import _add_country_metadata, clear_cache

REPO_ROOT = Path(__file__).resolve().parents[2]
PKG_STORE = (Path(ca.__file__).resolve().parent / "metadata" / "current"
             / ca.FILE_COUNTRY_AGGREGATES)

TOP_LEVEL_REPORTING = {
    "East Asia and Pacific", "Europe and Central Asia", "Latin America and Caribbean",
    "Middle East and North Africa", "North America", "South Asia", "Sub-Saharan Africa",
}


@pytest.fixture(autouse=True)
def _fresh_cache():
    ca.clear_country_aggregates_cache()
    yield
    ca.clear_country_aggregates_cache()


@pytest.fixture
def doc():
    return ca.load_country_aggregates(PKG_STORE)


# ---------------------------------------------------------------------------
# The shipped store
# ---------------------------------------------------------------------------

def test_store_ships_with_the_package():
    assert PKG_STORE.is_file(), (
        f"{ca.FILE_COUNTRY_AGGREGATES} missing from the package metadata tree "
        "(pyproject [tool.setuptools.package-data] unicefdata = metadata/**/*.yaml)"
    )


def test_store_has_the_expected_shape(doc):
    meta = doc["_metadata"]
    assert meta["content_type"] == "country_aggregates"
    assert meta["source"] and meta["source_kind"] in {"db_repo", "solr", "csv"}
    # Floors, not exact counts: the ETL grows, the store must not shrink.
    assert meta["total_aggregates"] >= 100
    assert meta["total_countries"] >= 200
    assert meta["total_memberships"] >= 3000
    assert "UNICEF" in meta["agencies"].split()
    for code, entry in doc["aggregates"].items():
        assert set(entry) >= {"agency", "type", "name", "label", "parent", "n_members", "members"}, code
        assert entry["n_members"] == len(entry["members"].split()), code
    for iso3, entry in doc["countries"].items():
        assert len(iso3) == 3 and iso3.isupper(), iso3
        assert entry["memberships"].split(), iso3


def test_roots_are_dropped_and_parents_inferred(doc):
    aggs = doc["aggregates"]
    assert "UNICEF_REPORTING_REGIONS" not in aggs
    assert "UNICEF_PROGRAMME_REGIONS" not in aggs
    assert "UNICEF_REPORTING_REGIONS" in doc["_metadata"]["roots_dropped"].split()
    assert aggs["UNICEF_ESA"]["parent"] == "UNICEF_SSA"
    assert aggs["UNICEF_WCA"]["parent"] == "UNICEF_SSA"
    assert aggs["UNICEF_WE"]["parent"] == "UNICEF_ECA"
    assert aggs["UNICEF_SSA"]["parent"] == ""
    assert aggs["WORLD_UNICEF"]["n_members"] >= 200  # the lone member of its type survives


def test_labels_keep_the_legacy_spellings(doc):
    aggs = doc["aggregates"]
    assert aggs["UNICEF_LAC"]["label"] == "Latin America and Caribbean"
    assert aggs["UNICEF_SSA"]["label"] == "Sub-Saharan Africa"
    assert aggs["WB_UMI"]["label"] == "Upper middle income"
    assert aggs["WB_LMI"]["label"] == "Lower middle income"
    # Non-UNICEF agencies keep their native name minus a trailing parenthetical
    assert "(" not in aggs["AU_CENTRAL_AFRICA"]["label"]


def test_every_shipped_tree_carries_the_same_bytes():
    """Cross-tree parity: Python, R and Stata must agree.

    Root ``metadata/current`` is not compared: under D7 (#234) it is the live
    tree and moves ahead at every refresh, while the package trees stay
    frozen at their vintage (the gate's ``frozen`` step).
    """
    trees = [
        PKG_STORE,
        REPO_ROOT / "r" / "inst" / "metadata" / "current" / ca.FILE_COUNTRY_AGGREGATES,
        REPO_ROOT / "stata" / "src" / "_" / ca.FILE_COUNTRY_AGGREGATES,
    ]
    present = [p for p in trees if p.is_file()]
    if len(present) < 2:
        pytest.skip("not running from a repository checkout")
    digests = {hashlib.sha256(p.read_bytes()).hexdigest() for p in present}
    assert len(digests) == 1, "country-aggregates store differs between shipped trees"


# ---------------------------------------------------------------------------
# Query surface
# ---------------------------------------------------------------------------

def test_aggregate_members(doc):
    members = ca.aggregate_members("UNICEF_LAC", doc=doc)
    assert "BRA" in members and "ATG" in members
    assert members == sorted(members) and len(members) >= 30
    # case-insensitive lookup
    assert ca.aggregate_members("unicef_lac", doc=doc) == members
    with pytest.raises(KeyError, match="unknown aggregate code"):
        ca.aggregate_members("UNICEF_NOWHERE", doc=doc)


def test_country_aggregates_table_and_filters(doc):
    df = ca.country_aggregates("BRA", doc=doc)
    assert list(df.columns) == ["iso3", "country", "agency", "type", "type_name",
                                "code", "name", "label", "parent"]
    assert set(df["code"]) >= {"UNICEF_LAC", "UNICEF_LACRO", "WB_LAC", "WB_UMI"}
    assert (df["iso3"] == "BRA").all() and (df["country"] == "Brazil").all()

    unicef_only = ca.country_aggregates("bra", agency="UNICEF", doc=doc)
    assert (unicef_only["agency"] == "UNICEF").all() and len(unicef_only) >= 2

    one_type = ca.country_aggregates(["BRA", "KEN"], agg_type="WB_INCOME", doc=doc)
    assert set(one_type["iso3"]) == {"BRA", "KEN"} and (one_type["type"] == "WB_INCOME").all()

    one_code = ca.country_aggregates(code="UNICEF_SSA", doc=doc)
    assert set(one_code["iso3"]) == set(ca.aggregate_members("UNICEF_SSA", doc=doc))

    assert ca.country_aggregates("XXX", doc=doc).empty


def test_list_aggregates(doc):
    df = ca.list_aggregates(doc=doc)
    assert list(df.columns) == ["code", "agency", "type", "type_name", "name",
                                "label", "parent", "n_members"]
    assert len(df) == doc["_metadata"]["total_aggregates"]
    rep = ca.list_aggregates(agency="UNICEF", agg_type="UNICEF_REP_REG_GLOBAL", doc=doc)
    assert set(rep["code"]) >= {"UNICEF_SSA", "UNICEF_ESA", "UNICEF_WCA", "UNICEF_LAC"}
    assert (rep["agency"] == "UNICEF").all()


def test_aggregate_codes_cover_the_families_cl_world_regions_misses(doc):
    codes = ca.aggregate_codes(doc)
    # Families CL_WORLD_REGIONS does not carry but the warehouse serves rows for
    assert codes >= {"AU_CENTRAL_AFRICA", "SDGRC_ECA_ALL", "UNICEF_ROSA",
                     "UNICEF_SSA", "WB_LMI", "UNSDG_AFRICA", "WORLD_UNICEF"}
    # Not in the ETL (African Union economic communities, WORLD): those are
    # caught by the code-shape rule in geo_type and by the CL_COUNTRY codelist
    # in the countries= validation, not by this store
    assert "AUREC_AMU" not in codes


# ---------------------------------------------------------------------------
# Enrichment maps
# ---------------------------------------------------------------------------

def test_region_maps_are_single_valued_and_fix_the_caribbean(doc):
    region = ca.reporting_region_map(doc)
    assert set(region.values()) == TOP_LEVEL_REPORTING
    # The 12 Caribbean states the embedded table dropped to "Unknown"
    for iso3 in ["AIA", "ATG", "BHS", "BRB", "DMA", "GRD", "KNA", "LCA", "MSR", "TCA", "VCT", "VGB"]:
        assert region.get(iso3) == "Latin America and Caribbean", iso3
    assert region["DEU"] == "Europe and Central Asia"   # WE is nested under ECA
    assert region["ETH"] == "Sub-Saharan Africa"        # ESA is nested under SSA

    programme = ca.programme_region_map(doc)
    assert programme["BRA"].startswith("Latin America")
    assert programme["IND"] == programme["BGD"]          # both ROSA
    assert programme["KEN"] != programme["NGA"]          # ESARO vs WCARO


def test_income_continent_and_flag_maps(doc):
    income = ca.income_group_map(doc)
    assert income["BRA"] == "Upper middle income"
    assert set(income.values()) == {"High income", "Upper middle income",
                                    "Lower middle income", "Low income"}
    continent = ca.continent_map(doc)
    assert continent["BRA"] == "South America"
    assert continent["MEX"] == "North America"
    assert continent["JAM"] == "North America"
    assert continent["DEU"] == "Europe"
    assert continent["KEN"] == "Africa"
    assert continent["AUS"] == "Oceania"
    assert ca.sids_map(doc).get("ATG") is True and "BRA" not in ca.sids_map(doc)
    assert ca.ldc_map(doc).get("ETH") is True
    assert ca.lldc_map(doc).get("BOL") is True
    assert ca.who_region_map(doc)["BRA"] == ca.who_region_map(doc)["USA"]  # AMRO
    assert ca.wb_region_map(doc)["BRA"]


def test_data_driven_maps_are_a_superset_of_the_embedded_tables(doc):
    rep = crm_client.compare_with_embedded(doc)
    assert rep, "comparison report should not be empty"
    assert rep["region"]["lost"] == []
    assert rep["continent"]["lost"] == []
    assert rep["continent"]["disagree"] == {}
    # Two reporting-region moves are expected (the SDMX hierarchy places
    # Djibouti and Sudan under ESA); anything else is a regression.
    assert set(rep["region"]["disagree"]) <= {"DJI", "SDN"}
    assert rep["region"]["added"] >= 10


def test_add_country_metadata_offline():
    df = pd.DataFrame({"iso3": ["BRA", "ATG", "UNICEF_SSA", "DJI", "TWN"],
                       "value": [1.0, 2.0, 3.0, 4.0, 5.0]})
    out = _add_country_metadata(df.copy(), ["region", "programme_region",
                                            "income_group", "continent", "sids"])
    row = out.set_index("iso3")
    assert row.loc["ATG", "region"] == "Latin America and Caribbean"
    assert row.loc["BRA", "programme_region"].startswith("Latin America")
    assert row.loc["BRA", "income_group"] == "Upper middle income"
    assert row.loc["BRA", "continent"] == "South America"
    assert row.loc["ATG", "sids"] is True or row.loc["ATG", "sids"] == True  # noqa: E712
    assert row.loc["BRA", "sids"] == False  # noqa: E712
    # Aggregate rows stay missing in every country-level column
    for col in ["region", "programme_region", "income_group", "continent", "sids"]:
        assert pd.isna(row.loc["UNICEF_SSA", col]), col
    # Embedded fallback still fills what the store lacks (Taiwan has no WB row)
    assert row.loc["TWN", "income_group"] == "High income"
    assert pd.isna(row.loc["TWN", "income_group_code"])   # no code behind a fallback label
    # Every classification key travels with its _code companion
    assert row.loc["ATG", "region_code"] == "UNICEF_LAC"
    assert row.loc["DJI", "region_code"] == "UNICEF_SSA"
    assert row.loc["BRA", "programme_region_code"] == "UNICEF_LACRO"
    assert row.loc["BRA", "income_group_code"] == "WB_UMI"
    assert pd.isna(row.loc["UNICEF_SSA", "region_code"])
    # Column order follows _COUNTRY_META_COLS
    assert list(out.columns)[2:] == ["region", "region_code",
                                     "programme_region", "programme_region_code",
                                     "income_group", "income_group_code",
                                     "continent", "sids"]


def test_code_maps_mirror_the_label_maps(doc):
    labels = ca.reporting_region_map(doc)
    codes = ca.reporting_region_code_map(doc)
    assert set(labels) == set(codes)
    assert codes["BRA"] == "UNICEF_LAC" and labels["BRA"] == "Latin America and Caribbean"
    assert codes["DEU"] == "UNICEF_ECA"           # WE collapsed to its top level
    assert set(codes.values()) == {"UNICEF_EAP", "UNICEF_ECA", "UNICEF_LAC", "UNICEF_MENA",
                                   "UNICEF_NA", "UNICEF_SA", "UNICEF_SSA"}
    assert ca.income_group_code_map(doc)["BRA"] == "WB_UMI"
    assert ca.programme_region_code_map(doc)["IND"] == "UNICEF_ROSA"
    assert ca.who_region_code_map(doc)["BRA"] == "WHO_AMRO"
    assert ca.wb_region_code_map(doc)["BRA"] == "WB_LAC"
    # one code per label within a type
    pairs = {(codes[i], labels[i]) for i in codes}
    assert len(pairs) == len({c for c, _ in pairs})
    with pytest.raises(ValueError, match="value must be"):
        ca.membership_map(ca.TYPE_WB_INCOME, value="name", doc=doc)


def test_client_accepts_known_aggregate_codes_in_countries():
    client = UNICEFSDMXClient()
    assert "UNICEF_SSA" in client._region_codes
    assert "AU_CENTRAL_AFRICA" in client._region_codes
    client._validate_inputs("CME_MRY0T4", ["UNICEF_SSA", "BRA", "WB_LMI"], None, None)
    # case-insensitive, as in R and Stata
    client._validate_inputs("CME_MRY0T4", ["unicef_ssa", " bra ", "Wb_Lmi", "world"],
                            None, None)
    with pytest.raises(SDMXBadRequestError, match="Invalid country code"):
        client._validate_inputs("CME_MRY0T4", ["US"], None, None)
    with pytest.raises(SDMXBadRequestError, match="Invalid country code"):
        client._validate_inputs("CME_MRY0T4", ["NOT_AN_AGGREGATE"], None, None)


def test_client_keeps_the_codelist_spelling_of_mixed_case_codes():
    # Some REF_AREA codes carry lower-case letters. Upper-casing them made
    # UNSDG_OCEANIAexAUSNZL an unknown code: the 2 Dec 2026 MCP benchmark's
    # region questions failed with "Invalid country code" in Python only.
    client = UNICEFSDMXClient()
    for typed in ["UNSDG_OCEANIAexAUSNZL", "unsdg_oceaniaexausnzl", " UNSDG_OCEANIAEXAUSNZL "]:
        assert client._canonical_area_code(typed) == "UNSDG_OCEANIAexAUSNZL"
    assert client._canonical_area_code("unsdg_southeasternasiaexausnzl") == "UNSDG_SOUTHEASTERNASIAexAUSNZL"
    assert client._canonical_area_code(" bra ") == "BRA"
    assert client._canonical_area_code("unicef_ssa") == "UNICEF_SSA"
    assert client._canonical_area_code("xyz") == "XYZ"  # unknown: upper-cased, as before
    client._validate_inputs("CME_MRY0T4", ["UNSDG_OCEANIAexAUSNZL", "unsdg_oceaniaexausnzl"], None, None)


def test_clear_cache_covers_the_store():
    ca.load_country_aggregates(PKG_STORE)
    # reload=True so the registry caches other tests rely on are rebuilt;
    # the aggregates store itself reloads lazily, hence the None check.
    cleared = clear_cache(reload=True, verbose=False)
    assert "country_aggregates" in cleared
    assert ca._cache["doc"] is None


# ---------------------------------------------------------------------------
# Loader edge cases
# ---------------------------------------------------------------------------

def test_env_override_and_malformed_store(tmp_path, monkeypatch):
    good = tmp_path / "good.yaml"
    good.write_text(textwrap.dedent("""\
        _metadata:
          content_type: country_aggregates
        aggregates:
          TEST_REG:
            agency: TEST
            type: TEST_TYPE
            type_name: Test
            name: Test region
            label: Test region
            parent: ''
            n_members: 2
            members: AAA BBB
        countries:
          AAA:
            name: Alpha
            memberships: TEST_REG
          BBB:
            name: Beta
            memberships: TEST_REG
        """), encoding="utf-8")
    monkeypatch.setenv(ca.ENV_OVERRIDE, str(good))
    ca.clear_country_aggregates_cache()
    doc = ca.load_country_aggregates()
    assert set(doc["aggregates"]) == {"TEST_REG"}
    assert ca.aggregate_members("TEST_REG") == ["AAA", "BBB"]
    assert ca.country_aggregates("AAA")["label"].tolist() == ["Test region"]

    bad = tmp_path / "bad.yaml"
    bad.write_text("regions:\n  X: Y\n", encoding="utf-8")
    with pytest.raises(ValueError, match="not a country-aggregates store"):
        ca.load_country_aggregates(bad)
    with pytest.raises(FileNotFoundError, match="not found"):
        ca.load_country_aggregates(tmp_path / "missing.yaml")


# ---------------------------------------------------------------------------
# Builder (crm_client) on a synthetic export
# ---------------------------------------------------------------------------

_SYNTHETIC_ROWS = [
    # agency, type_id, type, agg_name, agg_code, country, iso3, latest
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "UNICEF Reporting regions", "UNICEF_REPORTING_REGIONS", "Alpha", "AAA", "true"),
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "UNICEF Reporting regions", "UNICEF_REPORTING_REGIONS", "Beta", "BBB", "true"),
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "UNICEF Reporting regions", "UNICEF_REPORTING_REGIONS", "Gamma", "CCC", "true"),
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "Big region (UNICEF Rep.Regions)", "UNICEF_BIG", "Alpha", "AAA", "true"),
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "Big region (UNICEF Rep.Regions)", "UNICEF_BIG", "Beta", "BBB", "true"),
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "Small region (UNICEF Rep.Regions)", "UNICEF_SMALL", "Alpha", "AAA", "true"),
    ("UNICEF", "UNICEF_REP_REG_GLOBAL", "Reporting Region", "Other region (UNICEF Rep.Regions)", "UNICEF_OTHER", "Gamma", "CCC", "true"),
    ("WORLD_BANK", "WB_INCOME", "Income Level", "Upper middle income", "WB_UMI", "Alpha", "AAA", "true"),
    ("WORLD_BANK", "WB_INCOME", "Income Level", "Upper middle income", "WB_UMI", "Ghost", "", "true"),       # blank iso3 -> skipped
    ("WORLD_BANK", "WB_INCOME", "Income Level", "Low income", "WB_LI", "Beta", "BBB", "false"),              # not latest -> skipped
    ("UNSD", "UNSDG_REGION_GLOBAL", "World (total) by continental regions", "Antarctica", "", "Antarctica", "ATA", "true"),  # blank code -> skipped
]


def _write_synthetic_csv(path: Path) -> Path:
    header = ["source_agency", "aggregate_type_id", "aggregate_type", "native_aggregate_name",
              "unicef_aggregate_code", "native_country_name", "country_iso3", "is_latest",
              "unicef_country_name", "native_aggregate_code"]
    lines = [",".join(header)]
    for row in _SYNTHETIC_ROWS:
        agency, type_id, type_name, agg_name, agg_code, country, iso3, latest = row
        lines.append(",".join([agency, type_id, type_name, agg_name, agg_code, country,
                               iso3, latest, country, agg_code]))
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return path


def test_builder_rules_on_a_synthetic_export(tmp_path):
    rows, provenance = crm_client.read_csv_rows(_write_synthetic_csv(tmp_path / "crm.csv"))
    doc = crm_client.build_country_aggregates(
        rows, provenance, region_labels={"UNICEF_BIG": "Big Region Label"},
        synced_at="2026-01-01T00:00:00+00:00")
    meta, aggs, countries = doc["_metadata"], doc["aggregates"], doc["countries"]

    # Root dropped; non-latest, blank-iso3 and blank-code rows skipped
    assert "UNICEF_REPORTING_REGIONS" not in aggs
    assert meta["roots_dropped"] == "UNICEF_REPORTING_REGIONS"
    assert meta["rows_skipped_not_latest"] == 1
    assert meta["rows_skipped_blank_iso3"] == 1
    assert meta["rows_skipped_blank_code"] == 1
    assert "WB_LI" not in aggs and "ATA" not in countries

    # Parent inference: SMALL (AAA) < BIG (AAA, BBB); OTHER is top level
    assert aggs["UNICEF_SMALL"]["parent"] == "UNICEF_BIG"
    assert aggs["UNICEF_BIG"]["parent"] == ""
    assert aggs["UNICEF_OTHER"]["parent"] == ""

    # Labels: UNICEF code takes the codelist label; otherwise parenthetical stripped;
    # non-UNICEF agencies keep their native name.
    assert aggs["UNICEF_BIG"]["label"] == "Big Region Label"
    assert aggs["UNICEF_SMALL"]["label"] == "Small region"
    assert aggs["WB_UMI"]["label"] == "Upper middle income"

    # Members / memberships are sorted, space-separated strings
    assert aggs["UNICEF_BIG"]["members"] == "AAA BBB" and aggs["UNICEF_BIG"]["n_members"] == 2
    assert countries["AAA"]["memberships"] == "UNICEF_BIG UNICEF_SMALL WB_UMI"
    assert countries["AAA"]["name"] == "Alpha"
    assert meta["total_aggregates"] == 4 and meta["total_countries"] == 3
    assert meta["synced_at"] == "2026-01-01T00:00:00+00:00"
    assert meta["source_kind"] == "csv"

    # Round-trip through the writer keeps one key/value per line
    out = crm_client.write_country_aggregates(doc, tmp_path / "out" / "store.yaml")
    text = out.read_text(encoding="utf-8")
    assert "\n    members: AAA BBB\n" in text
    reloaded = ca.load_country_aggregates(out)
    assert reloaded["aggregates"] == aggs
    assert ca.reporting_region_map(reloaded) == {"AAA": "Big Region Label",
                                                 "BBB": "Big Region Label",
                                                 "CCC": "Other region"}


def test_solr_credentials_are_never_defaulted(tmp_path, monkeypatch):
    """No credential in source: absent env and user file -> a clear error."""
    for var in ("CRM_SOLR_USER", "CRM_SOLR_PASSWORD",
                "SOLR_READ_USER", "SOLR_READ_PASSWORD"):
        monkeypatch.delenv(var, raising=False)
    monkeypatch.setattr(crm_client, "_user_env_path", lambda: tmp_path / ".crmeta.env")
    assert not any(n.startswith("CRM_SOLR_DEFAULT") for n in dir(crm_client))
    with pytest.raises(PermissionError, match="CRM_SOLR_USER"):
        crm_client.solr_credentials()
    with pytest.raises(PermissionError):
        crm_client.fetch_solr()  # fails before any network call

    (tmp_path / ".crmeta.env").write_text(
        "# comment\nSOLR_READ_USER=u-file\nSOLR_READ_PASSWORD='p-file'\n",
        encoding="utf-8")
    assert crm_client.solr_credentials() == ("u-file", "p-file")
    monkeypatch.setenv("CRM_SOLR_USER", "u-env")
    monkeypatch.setenv("CRM_SOLR_PASSWORD", "p-env")
    assert crm_client.solr_credentials() == ("u-env", "p-env")
    assert crm_client.solr_credentials("u-arg", "p-arg") == ("u-arg", "p-arg")


def test_builder_refuses_an_empty_store(tmp_path):
    rows = [{"source_agency": "X", "aggregate_type_id": "T", "aggregate_type": "t",
             "native_aggregate_name": "n", "unicef_aggregate_code": "", "country_iso3": "AAA",
             "is_latest": "true"}]
    with pytest.raises(RuntimeError, match="no usable membership rows"):
        crm_client.build_country_aggregates(rows)
