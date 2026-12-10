"""
Configuration for UNICEF SDMX API
==================================

Dataflow definitions, indicator mappings, and API endpoint configurations.

This module provides both:
1. Hardcoded fallback indicator/dataflow definitions
2. Support for loading from shared config/indicators.yaml

The shared YAML config is the source of truth - hardcoded values are fallbacks.
"""

from typing import Dict, List, Optional
import os


# ============================================================================
# API Configuration
# ============================================================================

UNICEF_API_BASE_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
UNICEF_AGENCY = "UNICEF"
DEFAULT_VERSION = "1.0"


# ============================================================================
# Shared Config Loading
# ============================================================================

def _try_load_shared_config():
    """Try to load indicators from shared YAML config file.
    
    Returns:
        Tuple of (indicators_dict, dataflows_dict) or (None, None) if not found
    """
    try:
        from unicefdata.config_loader import load_indicators, load_dataflows
        return load_indicators(), load_dataflows()
    except (ImportError, FileNotFoundError):
        return None, None


# ============================================================================
# UNICEF Dataflows
# ============================================================================
# REMOVED: Hardcoded UNICEF_DATAFLOWS dictionary
# All dataflow information now loaded from:
# - _unicefdata_indicators_metadata.yaml (comprehensive indicators metadata)
# - _dataflow_fallback_sequences.yaml (prefix-based fallback sequences)
#
# This ensures all platforms (Stata, Python, R) use identical canonical metadata.


# ============================================================================
# Common Indicators (SDG-related)
# ============================================================================
# REMOVED: Hardcoded COMMON_INDICATORS dictionary
# All indicator metadata now loaded from:
# - _unicefdata_indicators_metadata.yaml (733 indicators with full metadata)
#
# To access indicator metadata, use UNICEFSDMXClient._indicators_metadata
# loaded at client initialization from canonical YAML source.


# ============================================================================
# Helper Functions
# ============================================================================

# REMOVED: get_dataflow_for_indicator() function
# Dataflow resolution now handled by UNICEFSDMXClient._get_fallback_dataflows()
# which uses direct O(1) lookup from _indicators_metadata dictionary.
#
# For backward compatibility with external code that may import this function,
# use the sdmx_client instead:
#   from unicefdata.sdmx_client import UNICEFSDMXClient
#   client = UNICEFSDMXClient()
#   dataflows = client._get_fallback_dataflows(indicator_code, 'GLOBAL_DATAFLOW')


# REMOVED: get_indicator_metadata() function
# Indicator metadata now accessed via UNICEFSDMXClient._indicators_metadata
#
# For backward compatibility:
#   from unicefdata.sdmx_client import UNICEFSDMXClient
#   client = UNICEFSDMXClient()
#   metadata = client._indicators_metadata.get(indicator_code)


# REMOVED: list_indicators_by_sdg() function
# SDG filtering now available via comprehensive metadata:
#   client._indicators_metadata with sdg_target field


# REMOVED: list_indicators_by_dataflow() function
# Dataflow filtering now available via comprehensive metadata:
#   [code for code, meta in client._indicators_metadata.items() if meta.get('dataflow') == dataflow]


# REMOVED: get_all_sdg_targets() function
# SDG target enumeration now available via comprehensive metadata:
#   sorted(set(meta.get('sdg_target') for meta in client._indicators_metadata.values() if meta.get('sdg_target')))


# ============================================================================
# Dynamic Config Loading (with fallback to hardcoded values)
# ============================================================================

# REMOVED: get_indicators() function
# Indicator definitions now loaded via UNICEFSDMXClient._load_indicators_metadata()
# All 733 indicators available from canonical YAML at client initialization.


# REMOVED: get_dataflows() function
# Dataflow information now embedded in indicators metadata.
# Access via: client._indicators_metadata[code]['dataflow']


def get_indicator_codes(dataflow: Optional[str] = None) -> List[str]:
    """List the indicator codes in the shipped metadata, optionally by dataflow.

    Reads the indicator metadata shipped with the package
    (``_unicefdata_indicators_metadata.yaml``, loaded at import as
    ``INDICATORS_METADATA``), so it works offline.

    Args:
        dataflow: Keep only codes whose metadata lists this dataflow
            (case-insensitive), e.g. ``'CME'``. An indicator can be in several
            dataflows, and tier-2 indicators list none, so they never match a
            dataflow. ``None`` (the default) returns every code.

    Returns:
        Sorted list of indicator codes.

    Unlike ``list_indicators(dataflow=...)``, which keeps each code under the
    one dataflow a data request would query, this keeps a code under every
    dataflow its metadata lists.

    Before 3.0.1 the function also took ``category``, ``sdg_goal`` and
    ``use_shared_config``; it read a source removed in January 2026 and raised
    ``NameError`` on every call (#256). The shipped metadata has no category or
    SDG fields, so those arguments were dropped.

    Example:
        >>> get_indicator_codes(dataflow='CME')[:2]
        ['CME_ARR_10T19', 'CME_ARR_SBR']
    """
    # importlib, not `import unicefdata.unicefdata`: the package exports a
    # function of that name, which shadows the module. Imported here to avoid
    # a circular import at package load.
    import importlib

    module = importlib.import_module('unicefdata.unicefdata')
    metadata = module.INDICATORS_METADATA or module._load_indicators_metadata()

    if dataflow is None:
        return sorted(metadata)

    wanted = dataflow.upper()
    return sorted(
        code for code, info in metadata.items()
        if any(str(df).upper() == wanted for df in (info.get('dataflows') or []))
    )
