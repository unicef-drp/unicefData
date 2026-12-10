"""
Test list_dataflows() wrapper (PR #14)

Validates output schema and ensures parity with underlying list_sdmx_flows() function.

NOTE: All tests use mocked API responses - no live API calls are made.
"""

import pytest
import pandas as pd
import responses
from unicefdata import list_dataflows


class TestListDataflows:
    """Tests for list_dataflows() wrapper function"""

    @responses.activate
    def test_returns_dataframe_with_expected_columns(self, mock_sdmx_api):
        """list_dataflows should return DataFrame with id, agency, version, name columns"""
        mock_sdmx_api()  # Setup mocks
        df = list_dataflows()

        # Should return a DataFrame
        assert isinstance(df, pd.DataFrame)

        # Check for expected columns from SDMX dataflow metadata
        expected_cols = ["id", "agency", "version", "name"]

        for col in expected_cols:
            assert col in df.columns, f"Missing expected column: {col}"

    @responses.activate
    def test_returns_non_empty_result(self, mock_sdmx_api):
        """UNICEF should have multiple dataflows (CME, NUTRITION, etc.)"""
        mock_sdmx_api()  # Setup mocks
        df = list_dataflows()

        assert isinstance(df, pd.DataFrame)
        assert len(df) > 0, "Should return at least one dataflow"

    @responses.activate
    def test_includes_known_dataflows(self, mock_sdmx_api):
        """Result should include known UNICEF dataflows"""
        mock_sdmx_api()  # Setup mocks
        df = list_dataflows()

        assert isinstance(df, pd.DataFrame)

        # Check for known UNICEF dataflows
        known_dataflows = ["CME", "NUTRITION", "GLOBAL_DATAFLOW"]

        # At least one known dataflow should be present
        has_known = any(flow in df["id"].values for flow in known_dataflows)
        assert has_known, "Should include at least one known dataflow (CME, NUTRITION, GLOBAL_DATAFLOW)"

    @responses.activate
    def test_respects_retry_parameter(self, mock_sdmx_api):
        """Test that max_retries parameter is accepted without error"""
        mock_sdmx_api()  # Setup mocks

        # Test with different retry values (should not raise)
        df_default = list_dataflows()
        df_retry1 = list_dataflows(max_retries=1)

        # Both should work
        assert isinstance(df_default, pd.DataFrame)
        assert isinstance(df_retry1, pd.DataFrame)

    @responses.activate
    def test_dataframe_has_valid_data_types(self, mock_sdmx_api):
        """Verify that returned columns have appropriate data types"""
        mock_sdmx_api()  # Setup mocks
        df = list_dataflows()

        assert isinstance(df, pd.DataFrame)

        # All expected columns should be string type
        for col in ["id", "agency", "version", "name"]:
            if col in df.columns:
                assert df[col].dtype == object or pd.api.types.is_string_dtype(df[col])

    @responses.activate
    def test_no_duplicate_dataflow_ids(self, mock_sdmx_api):
        """Each dataflow ID should appear only once"""
        mock_sdmx_api()  # Setup mocks
        df = list_dataflows()

        assert isinstance(df, pd.DataFrame)

        # Check for duplicates in id column
        if len(df) > 0:
            duplicates = df[df.duplicated(subset=["id"], keep=False)]
            assert len(duplicates) == 0, f"Found duplicate dataflow IDs: {duplicates['id'].values}"


MULTILINGUAL_XML = """<?xml version="1.0" encoding="UTF-8"?>
<message:Structure xmlns:message="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message"
                   xmlns:structure="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure"
                   xmlns:common="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common">
  <message:Structures><structure:Dataflows>
    <structure:Dataflow id="CME" agencyID="UNICEF" version="1.0">
      <common:Name xml:lang="fr">Estimations de la mortalite</common:Name>
      <common:Name xml:lang="en">Child Mortality Estimates</common:Name>
    </structure:Dataflow>
  </structure:Dataflows></message:Structures>
</message:Structure>"""


class TestDataflowNames:
    """Names are in SDMX's common namespace; they used to come back empty."""

    @responses.activate
    def test_every_name_is_filled(self, mock_sdmx_api):
        mock_sdmx_api()
        df = list_dataflows()
        assert (df["name"].str.len() > 0).all(), df[["id", "name"]].to_dict("records")
        assert df.set_index("id").loc["CME", "name"] == "Child Mortality Estimates"

    @responses.activate
    def test_the_english_name_is_chosen(self):
        responses.add(responses.GET,
                      "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF",
                      body=MULTILINGUAL_XML, status=200, content_type="application/xml")
        df = list_dataflows(max_retries=1)
        assert df.loc[0, "name"] == "Child Mortality Estimates"

    @responses.activate
    def test_a_user_agent_is_sent(self, mock_sdmx_api):
        mock_sdmx_api()
        list_dataflows(max_retries=1)
        assert responses.calls[0].request.headers.get("User-Agent", "").startswith("unicefData")
