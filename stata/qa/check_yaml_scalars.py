#!/usr/bin/env python3
"""Check a YAML file the Stata code wrote against the XML it came from (DET-37).

The Stata writers quote values with one helper, _unicef_yaml_scalar
(unicefdata_sync.ado; a copy in _xmltoyaml_parse_lines.ado). This reads the
file with PyYAML, an outside parser, and checks that every code comes back
as the same string and every name as the XML's text: the English name,
trimmed, a line end read as a space (as the writers fold it), else the code.

Usage:  python check_yaml_scalars.py <xml> <yaml> <layout> <listkey>
        layout  map   the sync's files: <listkey>: {CODE: 'name', ...}
                list  unicefdata_xmltoyaml's Stata path:
                      <listkey>: [{id: CODE, name: 'name'}, ...]
Output: findings, then one line run_tests.do keys on: YAMLQ=PASS or YAMLQ=FAIL.
"""

import sys
import xml.etree.ElementTree as ET

import yaml

NS = {'str': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure',
      'com': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common'}
LANG = '{http://www.w3.org/XML/1998/namespace}lang'


def expected(xml_path):
    """The codes in order, each with its expected name."""
    out = []
    for code in ET.parse(xml_path).getroot().iter('{%s}Code' % NS['str']):
        name = ''
        for el in code.findall('com:Name', NS):
            if el.get(LANG) == 'en' and (el.text or '').strip():
                name = el.text.strip()
                break
        name = name.replace('\n', ' ').replace('\r', '') or code.get('id')
        out.append((code.get('id'), name))
    return out


def main():
    xml_path, yaml_path, layout, listkey = sys.argv[1:5]
    want = expected(xml_path)
    with open(yaml_path, encoding='utf-8') as fh:
        doc = yaml.safe_load(fh)
    bad = []
    meta = doc.get('_metadata', {})
    for key in ('version', 'synced_at', 'agency', 'codelist_name'):
        if key in meta and not isinstance(meta[key], str):
            bad.append(f'_metadata.{key} read as {type(meta[key]).__name__}: {meta[key]!r}')
    items = doc.get(listkey)
    if layout == 'map':
        got = list(items.items()) if isinstance(items, dict) else []
    else:
        got = [(it.get('id'), it.get('name')) for it in (items or [])]
    if len(got) != len(want):
        bad.append(f'{len(got)} entries, want {len(want)}')
    for (gk, gv), (wk, wv) in zip(got, want):
        if not isinstance(gk, str) or gk != wk:
            bad.append(f'code {wk!r} read back as {gk!r} ({type(gk).__name__})')
        if not isinstance(gv, str) or gv != wv:
            bad.append(f'name of {wk!r} read back as {gv!r}, want {wv!r}')
    for b in bad:
        print(b)
    print('YAMLQ=' + ('FAIL' if bad else 'PASS'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
