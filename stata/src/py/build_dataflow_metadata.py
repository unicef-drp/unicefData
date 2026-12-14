#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Build consolidated dataflow metadata from UNICEF SDMX API

Queries /data/ endpoint with serieskeysonly for each dataflow to extract
actual dimension values in use, then generates _unicefdata_dataflow_metadata.yaml

Usage:
    python build_dataflow_metadata.py --outdir <path> [--verbose] [--agency UNICEF]
    
Example:
    python build_dataflow_metadata.py --outdir "<PLUS>/_/" --verbose
    (<PLUS> is the Stata PLUS folder; `sysdir` in Stata shows it)

Author: João Pedro Azevedo (UNICEF)
Date: January 2026
License: MIT
"""

import argparse
import sys
import io
import os
from datetime import datetime, timezone
from collections import defaultdict
import xml.etree.ElementTree as ET
import urllib.request
import urllib.error
import time
import socket

# Set UTF-8 encoding for stdout (safe for GitHub Actions)
try:
    if hasattr(sys.stdout, 'buffer') and sys.stdout.encoding != 'utf-8':
        sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')
except Exception:
    pass  # Continue with default encoding

# Configuration
MAX_RETRIES = 3
RETRY_DELAY = 2.0  # seconds
REQUEST_DELAY = 0.5  # seconds between requests (rate limiting)
MAX_CONSECUTIVE_FAILURES = 5  # Fail fast if too many consecutive errors
MAX_RETRY_AFTER = 60.0  # seconds: the longest Retry-After a 429 is allowed to ask for
# Seconds a run may spend waiting on 429s in all. The workflow step's 15
# minutes cover its three attempts, so a server that keeps refusing must end
# the run with its list of failed dataflows, not have the step killed before
# the YAML is written. Reset by build_consolidated_metadata.
MAX_RATE_LIMIT_WAIT = 120.0
_rate_limit_waited = 0.0
_rate_limit_spent = False  # a 429 was raised because the budget could not cover its wait
# The version every package requests when none is given: sdmx_client.py and
# unicef_core.R default to it, and unicefdata.ado asks for it. When the
# dataflow list names another version and that version has no data, the
# generator reads this one instead (#492).
DEFAULT_DATAFLOW_VERSION = '1.0'


def yaml_escape(value):
    """Escape a string for safe inclusion in YAML"""
    if value is None:
        return ''
    s = str(value)
    # If contains problematic characters, use double-quoted style
    if any(c in s for c in ["'", '"', ':', '#', '\n', '\r', '[', ']', '{', '}', '&', '*', '!', '|', '>', '%', '@', '`']):
        # Escape backslashes and double quotes
        s = s.replace('\\', '\\\\').replace('"', '\\"')
        return f'"{s}"'
    # Otherwise use single-quoted style
    return f"'{s}'"


def _retry_after_seconds(error, attempt):
    """How long to wait after an HTTP 429: the server's Retry-After when it
    gives a number of seconds (capped at MAX_RETRY_AFTER), else the same
    backoff as a connection failure."""
    try:
        seconds = float((error.headers or {}).get("Retry-After"))
    except (TypeError, ValueError):
        seconds = float("nan")  # absent, or an HTTP date
    if seconds != seconds or seconds == float("inf"):
        return RETRY_DELAY * (attempt + 1)
    return min(max(seconds, 0.0), MAX_RETRY_AFTER)


def fetch_url_with_retry(url, timeout=60, max_retries=MAX_RETRIES, verbose=False):
    """Fetch URL with retry logic for transient failures.

    Connection failures and HTTP 429 (too many requests) are retried, up to
    max_retries attempts in all; any other HTTP error is raised at once. A 429
    still refused on the last attempt, or whose wait would take the run past
    MAX_RATE_LIMIT_WAIT, is raised as it is (#199)."""
    global _rate_limit_waited, _rate_limit_spent
    last_error = None
    for attempt in range(max_retries):
        try:
            req = urllib.request.Request(
                url,
                headers={'Accept-Language': 'en', 'User-Agent': 'unicefData/metadata-sync'}
            )
            with urllib.request.urlopen(req, timeout=timeout) as response:
                return response.read()
        except urllib.error.HTTPError as e:
            # Other HTTP errors (404, 5xx) are answers, not retried. A 429 asks
            # the client to slow down: wait and try again (#199).
            if e.code != 429 or attempt >= max_retries - 1:
                raise
            wait = _retry_after_seconds(e, attempt)
            if _rate_limit_waited + wait > MAX_RATE_LIMIT_WAIT:
                _rate_limit_spent = True
                raise
            _rate_limit_waited += wait
            if verbose:
                print(f"    [!] Attempt {attempt + 1}/{max_retries}: HTTP 429, waiting {wait:g} s")
            time.sleep(wait)
        except (urllib.error.URLError, socket.timeout, ConnectionError) as e:
            last_error = e
            if verbose:
                print(f"    [!] Attempt {attempt + 1}/{max_retries} failed: {e}")
            if attempt < max_retries - 1:
                time.sleep(RETRY_DELAY * (attempt + 1))  # Exponential backoff
    raise last_error


def _parse_dataflows(xml_data):
    """[{id, name, version}] for every Dataflow in an SDMX structure message:
    the dataflow list, or the definition of one dataflow version."""
    root = ET.fromstring(xml_data)
    dataflows = []
    ns = {
        'str': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure',
        'com': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common',
        'xml': 'http://www.w3.org/XML/1998/namespace'
    }
    for df in root.findall('.//str:Dataflow', ns):
        df_id = df.get('id')
        df_version = df.get('version', '1.0')

        # Try to find English name, fallback to any name
        name_elem = df.find('.//com:Name[@xml:lang="en"]', ns)
        if name_elem is None:
            name_elem = df.find('.//com:Name', ns)
        df_name = name_elem.text if name_elem is not None else df_id

        dataflows.append({
            'id': df_id,
            'name': df_name,
            'version': df_version
        })
    return dataflows


def fetch_dataflow_list(agency="UNICEF", verbose=False):
    """Fetch list of all dataflows from SDMX API"""
    url = f"https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/{agency}?references=none&detail=full"
    
    if verbose:
        print(f"Fetching dataflow list from: {url}")
    
    try:
        xml_data = fetch_url_with_retry(url, timeout=30, verbose=verbose)
        dataflows = _parse_dataflows(xml_data)
        
        if verbose:
            print(f"Found {len(dataflows)} dataflows")
        
        return dataflows
    
    except Exception as e:
        print(f"Error fetching dataflow list: {e}", file=sys.stderr)
        return []

def fetch_dataflow_name(dataflow_id, version, agency="UNICEF", verbose=False):
    """The name of one version of a dataflow, from its definition, or None when
    the definition cannot be read. The dataflow list gives each dataflow's name
    at the listed version only, and a version-1.0 fallback (#492) needs 1.0's:
    UNICEF_REGIONS_CLASSIFICATION is "UNICEF Regions classification 2027" at
    2.0 and "UNICEF Regions classification" at 1.0."""
    url = f"https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/{agency}/{dataflow_id}/{version}?references=none&detail=full"
    try:
        for df in _parse_dataflows(fetch_url_with_retry(url, timeout=30, verbose=verbose)):
            if df['id'] == dataflow_id and df['version'] == version:
                return df['name']
    except Exception as e:
        if verbose:
            print(f"    [!] Could not read the name of {dataflow_id} {version}: {e}")
    return None


def fetch_dataflow_dimensions(dataflow_id, dataflow_version, agency="UNICEF", verbose=False):
    """
    Query /data/ endpoint with serieskeysonly to extract actual dimension values
    
    Returns:
        tuple: ({dimension_name: [list of unique values]}, http_status)
        http_status is the HTTP error code when the data query was refused
        (404 = a registered dataflow with nothing published) and None otherwise,
        including on success and on non-HTTP failures (timeout, parse error).
    """
    url = f"https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/{agency},{dataflow_id},{dataflow_version}/all?format=sdmx-compact-2.1&detail=serieskeysonly"
    
    if verbose:
        print(f"  Querying: {dataflow_id}...")
    
    try:
        xml_data = fetch_url_with_retry(url, timeout=60, verbose=verbose)
        
        root = ET.fromstring(xml_data)
        
        # Parse series keys to extract dimensions
        dimensions = defaultdict(set)
        
        # Try multiple namespace patterns (SDMX compact can vary)
        ns_patterns = [
            {'ns': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/data/compact'},
            {'generic': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/data/generic'},
            {}  # No namespace
        ]
        
        series_found = False
        for ns in ns_patterns:
            # Look for Series elements
            for series in root.findall('.//Series', ns) if not ns else root.iter('Series'):
                series_found = True
                # Extract all attributes (dimensions)
                for attr_name, attr_value in series.attrib.items():
                    # Skip non-dimension attributes
                    if attr_name in ['DATAFLOW', 'OBS_VALUE', 'TIME_PERIOD']:
                        continue
                    dimensions[attr_name].add(attr_value)
            
            if series_found:
                break
        
        # Convert sets to sorted lists
        result = {dim: sorted(list(values)) for dim, values in dimensions.items()}
        
        if verbose:
            dim_count = len(result)
            total_values = sum(len(v) for v in result.values())
            print(f"    -> {dim_count} dimensions, {total_values} unique values")
        
        return result, None
    
    except urllib.error.HTTPError as e:
        if verbose:
            print(f"    [!] HTTP {e.code}: {e.reason}")
        return {}, e.code
    except Exception as e:
        if verbose:
            print(f"    [!] Error: {e}")
        return {}, None


def fetch_dimensions_with_fallback(dataflow_id, listed_version, agency="UNICEF", verbose=False):
    """fetch_dataflow_dimensions at the version the dataflow list gives, and at
    DEFAULT_DATAFLOW_VERSION when that version answers a clean HTTP 404 (#492).

    UNICEF can list a dataflow only at a new version that has no data yet while
    the default version still serves it (UNICEF_REGIONS_CLASSIFICATION on
    2026-12-14: 2.0 listed, data 404; 1.0 data 200). The packages request the
    default version, so a dataflow that answers there is one users can fetch,
    and it must not be recorded as a failure.

    Returns:
        tuple: (dimensions, http_status, version). version is the one whose
        data was read: the listed one, or DEFAULT_DATAFLOW_VERSION when the
        fallback answered. When the fallback returns no data, the listed
        version's result stands, so a clean 404 there is still the evidence
        the partial-fetch guard reads.
    """
    dimensions, http_status = fetch_dataflow_dimensions(dataflow_id, listed_version, agency, verbose)
    if dimensions or http_status != 404 or listed_version == DEFAULT_DATAFLOW_VERSION:
        return dimensions, http_status, listed_version
    if verbose:
        print(f"    [i] Version {listed_version} has no data; trying version {DEFAULT_DATAFLOW_VERSION}")
    time.sleep(REQUEST_DELAY)
    fallback, _ = fetch_dataflow_dimensions(dataflow_id, DEFAULT_DATAFLOW_VERSION, agency, verbose)
    if fallback:
        return fallback, None, DEFAULT_DATAFLOW_VERSION
    return dimensions, http_status, listed_version


def build_consolidated_metadata(outdir, agency="UNICEF", verbose=False):
    """Build consolidated dataflow metadata YAML file"""
    
    # Get timestamp
    synced_at = datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    
    # Fetch all dataflows
    if verbose:
        print("=" * 80)
        print("Building Consolidated Dataflow Metadata")
        print("=" * 80)
    
    dataflows = fetch_dataflow_list(agency, verbose)
    
    if not dataflows:
        print("Error: No dataflows found", file=sys.stderr)
        return False
    
    global _rate_limit_waited, _rate_limit_spent
    _rate_limit_waited = 0.0
    _rate_limit_spent = False

    # Query each dataflow for dimensions
    all_metadata = {}
    success_count = 0
    consecutive_failures = 0
    # Which dataflows did NOT answer. The guard in _reusable-metadata-refresh.yml
    # needs the identities, not just the count: a shortfall caused by an upstream
    # retirement is expected, one caused by anything else must block the sync.
    failed_dataflows = []
    # Two subsets of failed_dataflows, both read by the partial-fetch guard
    # (.github/scripts/partial_fetch_guard.sh), which accepts a declared loss
    # only with this same-run evidence:
    #   nodata_dataflows - the data query answered a clean HTTP 404, the API's
    #                      definitive "registered, nothing published". A
    #                      timeout, 5xx or unparseable response is NOT in it.
    #   draft_dataflows  - nodata AND the upstream name starts with "[DRAFT]",
    #                      UNICEF's own marker for an unfinished dataflow.
    nodata_dataflows = []
    draft_dataflows = []
    # Dataflows whose listed version answered a clean 404 while
    # DEFAULT_DATAFLOW_VERSION returned data, so the latter was recorded
    # (#492). Successes, not failures: the guard only reports them.
    version_fallback_dataflows = []
    all_indicators = set()  # Collect ALL unique indicators across all dataflows
    
    for i, df in enumerate(dataflows, 1):
        df_id = df['id']
        df_version = df['version']
        df_name = df['name']
        
        if verbose:
            print(f"\n[{i}/{len(dataflows)}] {df_id}")
        
        dimensions, http_status, read_version = fetch_dimensions_with_fallback(
            df_id, df_version, agency, verbose)
        
        if dimensions:
            consecutive_failures = 0  # Reset on success
            # Collect indicators from this dataflow
            if 'INDICATOR' in dimensions:
                all_indicators.update(dimensions['INDICATOR'])
            
            # Calculate metadata statistics
            indicator_count = len(dimensions.get('INDICATOR', [])) if 'INDICATOR' in dimensions else 0
            
            # Calculate total number of possible series (product of all dimension value counts)
            series_count = 1
            for dim_values in dimensions.values():
                series_count *= len(dim_values)
            
            all_metadata[df_id] = {
                'name': df_name,
                'version': read_version,
                'indicator_count': indicator_count,
                'series_count': series_count,
                'dimensions': dimensions
            }
            if read_version != df_version:
                all_metadata[df_id]['listed_version'] = df_version
                version_fallback_dataflows.append(df_id)
                # The list's name belongs to the listed version; the block
                # describes read_version, so it takes that version's name.
                time.sleep(REQUEST_DELAY)
                read_name = fetch_dataflow_name(df_id, read_version, agency, verbose)
                if read_name is None:
                    print(f"Warning: {df_id} was read at version {read_version}, but that "
                          f"version's name could not be read; keeping the name of version "
                          f"{df_version}: {df_name}", file=sys.stderr)
                else:
                    all_metadata[df_id]['name'] = read_name
            success_count += 1
        else:
            failed_dataflows.append(df_id)
            if http_status == 404:
                # A clean 404 is an answer, not an outage: it must not count
                # toward the abort below, or a run of registered shells (three
                # sit side by side upstream) would stop the loop and silently
                # skip every live dataflow after them.
                nodata_dataflows.append(df_id)
                if (df_name or '').strip().upper().startswith('[DRAFT]'):
                    draft_dataflows.append(df_id)
            elif http_status == 429:
                # Still rate-limited after fetch_url_with_retry's attempts. The
                # API is up and asking us to slow down, so this is not the
                # outage the abort is for: aborting skipped the rest of the
                # run on main (4 Dec, #199). The dataflow stays in
                # failed_dataflows, so the partial-fetch guard still blocks
                # the sync. Once the run's 429 budget is spent, the server
                # has refused for long enough: stop, and write what we have.
                if _rate_limit_spent:
                    print(f"Error: still rate-limited after {_rate_limit_waited:g} s of waits - aborting; "
                          f"{len(dataflows) - i} dataflows not queried", file=sys.stderr)
                    break
            else:
                consecutive_failures += 1
                if consecutive_failures >= MAX_CONSECUTIVE_FAILURES:
                    print(f"Error: {MAX_CONSECUTIVE_FAILURES} consecutive failures - aborting; "
                          f"{len(dataflows) - i} dataflows not queried", file=sys.stderr)
                    break
        
        # Delay to avoid rate limiting
        time.sleep(REQUEST_DELAY)
    
    # Write YAML file
    outfile = os.path.join(outdir, "_unicefdata_dataflow_metadata.yaml")
    
    # Write indicators list to separate file for inspection
    indicators_file = os.path.join(outdir, "_dataflow_indicators_list.txt")
    
    if verbose:
        print("\n" + "=" * 80)
        print(f"Writing metadata to: {outfile}")
        print(f"Writing indicators list to: {indicators_file}")
        print(f"\nUNIQUE INDICATORS FOUND ACROSS ALL DATAFLOWS: {len(all_indicators)}")
    
    try:
        # Write indicators list (one per line, sorted)
        with open(indicators_file, 'w', encoding='utf-8') as f:
            f.write("# Unique indicators found across all UNICEF SDMX dataflows\n")
            f.write(f"# Total: {len(all_indicators)}\n")
            f.write(f"# Date: {synced_at}\n")
            f.write("# Format: One indicator code per line (sorted)\n\n")
            for indicator in sorted(all_indicators):
                f.write(f"{indicator}\n")
        
        if verbose:
            print(f"✓ Indicators list written to {indicators_file}")
        
        with open(outfile, 'w', encoding='utf-8') as f:
            # Write header
            f.write("_metadata:\n")
            f.write(f"  platform: Stata\n")
            f.write(f"  version: '2.0.0'\n")
            f.write(f"  synced_at: '{synced_at}'\n")
            f.write(f"  source: SDMX API /data/ endpoint (serieskeysonly)\n")
            f.write(f"  agency: {agency}\n")
            f.write(f"  content_type: dataflow_schemas\n")
            f.write(f"  total_dataflows: {len(dataflows)}\n")
            f.write(f"  successful_queries: {success_count}\n")
            # Always emit the key, even when empty, so a consumer can tell
            # "nothing failed" from "this file predates the field".
            f.write("  failed_dataflows: [%s]\n"
                    % ", ".join(sorted(failed_dataflows)))
            # Subsets of failed_dataflows (see where they are collected). Always
            # emitted, for the same reason as failed_dataflows.
            f.write("  nodata_dataflows: [%s]\n"
                    % ", ".join(sorted(nodata_dataflows)))
            f.write("  draft_dataflows: [%s]\n"
                    % ", ".join(sorted(draft_dataflows)))
            # Not a subset of failed_dataflows: these succeeded, at
            # DEFAULT_DATAFLOW_VERSION, because the version the list gives
            # has no data (#492). Each one's block carries listed_version.
            f.write("  version_fallback_dataflows: [%s]\n"
                    % ", ".join(sorted(version_fallback_dataflows)))
            f.write(f"  unique_indicators_in_dataflows: {len(all_indicators)}\n")
            f.write("\n")
            f.write("dataflows:\n")
            
            # Write each dataflow
            for df_id in sorted(all_metadata.keys()):
                metadata = all_metadata[df_id]
                f.write(f"  {df_id}:\n")
                f.write(f"    name: {yaml_escape(metadata['name'])}\n")
                f.write(f"    version: '{metadata['version']}'\n")
                if 'listed_version' in metadata:
                    # The version the dataflow list gives; it had no data.
                    f.write(f"    listed_version: '{metadata['listed_version']}'\n")
                f.write(f"    indicator_count: {metadata['indicator_count']}\n")
                f.write(f"    series_count: {metadata['series_count']}\n")
                f.write(f"    dimensions:\n")
                
                # Write dimensions
                for dim_name in sorted(metadata['dimensions'].keys()):
                    values = metadata['dimensions'][dim_name]
                    f.write(f"      {dim_name}:\n")
                    f.write(f"        values: {values}\n")
        
        if verbose:
            print(f"✓ Successfully wrote {success_count}/{len(dataflows)} dataflow schemas")
            print("=" * 80)
        
        # Fail if no dataflows were successfully processed
        if success_count == 0:
            print("Error: No dataflows were successfully processed", file=sys.stderr)
            return False
        
        return True
    
    except Exception as e:
        print(f"Error writing YAML file: {e}", file=sys.stderr)
        return False

def main():
    parser = argparse.ArgumentParser(
        description='Build consolidated dataflow metadata from UNICEF SDMX API',
        formatter_class=argparse.RawDescriptionHelpFormatter
    )
    
    parser.add_argument(
        '--outdir',
        required=True,
        help='Output directory for _unicefdata_dataflow_metadata.yaml'
    )
    
    parser.add_argument(
        '--agency',
        default='UNICEF',
        help='SDMX agency code (default: UNICEF)'
    )
    
    parser.add_argument(
        '--verbose',
        action='store_true',
        help='Verbose output'
    )
    
    parser.add_argument(
        '--create-outdir',
        action='store_true',
        help='Create output directory if it does not exist'
    )
    
    args = parser.parse_args()
    
    # Ensure output directory exists (create if requested)
    if not os.path.isdir(args.outdir):
        if args.create_outdir:
            try:
                os.makedirs(args.outdir, exist_ok=True)
                if args.verbose:
                    print(f"Created output directory: {args.outdir}")
            except OSError as e:
                print(f"Error creating output directory: {e}", file=sys.stderr)
                sys.exit(1)
        else:
            print(f"Error: Output directory not found: {args.outdir}", file=sys.stderr)
            print("Hint: Use --create-outdir to create it", file=sys.stderr)
            sys.exit(1)
    
    # Build metadata with global exception handler
    try:
        success = build_consolidated_metadata(args.outdir, args.agency, args.verbose)
        sys.exit(0 if success else 1)
    except KeyboardInterrupt:
        print("\nInterrupted by user", file=sys.stderr)
        sys.exit(130)
    except Exception as e:
        print(f"Unexpected error: {e}", file=sys.stderr)
        sys.exit(1)

if __name__ == '__main__':
    main()
