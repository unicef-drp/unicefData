"""
unicefdata: Python library for downloading UNICEF indicators via SDMX API

This library provides a simplified interface for fetching child welfare and development
indicators from UNICEF's SDMX data repository.
"""

__version__ = "3.1.0"

def _build_user_agent() -> str:
    """Build a User-Agent string including package version and Python runtime."""
    import platform
    py_ver = platform.python_version()
    system = platform.system()
    return f"unicefData-Python/{__version__} (Python/{py_ver}; {system}) (+https://github.com/unicef-drp/unicefData)"

__author__ = "Joao Pedro Azevedo"
__email__ = "jpazevedo@unicef.org"
__url__ = "https://jpazvd.github.io/"

from unicefdata.unicefdata import unicefData, unicefdata, parse_year, clear_cache, describe_indicator
from unicefdata.indicator_card import (
    get_indicator_card,
    card_export,
    card_to_yaml,
    card_to_json,
    format_indicator_card,
    info,
)
from unicefdata.rdm_record import rdm_record
from unicefdata.rdm_client import sync_rdm_metadata
from unicefdata.crm_client import sync_country_aggregates
from unicefdata.aggregates import (
    country_aggregates,
    aggregate_members,
    list_aggregates,
)
from unicefdata.sdmx import get_sdmx
from unicefdata.flows import list_dataflows, dataflow_schema, print_dataflow_schema
from unicefdata.dimensions import dimensions_for, codelist_value_label
from unicefdata.indicator_registry import (
    get_dataflow_for_indicator,  # deprecated alias (#A2) — use fallback_dataflow_for_indicator
    fallback_dataflow_for_indicator,
    primary_dataflow,
    get_indicator_info,
    list_indicators,
    search_indicators,
    list_categories,
)
from unicefdata.utils import (
    validate_country_codes,
    load_country_codes,
    clean_dataframe,
)
from unicefdata.sdmx_client import (
    UNICEFSDMXClient,
    SDMXError,
    SDMXBadRequestError,
    SDMXForbiddenError,
    SDMXNotFoundError,
    SDMXServerError,
    SDMXTimeoutError,
    InvalidRequestError,
    DefaultsAppliedWarning,
)
# Note: COMMON_INDICATORS and UNICEF_DATAFLOWS removed
# Use UNICEFSDMXClient._indicators_metadata instead
from unicefdata.metadata import (
    list_vintages,
    compare_vintages,
    sync_metadata,
)

__all__ = [
    # Primary functions
    "unicefData",
    "unicefdata",  # lowercase alias for Stata compatibility
    "parse_year",  # year parameter parser
    "clear_cache",  # unified cache clearing
    "get_sdmx",
    # Discovery functions
    "list_dataflows",
    "dataflow_schema",
    "print_dataflow_schema",
    "list_indicators",
    "search_indicators",
    "list_categories",
    "dimensions_for",
    "codelist_value_label",
    "describe_indicator",  # full RDM reference record (offline)
    "rdm_record",  # raw RDM API record, live (export path A)
    # Indicator card (one accessor, many renderers)
    "get_indicator_card",
    "info",
    "format_indicator_card",
    "card_export",   # YAML or JSON, format inferred from the extension
    "card_to_yaml",
    "card_to_json",
    # Utility functions
    "get_dataflow_for_indicator",  # deprecated alias (#A2)
    "fallback_dataflow_for_indicator",
    "primary_dataflow",
    "get_indicator_info",
    "validate_country_codes",
    "load_country_codes",
    "clean_dataframe",
    # Classes
    "UNICEFSDMXClient",
    # Exceptions
    "SDMXError",
    "SDMXBadRequestError",
    "SDMXForbiddenError",
    "SDMXNotFoundError",
    "InvalidRequestError",
    "DefaultsAppliedWarning",  # the defaults note (warnings category)
    "SDMXServerError",
    "SDMXTimeoutError",
    # Metadata
    "list_vintages",
    "compare_vintages",
    "sync_metadata",
    "sync_rdm_metadata",  # RDM reference-store refresh (the sync(rdm) twin)
    "sync_country_aggregates",  # Country-and-Region-Metadata store refresh
    # Country aggregates (offline, from the shipped store)
    "country_aggregates",
    "aggregate_members",
    "list_aggregates",
]
