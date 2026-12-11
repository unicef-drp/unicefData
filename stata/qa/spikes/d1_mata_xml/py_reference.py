"""D1 spike: the Python reference for the Mata reader.

For one SDMX-ML file, writes <stem>_codes.tsv, <stem>_texts.tsv and
<stem>_components.tsv in the layout uxml_lib.do writes, with ElementTree and
the Python parser's own name rule (unicefdata_xml2yaml.get_text_en).

    python py_reference.py <xmlfile> <stem>
"""
import pathlib
import sys
import xml.etree.ElementTree as ET

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "src" / "py"))
from unicefdata_xml2yaml import NAMESPACES, get_text_en  # noqa: E402

XML_LANG = "{http://www.w3.org/XML/1998/namespace}lang"
STR = "{http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure}"
COM = "{http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common}"
KINDS = ("Dimension", "TimeDimension", "MeasureDimension", "Attribute", "PrimaryMeasure")


def tsv(s):
    return (s or "").replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")


def main(xmlfile, stem):
    root = ET.parse(xmlfile).getroot()
    codes, texts, comps = [], [], []
    for cl in root.iter(STR + "Codelist"):
        clid = cl.get("id", "")
        for code in cl.findall(STR + "Code"):
            cid = code.get("id", "")
            ref = code.find("str:Parent/Ref", NAMESPACES)
            parent = ref.get("id", "") if ref is not None else ""
            codes.append([clid, cid, code.get("urn", ""), parent,
                          get_text_en(code, "com:Name", cid),
                          get_text_en(code, "com:Description", "")])
            for child in code:
                if child.tag in (COM + "Name", COM + "Description"):
                    kind = "name" if child.tag == COM + "Name" else "description"
                    text = child.text.strip() if child.text else ""
                    texts.append([clid, cid, kind, child.get(XML_LANG, ""), text])
    lists = [STR + "DimensionList", STR + "AttributeList", STR + "MeasureList"]
    for el in (c for lst in root.iter() if lst.tag in lists for c in lst):
        if not el.tag.startswith(STR):
            continue
        kind = el.tag[len(STR):]
        if kind not in KINDS:
            continue
        concept = el.find("str:ConceptIdentity/Ref", NAMESPACES)
        enum = el.find("str:LocalRepresentation/str:Enumeration/Ref", NAMESPACES)
        comps.append([kind, el.get("id", ""), el.get("position", ""),
                      concept.get("id", "") if concept is not None else "",
                      enum.get("id", "") if enum is not None else ""])
    for suffix, rows in (("_codes.tsv", codes), ("_texts.tsv", texts), ("_components.tsv", comps)):
        with open(stem + suffix, "w", encoding="utf-8", newline="\n") as f:
            for r in rows:
                f.write("\t".join(tsv(v) for v in r) + "\n")
    print(f"{xmlfile}: {len(codes)} codes, {len(texts)} texts, {len(comps)} components")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
