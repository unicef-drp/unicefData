#!/usr/bin/env python3
"""Compare the metadata the Stata sync writes with its two parsers (SYNC-07).

The sync writes each file through one writer, whichever parser read the XML
(#225), so forcestata and forcepython must give the same content. This reads
both sandboxes with PyYAML, an outside parser, and compares each file's whole
tree: ids, codes, names, descriptions, versions, parents, counts. Only the
path-specific fields are left out: the time stamps (synced_at, last_updated).
Every key and value must also read back as a string, apart from the counts,
so a code such as NO or 007 written unquoted fails here.

Usage:  python compare_sync_paths.py <stata_dir> <python_dir>
Output: per-file findings, then one line run_tests.do keys on:
        SYNC07=PASS or SYNC07=FAIL
"""

import os
import sys

import yaml

FILES = ['_unicefdata_dataflows.yaml', '_unicefdata_codelists.yaml',
         '_unicefdata_countries.yaml', '_unicefdata_regions.yaml',
         '_unicefdata_indicators.yaml']
PATH_SPECIFIC = {'synced_at', 'last_updated'}
COUNT_KEYS = {'total_dataflows', 'total_codelists', 'total_countries',
              'total_regions', 'total_indicators'}


def strip(node):
    """The tree without the path-specific fields."""
    if isinstance(node, dict):
        return {k: strip(v) for k, v in node.items() if k not in PATH_SPECIFIC}
    if isinstance(node, list):
        return [strip(v) for v in node]
    return node


def typed(node, path, bad):
    """Note every key or value that is not a string (counts aside)."""
    if isinstance(node, dict):
        for k, v in node.items():
            if not isinstance(k, str):
                bad.append(f'{path}: key {k!r} read as {type(k).__name__}')
            inside_counts = path.endswith('codes_per_list')
            if k in COUNT_KEYS or inside_counts:
                if not isinstance(v, int):
                    bad.append(f'{path}.{k}: count read as {type(v).__name__}')
                continue
            typed(v, f'{path}.{k}', bad)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            typed(v, f'{path}[{i}]', bad)
    elif node is not None and not isinstance(node, str):
        bad.append(f'{path}: {node!r} read as {type(node).__name__}')


def diff(a, b, path, out, limit=8):
    """The first differences between two trees."""
    if len(out) >= limit:
        return
    if isinstance(a, dict) and isinstance(b, dict):
        for k in a.keys() - b.keys():
            out.append(f'{path}.{k}: only with forcestata')
        for k in b.keys() - a.keys():
            out.append(f'{path}.{k}: only with forcepython')
        for k in a.keys() & b.keys():
            diff(a[k], b[k], f'{path}.{k}', out, limit)
        if list(a.keys()) != list(b.keys()) and a.keys() == b.keys():
            out.append(f'{path}: same keys, another order')
    elif a != b:
        out.append(f'{path}: forcestata {a!r} / forcepython {b!r}')


def main():
    sdir, pdir = sys.argv[1:3]
    bad = []
    for name in FILES:
        docs = []
        for d in (sdir, pdir):
            fn = os.path.join(d, name)
            if not os.path.exists(fn):
                bad.append(f'{name}: missing in {d}')
                break
            with open(fn, encoding='utf-8') as fh:
                docs.append(yaml.safe_load(fh))
        if len(docs) < 2:
            continue
        for label, doc in zip(('forcestata', 'forcepython'), docs):
            tbad = []
            typed(doc, name, tbad)
            bad += [f'{label}: {t}' for t in tbad[:5]]
        out = []
        diff(strip(docs[0]), strip(docs[1]), name, out)
        bad += out
        body = [v for k, v in docs[0].items() if k != '_metadata']
        n = len(body[0]) if body and isinstance(body[0], dict) else 0
        print(f'{name}: {n} entries compared')
    for b in bad:
        print(b)
    print('SYNC07=' + ('FAIL' if bad else 'PASS'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
