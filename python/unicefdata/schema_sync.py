"""
schema_sync.py - Sync dataflow schemas from SDMX API
=====================================================

Fetches the Data Structure Definition (DSD) for each UNICEF dataflow
and saves the dimensions and attributes to metadata/dataflow_schemas.yaml

This provides:
- Documentation of expected columns for each dataflow
- Validation reference for outputs
- Consistency between Python and R packages

Usage:
    from unicefdata.schema_sync import sync_dataflow_schemas
    sync_dataflow_schemas()
"""

import os
import re
import yaml
import requests
import platform
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from typing import Dict, List, Optional, Any
import logging
import time

logger = logging.getLogger(__name__)

# Dataflow ids already reported as 404 this process — warn once, then demote
# repeats to debug. Under burst load the fallback walk re-hits the same missing
# dataflows many times; without this the logs fill with duplicate 404 warnings
# (issue #91). Reset via clear_cache() / process restart.
_WARNED_404_DATAFLOWS = set()


def _warn_dataflow_404(dataflow_id: str) -> None:
    """Warn once per dataflow id that 404s; repeats go to debug (issue #91)."""
    if dataflow_id in _WARNED_404_DATAFLOWS:
        logger.debug(f"Dataflow {dataflow_id} not found (404) [repeat]")
    else:
        _WARNED_404_DATAFLOWS.add(dataflow_id)
        logger.warning(f"Dataflow {dataflow_id} not found (404)")


def clear_404_cache() -> None:
    """Reset the per-process 404-warning dedupe set (issue #91).

    Wired into ``unicefdata.clear_cache()`` so the next 404 for a previously-seen
    dataflow warns afresh.
    """
    _WARNED_404_DATAFLOWS.clear()


def _build_user_agent() -> str:
    """Build User-Agent string inline to avoid circular imports."""
    try:
        from unicefdata import __version__
    except ImportError:
        __version__ = "unknown"
    py_ver = platform.python_version()
    system = platform.system()
    return f"unicefData-Python/{__version__} (Python/{py_ver}; {system}) (+https://github.com/unicef-drp/unicefData)"

# SDMX namespaces
SDMX_NS = {
    'str': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure',
    'mes': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message',
    'com': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common',
}

# Base paths
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PACKAGE_DIR = os.path.dirname(SCRIPT_DIR)
# Metadata directory within the python package structure
METADATA_DIR = os.path.join(PACKAGE_DIR, 'metadata', 'current')


def default_sync_dir() -> str:
    """Where sync_dataflow_schemas() writes when no output_dir is given.

    In a source checkout, root ``metadata/current/``: the one live tree (D7,
    #234), whose ``dataflows/`` and ``dataflow_index.yaml`` the packages' trees
    are frozen from (``scripts/freeze_metadata.py``). Otherwise METADATA_DIR,
    as before. Readers (load_dataflow_schema) keep METADATA_DIR.
    """
    root_live = os.path.join(os.path.dirname(PACKAGE_DIR), 'metadata', 'current')
    return root_live if os.path.isdir(root_live) else METADATA_DIR


def get_dataflow_list(max_retries: int = 3) -> List[Dict[str, str]]:
    """Get list of all UNICEF dataflows."""
    url = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF?references=none&detail=full"
    
    for attempt in range(max_retries):
        try:
            response = requests.get(url, timeout=60, headers={'User-Agent': _build_user_agent()})
            response.raise_for_status()
            
            root = ET.fromstring(response.content)
            dataflows = []
            
            for df in root.findall('.//str:Dataflow', SDMX_NS):
                name_elem = df.find('.//com:Name', SDMX_NS)
                dataflows.append({
                    'id': df.get('id'),
                    'name': name_elem.text if name_elem is not None else '',
                    'version': df.get('version', '1.0'),
                    'agency': df.get('agencyID', 'UNICEF'),
                })
            
            return dataflows
            
        except Exception as e:
            logger.warning(f"Attempt {attempt + 1}/{max_retries} failed: {e}")
            if attempt < max_retries - 1:
                time.sleep(2 ** attempt)
            else:
                raise
    
    return []


def get_dataflow_schema(dataflow_id: str, version: str = '1.0', max_retries: int = 3) -> Optional[Dict[str, Any]]:
    """
    Fetch the Data Structure Definition (DSD) for a dataflow.
    
    Returns dict with dimensions, attributes, and time_dimension.
    """
    url = f"https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF/{dataflow_id}/{version}?references=all"
    
    for attempt in range(max_retries):
        try:
            response = requests.get(url, timeout=120, headers={'User-Agent': _build_user_agent()})
            
            if response.status_code == 404:
                _warn_dataflow_404(dataflow_id)
                return None
                
            response.raise_for_status()
            root = ET.fromstring(response.content)
            
            # Extract dimensions (only those with id attribute - filters out internal codelist refs)
            dimensions = []
            for dim in root.findall('.//str:Dimension', SDMX_NS):
                dim_id = dim.get('id')
                position = dim.get('position')
                
                # Skip dimensions without id (these are internal codelist references)
                if not dim_id:
                    continue
                
                # Get codelist reference
                codelist_ref = dim.find('.//str:Enumeration/Ref', SDMX_NS)
                codelist = codelist_ref.get('id') if codelist_ref is not None else None
                
                dimensions.append({
                    'id': dim_id,
                    'position': int(position) if position else None,
                    'codelist': codelist,
                })
            
            # Sort by position
            dimensions.sort(key=lambda x: x['position'] or 999)
            
            # Extract time dimension
            time_dim = root.find('.//str:TimeDimension', SDMX_NS)
            time_dimension = time_dim.get('id') if time_dim is not None else 'TIME_PERIOD'
            
            # Extract attributes
            attributes = []
            for attr in root.findall('.//str:Attribute', SDMX_NS):
                attr_id = attr.get('id')
                
                # Get codelist reference if any
                codelist_ref = attr.find('.//str:Enumeration/Ref', SDMX_NS)
                codelist = codelist_ref.get('id') if codelist_ref is not None else None
                
                attributes.append({
                    'id': attr_id,
                    'codelist': codelist,
                })
            
            # Extract primary measure (OBS_VALUE). Look under MeasureList only:
            # observation-level attributes also carry a <str:PrimaryMeasure>
            # (inside AttributeRelationship, a reference with no id), and those
            # come first in the document, so './/str:PrimaryMeasure' found one
            # of them and wrote primary_measure: null.
            primary_measure = root.find('.//str:MeasureList/str:PrimaryMeasure', SDMX_NS)
            obs_value_id = (primary_measure.get('id') if primary_measure is not None else None) or 'OBS_VALUE'
            
            return {
                'dimensions': dimensions,
                'time_dimension': time_dimension,
                'primary_measure': obs_value_id,
                'attributes': attributes,
            }
            
        except requests.exceptions.HTTPError as e:
            if e.response.status_code == 404:
                return None
            logger.warning(f"Attempt {attempt + 1}/{max_retries} for {dataflow_id} failed: {e}")
            if attempt < max_retries - 1:
                time.sleep(2 ** attempt)
            else:
                logger.error(f"Failed to fetch schema for {dataflow_id}: {e}")
                return None
                
        except Exception as e:
            logger.warning(f"Attempt {attempt + 1}/{max_retries} for {dataflow_id} failed: {e}")
            if attempt < max_retries - 1:
                time.sleep(2 ** attempt)
            else:
                logger.error(f"Failed to fetch schema for {dataflow_id}: {e}")
                return None
    
    return None


# Sample-value rules, identical in R (r/R/schema_sync.R, .summarise_sample_csv).
# tests/fixtures/api_responses/sample_data_parity.{csv,expected.yaml} pins
# both languages to the same output.
SAMPLE_EXHAUSTIVE_COLS = ['INDICATOR', 'SEX', 'AGE', 'WEALTH_QUINTILE', 'RESIDENCE',
                          'MATERNAL_EDU_LVL', 'UNIT_MEASURE']
SAMPLE_NUMERIC_COLS = ['OBS_VALUE', 'LOWER_BOUND', 'UPPER_BOUND', 'WGTD_SAMPL_SIZE',
                       'STD_ERR', 'TIME_PERIOD']
SAMPLE_TOP_N = 10
SAMPLE_START_PERIOD = '2020'
_SAMPLE_MISSING = {'', '..', 'nan', 'na'}
_SAMPLE_NUMBER = re.compile(r'[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?')


def summarise_sample(
    text: str,
    max_rows: int = 10000,
    exhaustive_cols: Optional[List[str]] = None,
    categorical_cols: Optional[List[str]] = None,
    start_period: Optional[str] = None,
) -> Dict[str, Any]:
    """Summarise an SDMX CSV sample and say how it was drawn. Pure; no network.

    Returns ``{'sample': ..., 'columns': ...}``. ``columns`` is the
    per-column summary of :func:`summarise_sample_csv`. ``sample`` records
    how the values were drawn, written to each schema file as ``sample:``:
    ``start_period`` (only when the request set one), ``max_rows``,
    ``rows_read``, ``truncated`` (a data record after ``max_rows`` was left
    unread) and ``top_n``.
    """
    columns, rows_read, truncated = _summarise_sample_rows(
        text, max_rows, exhaustive_cols, categorical_cols, start_period)
    sample: Dict[str, Any] = {}
    if start_period is not None:
        sample['start_period'] = str(start_period)
    sample.update({'max_rows': max_rows, 'rows_read': rows_read,
                   'truncated': truncated, 'top_n': SAMPLE_TOP_N})
    return {'sample': sample, 'columns': columns}


def summarise_sample_csv(
    text: str,
    max_rows: int = 10000,
    exhaustive_cols: Optional[List[str]] = None,
    categorical_cols: Optional[List[str]] = None,
    start_period: Optional[str] = None,
) -> Dict[str, Dict[str, Any]]:
    """Summarise each column of an SDMX CSV sample. Pure; no network.

    The rules, the same in R so both write the same schema files:

    1. Read at most ``max_rows`` data records, every value as text. Blank
       lines are skipped and do not count. The sample is complete when no
       data record is left after ``max_rows`` and ``start_period`` is None
       (the request was not cut by period).
    2. A value is missing when, stripped and lower-cased, it is '', '..',
       'nan' or 'na'. ``total_count`` counts the distinct remaining strings.
    3. Categorical when the column is in ``categorical_cols`` (the caller
       passes the dimensions and attributes that have a codelist) or in
       ``exhaustive_cols``. Otherwise numerical when the column is in
       SAMPLE_NUMERIC_COLS and some value is a number, or when every value is
       a number. A number matches ``[+-]digits[.digits][e[+-]digits]``.
    4. Numerical: ``min`` and ``max`` of the values that are numbers.
    5. Categorical: an exhaustive column lists every value, in codepoint
       order. Any other lists the 10 most frequent, ties broken by value in
       codepoint order.
    6. ``is_exhaustive`` is true only when the sample is complete and, for a
       column that is not exhaustive, there are 10 or fewer values (#305).
    """
    return _summarise_sample_rows(
        text, max_rows, exhaustive_cols, categorical_cols, start_period)[0]


def _summarise_sample_rows(text, max_rows, exhaustive_cols, categorical_cols,
                           start_period):
    """summarise_sample_csv's rules; also returns rows read and truncation."""
    import csv
    from io import StringIO
    from itertools import islice

    exhaustive = set(SAMPLE_EXHAUSTIVE_COLS if exhaustive_cols is None else exhaustive_cols)
    categorical = set(categorical_cols or []) | exhaustive

    reader = csv.reader(StringIO(text))
    header = next(reader, None)
    if not header:
        return {}, 0, False
    columns: Dict[str, List[str]] = {col: [] for col in header}
    records = (r for r in reader if r)
    rows_read = 0
    for row in islice(records, max_rows):
        rows_read += 1
        for col, val in zip(header, row):
            if val is not None and val.strip().lower() not in _SAMPLE_MISSING:
                columns[col].append(val)
    truncated = next(records, None) is not None
    complete = not truncated and start_period is None

    result: Dict[str, Dict[str, Any]] = {}
    for col in header:
        vals = columns[col]
        counts: Dict[str, int] = {}
        for v in vals:
            counts[v] = counts.get(v, 0) + 1
        total = len(counts)

        numbers = [float(v) for v in counts if _SAMPLE_NUMBER.fullmatch(v.strip())]
        is_numeric = False
        if col not in categorical and numbers:
            is_numeric = col in SAMPLE_NUMERIC_COLS or len(numbers) == total

        if is_numeric:
            result[col] = {'type': 'numerical', 'min': min(numbers), 'max': max(numbers),
                           'total_count': total}
        elif col in exhaustive:
            result[col] = {'type': 'categorical', 'values': sorted(counts),
                           'total_count': total, 'is_exhaustive': complete}
        else:
            top = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:SAMPLE_TOP_N]
            result[col] = {'type': 'categorical', 'values': [v for v, _ in top],
                           'total_count': total,
                           'is_exhaustive': complete and total <= SAMPLE_TOP_N}
    return result, rows_read, truncated


def get_sample_data(
    dataflow_id: str,
    max_rows: int = 10000,
    max_retries: int = 3,
    exhaustive_cols: Optional[List[str]] = None,
    categorical_cols: Optional[List[str]] = None,
) -> Optional[Dict[str, Any]]:
    """
    Fetch sample data from a dataflow and summarise its columns.

    The request asks for data from SAMPLE_START_PERIOD onwards, so no
    ``is_exhaustive`` it returns is true (#305).

    Args:
        dataflow_id: Dataflow ID (e.g., 'CME')
        max_rows: Maximum data records to read
        max_retries: Number of retries
        exhaustive_cols: Columns to list ALL sampled values for, instead of
                        the top 10 (default SAMPLE_EXHAUSTIVE_COLS)
        categorical_cols: Columns that are always categorical, normally the
                        dimensions and attributes with a codelist

    Returns:
        ``{'sample': ..., 'columns': ...}`` (see summarise_sample), or None
        when the request fails.
    """
    url = (f"https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,{dataflow_id},1.0/"
           f"?format=csv&startPeriod={SAMPLE_START_PERIOD}")

    for attempt in range(max_retries):
        try:
            response = requests.get(url, timeout=180, headers={'User-Agent': _build_user_agent()})

            if response.status_code == 404:
                return None

            response.raise_for_status()
            response.encoding = 'utf-8'
            return summarise_sample(response.text, max_rows, exhaustive_cols,
                                    categorical_cols, start_period=SAMPLE_START_PERIOD)

        except Exception as e:
            logger.warning(f"Attempt {attempt + 1}/{max_retries} for sample data {dataflow_id}: {e}")
            if attempt < max_retries - 1:
                time.sleep(2 ** attempt)
            else:
                logger.error(f"Failed to fetch sample data for {dataflow_id}: {e}")
                return None


def sync_dataflow_schemas(
    output_dir: Optional[str] = None,
    verbose: bool = True,
    dataflows: Optional[List[str]] = None,
    include_sample_values: bool = True,
) -> Dict[str, Any]:
    """
    Sync dataflow schemas from SDMX API to individual YAML files.
    
    Args:
        output_dir: Directory to save schemas (default: default_sync_dir(),
            root metadata/current/ in a source checkout)
        verbose: Print progress messages
        dataflows: List of specific dataflow IDs to sync (default: all)
        include_sample_values: Fetch sample data and include top 10 most frequent values per column
    
    Returns:
        Dict with sync results
    
    Output structure:
        metadata/current/
          dataflows/
            CME.yaml
            NUTRITION.yaml
            ...
          dataflow_index.yaml
    """
    if output_dir is None:
        output_dir = default_sync_dir()

    # Create dataflows subdirectory
    dataflows_dir = os.path.join(output_dir, 'dataflows')
    os.makedirs(dataflows_dir, exist_ok=True)
    
    # Get list of dataflows
    if verbose:
        print("Fetching dataflow list...")
    
    all_dataflows = get_dataflow_list()
    
    if dataflows:
        # Filter to requested dataflows
        all_dataflows = [df for df in all_dataflows if df['id'] in dataflows]
    
    if verbose:
        print(f"Found {len(all_dataflows)} dataflows to process")
    
    # Fetch schema for each dataflow
    index_entries = []
    success_count = 0
    fail_count = 0
    
    for i, df in enumerate(all_dataflows):
        df_id = df['id']
        df_version = df.get('version', '1.0')
        
        if verbose:
            print(f"  [{i+1}/{len(all_dataflows)}] Fetching schema for {df_id}...", end=' ')
        
        schema = get_dataflow_schema(df_id, df_version)
        
        if schema:
            schema_entry = {
                'id': df_id,
                'name': df['name'],
                'version': df_version,
                'agency': df.get('agency', 'UNICEF'),
                'synced_at': datetime.now(timezone.utc).isoformat(),
                'dimensions': schema['dimensions'],
                'time_dimension': schema['time_dimension'],
                'primary_measure': schema['primary_measure'],
                'attributes': schema['attributes'],
            }
            
            # Fetch sample values if requested
            if include_sample_values:
                if verbose:
                    print("fetching samples...", end=' ')
                coded = [c['id'] for c in schema['dimensions'] + schema['attributes']
                         if c.get('codelist')]
                sample = get_sample_data(df_id, categorical_cols=coded)
                sample_data = sample['columns'] if sample else None
                if sample_data:
                    # Add sample info to each dimension
                    for dim in schema_entry['dimensions']:
                        dim_id = dim['id']
                        if dim_id in sample_data:
                            info = sample_data[dim_id]
                            if info['type'] == 'numerical':
                                dim['values_min'] = info['min']
                                dim['values_max'] = info['max']
                            else:
                                dim['values'] = info['values']
                                dim['is_exhaustive'] = info['is_exhaustive']
                            dim['total_values_count'] = info['total_count']
                    
                    # Add sample info to each attribute
                    for attr in schema_entry['attributes']:
                        attr_id = attr['id']
                        if attr_id in sample_data:
                            info = sample_data[attr_id]
                            if info['type'] == 'numerical':
                                attr['values_min'] = info['min']
                                attr['values_max'] = info['max']
                            else:
                                attr['values'] = info['values']
                                attr['is_exhaustive'] = info['is_exhaustive']
                            attr['total_values_count'] = info['total_count']
                    
                    # Add sample info to primary measure
                    pm_id = schema_entry['primary_measure']
                    if pm_id in sample_data:
                        schema_entry['primary_measure_summary'] = sample_data[pm_id]
                        
                    # Add sample info to time dimension
                    time_id = schema_entry['time_dimension']
                    if time_id in sample_data:
                        schema_entry['time_dimension_summary'] = sample_data[time_id]

                    # How the values above were drawn (#305)
                    schema_entry['sample'] = sample['sample']
            
            # Save individual dataflow schema
            df_path = os.path.join(dataflows_dir, f'{df_id}.yaml')
            with open(df_path, 'w', encoding='utf-8') as f:
                yaml.dump(schema_entry, f, default_flow_style=False, allow_unicode=True, sort_keys=False)
            
            # Add to index
            index_entries.append({
                'id': df_id,
                'name': df['name'],
                'version': df_version,
                'dimensions_count': len(schema['dimensions']),
                'attributes_count': len(schema['attributes']),
            })
            
            success_count += 1
            if verbose:
                print(f"OK ({len(schema['dimensions'])} dims, {len(schema['attributes'])} attrs)")
        else:
            fail_count += 1
            if verbose:
                print("FAILED")
        
        # Small delay to avoid rate limiting
        time.sleep(0.2)
    
    # Save index file
    index = {
        'metadata_version': '1.0',
        'synced_at': datetime.now(timezone.utc).isoformat(),
        'source': 'SDMX API Data Structure Definitions',
        'agency': 'UNICEF',
        'total_dataflows': len(index_entries),
        'dataflows': index_entries,
    }
    
    index_path = os.path.join(output_dir, 'dataflow_index.yaml')
    with open(index_path, 'w', encoding='utf-8') as f:
        yaml.dump(index, f, default_flow_style=False, allow_unicode=True, sort_keys=False)
    
    if verbose:
        print(f"\nSaved {success_count} schemas to {dataflows_dir}/")
        print(f"Index saved to {index_path}")
        if fail_count > 0:
            print(f"  ({fail_count} dataflows failed)")
    
    return {
        'success': success_count,
        'failed': fail_count,
        'output_dir': dataflows_dir,
        'index_path': index_path,
    }


def load_dataflow_schema(dataflow_id: str, metadata_dir: Optional[str] = None) -> Optional[Dict[str, Any]]:
    """
    Load schema for a specific dataflow from the cached YAML file.
    
    Args:
        dataflow_id: Dataflow ID (e.g., 'CME', 'NUTRITION')
        metadata_dir: Directory containing dataflows/ subdirectory
    
    Returns:
        Schema dict or None if not found
    """
    if metadata_dir is None:
        metadata_dir = METADATA_DIR
    
    # Look for individual dataflow file
    schema_path = os.path.join(metadata_dir, 'dataflows', f'{dataflow_id}.yaml')
    
    if not os.path.exists(schema_path):
        return None
    
    with open(schema_path, 'r', encoding='utf-8') as f:
        return yaml.safe_load(f)


def get_expected_columns(dataflow_id: str, metadata_dir: Optional[str] = None) -> List[str]:
    """
    Get list of expected column names for a dataflow.
    
    Args:
        dataflow_id: Dataflow ID (e.g., 'CME', 'NUTRITION')
        metadata_dir: Directory containing dataflow_schemas.yaml
    
    Returns:
        List of column names (dimensions + time + attributes)
    """
    schema = load_dataflow_schema(dataflow_id, metadata_dir)
    
    if not schema:
        return []
    
    columns = []
    
    # Add dimensions
    for dim in schema.get('dimensions', []):
        columns.append(dim['id'])
    
    # Add time dimension
    time_dim = schema.get('time_dimension', 'TIME_PERIOD')
    if time_dim not in columns:
        columns.append(time_dim)
    
    # Add primary measure
    primary = schema.get('primary_measure') or 'OBS_VALUE'
    columns.append(primary)
    
    # Add attributes
    for attr in schema.get('attributes', []):
        columns.append(attr['id'])
    
    return columns


if __name__ == '__main__':
    # Run sync when executed directly
    import sys
    
    # Check for specific dataflows argument
    dataflows = None
    if len(sys.argv) > 1:
        dataflows = sys.argv[1:]
        print(f"Syncing specific dataflows: {dataflows}")
    
    result = sync_dataflow_schemas(dataflows=dataflows)
    print(f"\nDone! {result['success']} schemas synced.")
