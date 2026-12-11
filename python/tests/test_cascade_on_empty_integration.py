"""Live SDMX integration tests for the fallback dataflows and cascade_on_empty.

Network-gated. Run only with ``RUN_LIVE_TESTS=1`` (the local gate does):

    RUN_LIVE_TESTS=1 pytest python/tests/test_cascade_on_empty_integration.py -v

Each case is an indicator, a country and a year that the indicator's FIRST
dataflow does not have and a later dataflow does. The tests prove, against
the real API, that:

  (a) the first dataflow alone (fallback_dataflows=False) returns empty and
      says why (query_status year_not_found / year_beyond_range);
  (b) the default call walks on to the fallback dataflows after that year
      miss and returns the row. This is 3.0.0 behaviour (#203: a year miss
      keeps walking the fallbacks). Before 3.0.0 the default stopped at the
      first dataflow, which is what the old version of this file asserted;
      it failed on every case from then on (dev #223);
  (c) cascade_on_empty=True returns the row too.

Without these tests the fallback could be wired correctly and still not
recover real data (an SDMX-side surprise we would not catch).
"""

import math
import os

import pytest

from unicefdata import unicefData

LIVE = pytest.mark.skipif(
    os.environ.get("RUN_LIVE_TESTS") != "1",
    reason="Live SDMX integration test; set RUN_LIVE_TESTS=1 to enable.",
)


# 5 live queries: the indicator's first dataflow has no row for the
# country-year, GLOBAL_DATAFLOW has one. Found with
#     python python/scripts/find_cascade_cases.py --first EDUCATION_UIS_SDG
# on 4 Dec 2026. Rerun it after a metadata refresh: the cases go stale when
# UNICEF fills the first dataflow. The original five (CME_TMY*, PV_CHLD_DPRV)
# did by Dec 2026; in a sample of 23 first dataflows only EDUCATION_UIS_SDG
# still has rows that exist in GLOBAL_DATAFLOW alone (dev #223).
def assert_requested_year(df, year):
    """Every row is in the requested year (period is decimal: 2018.5 is
    mid-2018). A later dataflow queried without the year restriction would
    return rows, just not this year's (Copilot's review of dev #232)."""
    periods = sorted({float(p) for p in df["period"]})
    assert periods and all(math.floor(p) == year for p in periods), (
        f"asked for {year}, got periods {periods}")


LIVE_FIXTURES = [
    # (indicator, iso3, year)
    ("ED_ANAR_L02", "IDN", 2017),
    ("ED_MAT_G23", "MDG", 2018),
    ("ED_MAT_L1", "KEN", 2018),
    ("ED_MAT_L2", "MAR", 2015),
    ("ED_READ_G23", "MDG", 2018),
]


@LIVE
@pytest.mark.parametrize("indicator,iso3,year", LIVE_FIXTURES)
def test_live_first_dataflow_alone_is_empty(indicator, iso3, year):
    """The case holds: the first dataflow has no row for the country-year."""
    df = unicefData(indicator=indicator, countries=[iso3], year=year,
                    fallback_dataflows=False)
    assert df.empty, (
        f"{indicator} {iso3} {year}: the first dataflow now has this row; "
        f"replace the case (python/scripts/find_cascade_cases.py)"
    )
    assert df.attrs.get("query_status") in ("year_not_found", "year_beyond_range")


@LIVE
@pytest.mark.parametrize("indicator,iso3,year", LIVE_FIXTURES)
def test_live_default_walks_on_after_a_year_miss(indicator, iso3, year):
    """3.0.0: after a year miss the default goes on to the fallback dataflows."""
    first = unicefData(indicator=indicator, countries=[iso3], year=year,
                       fallback_dataflows=False).attrs.get("dataflow")
    assert first, "the first-dataflow call did not say which dataflow it asked"
    df = unicefData(indicator=indicator, countries=[iso3], year=year)
    assert not df.empty, f"{indicator} {iso3} {year}: the default did not walk on"
    # the dataflows that served the rows (set by _fetch_indicators); a
    # missing attr must fail, not pass by comparing None with a name
    served = df.attrs.get("dataflows")
    assert served, "the result does not say which dataflow served it"
    assert first not in served, f"served by {served}, which includes the first dataflow"
    assert set(df["iso3"]) == {iso3}
    assert_requested_year(df, year)


@LIVE
@pytest.mark.parametrize("indicator,iso3,year", LIVE_FIXTURES)
def test_live_cascade_recovers_data(indicator, iso3, year):
    """cascade_on_empty=True recovers the row from a later dataflow."""
    df = unicefData(
        indicator=indicator, countries=[iso3], year=year,
        cascade_on_empty=True,
    )
    assert not df.empty, (
        f"{indicator} {iso3} {year} should recover data from a later "
        f"dataflow; got empty"
    )
    # The rows are the requested country-year, not some other year of it.
    assert set(df["iso3"]) == {iso3}
    assert_requested_year(df, year)
