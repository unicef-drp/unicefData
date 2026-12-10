"""The package resolves indicators from the shipped metadata, not hard-coded tables.

The hard-coded dataflow and indicator tables (``UNICEF_DATAFLOWS``,
``COMMON_INDICATORS`` and their helpers in ``config.py``) were removed in favour
of ``_unicefdata_indicators_metadata.yaml``. These tests check that:

1. the client loads every code of that file;
2. the primary dataflow of the codes the removed ``COMMON_INDICATORS`` table
   carried still comes from the metadata;
3. the removed names stay removed.

Until 3.0.1 this was a print-and-return script that pytest skipped
(``collect_ignore`` in ``conftest.py``) and could not fail (dev #286). Offline:
it reads only the shipped metadata.
"""

from pathlib import Path

import pytest
import yaml

import unicefdata
import unicefdata.config as config
from unicefdata.indicator_registry import primary_dataflow
from unicefdata.sdmx_client import UNICEFSDMXClient

METADATA_FILE = (Path(unicefdata.__file__).resolve().parent / "metadata" / "current"
                 / "_unicefdata_indicators_metadata.yaml")


@pytest.fixture(scope="module")
def client():
    return UNICEFSDMXClient()


def test_the_client_loads_every_code_of_the_shipped_metadata(client):
    with open(METADATA_FILE, encoding="utf-8") as fh:
        shipped = yaml.safe_load(fh)
    codes = shipped["indicators"]
    assert len(codes) == int(shipped["metadata"]["indicator_count"])
    assert set(client._indicators_metadata) == set(codes)
    assert "CME_MRY0T4" in client._indicators_metadata


# The codes of the removed COMMON_INDICATORS table, with the primary dataflow
# the metadata lists first for each.
COMMON_INDICATORS = [
    ("CME_MRY0T4", "CME"),
    ("NT_ANT_HAZ_NE2_MOD", "NUTRITION"),
    ("ED_CR_L1_UIS_MOD", "EDUCATION_UIS_SDG"),
    ("IM_DTP3", "IMMUNISATION"),
    ("WS_PPL_W-SM", "WASH_HOUSEHOLDS"),
    ("MNCH_MMR", "MNCH"),
    ("PT_CHLD_Y0T4_REG", "PT"),
    ("PT_F_15-49_FGM", "PT_FGM"),
    ("ECD_CHLD_LMPSL", "ECD"),
]


@pytest.mark.parametrize("code, dataflow", COMMON_INDICATORS)
def test_the_primary_dataflow_comes_from_the_metadata(client, code, dataflow):
    listed = client._indicators_metadata[code]["dataflows"]
    first = listed if isinstance(listed, str) else listed[0]
    assert first == dataflow
    assert primary_dataflow(code) == dataflow


@pytest.mark.parametrize("name", [
    "UNICEF_DATAFLOWS",
    "COMMON_INDICATORS",
    "get_dataflow_for_indicator",
    "get_indicator_metadata",
    "list_indicators_by_sdg",
    "list_indicators_by_dataflow",
    "get_all_sdg_targets",
    "get_indicators",
    "get_dataflows",
])
def test_the_hard_coded_tables_stay_removed(name):
    assert not hasattr(config, name)
