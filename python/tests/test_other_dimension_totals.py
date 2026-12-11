"""
Dimensions outside the named list default to their total too (no network).

WASH_SCHOOLS serves primary, secondary and all schools (SCH_TYPE) for the same
indicator, area and year. Only sex, age, wealth, residence, maternal education,
education level, ethnic group and disability were collapsed to their total, and
the default light column set then dropped SCH_TYPE, so the three school types
came back as three unlabelled rows per year: exact duplicates where the values
coincide (North America, 100% three times), several "headline" values where
they do not. Found by the 2 Dec 2026 MCP benchmark (WS_SCH_W-I for UNICEF_NA,
WS_SCH_W-B for UNICEF_EAP).
"""

import pandas as pd

from unicefdata.sdmx_client import UNICEFSDMXClient


def _wash_schools_reply() -> pd.DataFrame:
    rows = []
    for year, values in [("2010", (100, 100, 100)), ("2015", (98.0, 99.5, 98.7))]:
        for sch, v in zip(("PRI_SCH", "SEC_SCH", "_T"), values):
            rows.append({"REF_AREA": "UNICEF_NA", "INDICATOR": "WS_SCH_W-I", "SERVICE_TYPE": "WAT",
                         "SCH_TYPE": sch, "RESIDENCE": "_T", "UNIT_MEASURE": "PCNT",
                         "TIME_PERIOD": year, "OBS_VALUE": v})
    return pd.DataFrame(rows)


def test_school_type_defaults_to_its_total():
    client = UNICEFSDMXClient()
    df = client._clean_dataframe(_wash_schools_reply(), "WS_SCH_W-I", ["UNICEF_NA"],
                                 sex_filter=None, dropna=False, dataflow="WASH_SCHOOLS")
    assert len(df) == 2
    assert set(df["sch_type"]) == {"_T"}
    assert df.groupby("period").size().max() == 1
    assert sorted(df["value"].tolist()) == [98.7, 100.0]


def test_a_requested_school_type_wins_over_the_total():
    client = UNICEFSDMXClient()
    df = client._clean_dataframe(_wash_schools_reply(), "WS_SCH_W-I", ["UNICEF_NA"],
                                 sex_filter=None, dropna=False, dataflow="WASH_SCHOOLS",
                                 dim_filters={"sch_type": "SEC_SCH"})
    assert set(df["sch_type"]) == {"SEC_SCH"}
    assert sorted(df["value"].tolist()) == [99.5, 100.0]


def test_other_dimension_columns_come_from_the_schema():
    client = UNICEFSDMXClient()
    df = client._clean_dataframe(_wash_schools_reply(), "WS_SCH_W-I", None,
                                 sex_filter=None, dropna=False, dataflow="WASH_SCHOOLS")
    cols = client._other_dimension_columns("WASH_SCHOOLS", df)
    assert "sch_type" in cols and "service_type" in cols
    assert "iso3" not in cols and "indicator" not in cols and "period" not in cols
    assert client._other_dimension_columns(None, df) == []
