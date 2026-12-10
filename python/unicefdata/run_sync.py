import sys

from unicefdata.schema_sync import sync_dataflow_schemas
from unicefdata.indicator_registry import refresh_indicator_cache
from unicefdata.rdm_client import sync_rdm_metadata

if __name__ == "__main__":
    print("Starting metadata sync...")
    rc = 0

    # 1. Sync dataflow schemas (dataflow_index.yaml + dataflows/*.yaml)
    print("\n[1/3] Syncing dataflow schemas with hybrid sampling...")
    sync_dataflow_schemas()
    print("Schema sync complete.")

    # 2. Sync indicator registry (unicef_indicators_metadata.yaml)
    print("\n[2/3] Syncing indicator registry from CL_UNICEF_INDICATOR codelist...")
    try:
        count = refresh_indicator_cache()
        print(f"Indicator registry sync complete: {count} indicators cached.")
    except Exception as e:
        print(f"WARNING: Indicator registry sync failed: {e}")

    # 3. Enrich indicator registry with RDM reference metadata (fail-soft:
    #    an RDM outage keeps previous values and never aborts the SDMX sync)
    print("\n[3/3] Enriching indicators with RDM reference metadata...")
    try:
        summary = sync_rdm_metadata()
        if summary is None:
            # fail-soft kept the previous values - correct for the pipeline,
            # but the PROCESS must not report success (P2): CI reading exit 0
            # would ship a sync that silently skipped its RDM half.
            rc = 1
            print("RDM enrichment skipped (previous values kept).")
        else:
            print(f"RDM enrichment: {summary['matched']} matched, "
                  f"{summary['unmatched']} unmatched.")
            if summary['unmatched_codes']:
                preview = ', '.join(summary['unmatched_codes'][:5])
                more = summary['unmatched'] - min(summary['unmatched'], 5)
                print(f"Unmatched codes: {preview}"
                      f"{f', ... ({more} more)' if more else ''}")
            print(f"Sync report (full unmatched list + published-state "
                  f"transitions): {summary['report']}")
            if summary.get('vocabulary'):
                print(f"RDM vocabulary (classification catalog, taxonomy, "
                      f"tags, observed values): {summary['vocabulary']}")
    except Exception as e:
        rc = 1
        print(f"WARNING: RDM enrichment failed: {e}")

    if rc == 0:
        print("\nAll metadata sync complete.")
    else:
        print("\nMetadata sync FINISHED WITH FAILURES - exit 1 (previous values kept where steps failed).")
    sys.exit(rc)
