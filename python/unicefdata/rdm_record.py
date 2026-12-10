"""Raw RDM record download — export path A ("what RDM says").

The roadmap locks **two** export paths and warns not to conflate them
(``internal/RDM_INTEGRATION_ROADMAP.md``, "Two distinct export paths"):

======  ==================================  =========================
Path    What it is                          Command
======  ==================================  =========================
**A**   The record RDM serves, verbatim —   :func:`rdm_record`
        every attribute, all nested         ``unicefdata rdmrecord``
        objects, unnormalised. Live, needs  ``unicefRdmRecord()``
        the network. The audit/provenance
        artifact: diff it against upstream,
        hand it to a partner.
**B**   The assembled indicator *card* —    ``describe_indicator(save=)``
        normalised, cross-language          ``unicefdata describe, saving()``
        identical, vintage-stamped,         ``unicefDescribe(file=)``
        offline. The reproducible analysis
        artifact and the factsheet's input.
======  ==================================  =========================

JSON is written **byte-for-byte as the API served it** — no re-serialisation,
so the file is exactly what a reviewer would get from ``curl``. YAML is
produced by converting that JSON *locally* (the API has no YAML
representation), with **single-line scalars only**, so Stata's line-oriented
Mata YAML reader can consume the output: multi-line text becomes a
double-quoted scalar with ``\\n`` escapes, never a block scalar.

The same converter shape is implemented in R (``.rdm_json_to_yaml``) and in
Mata (``_unicef_rdmrec_yaml`` in ``_unicef_rdm_record.ado``), so the three
languages emit the same YAML for the same payload.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, List, Optional, Union

import requests

__all__ = ["rdm_record", "rdm_record_url", "json_to_yaml", "RDM_RECORD_URL"]

#: One record per helix code; the code route also serves *unpublished*
#: indicators, which is why reference-only codes can be exported at all.
RDM_RECORD_URL = "https://rdmapi.unicef.org/api/indicators/{code}"

REQUEST_TIMEOUT = 30


def rdm_record_url(code: str) -> str:
    """The RDM API URL for one indicator code."""
    return RDM_RECORD_URL.format(code=str(code).strip().upper())


# ---------------------------------------------------------------------------
# JSON -> YAML (single-line scalars, so the Mata reader can consume it)
# ---------------------------------------------------------------------------

def _yaml_scalar(value: Any) -> str:
    """One YAML scalar on one physical line.

    Strings are always double-quoted and escaped (``\\``, ``"``, and the
    control characters as ``\\n`` / ``\\r`` / ``\\t`` / ``\\uXXXX``): quoting
    unconditionally is what keeps a value that merely *looks* like a number,
    a date or ``null`` from changing type on the way back in.
    """
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return json.dumps(value)
    text = str(value)
    out = []
    for ch in text:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif ord(ch) < 0x20 or ord(ch) == 0x7F:
            out.append(f"\\u{ord(ch):04x}")
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def _yaml_lines(value: Any, indent: int) -> List[str]:
    pad = " " * indent
    if isinstance(value, dict):
        if not value:
            return [pad + "{}"]
        lines: List[str] = []
        for key, item in value.items():
            if isinstance(item, (dict, list)) and item:
                lines.append(f"{pad}{key}:")
                lines.extend(_yaml_lines(item, indent + 2))
            else:
                lines.append(f"{pad}{key}: {_yaml_inline(item)}")
        return lines
    if isinstance(value, list):
        if not value:
            return [pad + "[]"]
        lines = []
        for item in value:
            if isinstance(item, (dict, list)) and item:
                nested = _yaml_lines(item, indent + 2)
                # "- " takes the place of the first two indent spaces
                lines.append(pad + "- " + nested[0].lstrip())
                lines.extend(nested[1:])
            else:
                lines.append(f"{pad}- {_yaml_inline(item)}")
        return lines
    return [pad + _yaml_scalar(value)]


def _yaml_inline(value: Any) -> str:
    """Empty containers inline; everything else a single-line scalar."""
    if isinstance(value, dict) and not value:
        return "{}"
    if isinstance(value, list) and not value:
        return "[]"
    return _yaml_scalar(value)


def json_to_yaml(payload: Any) -> str:
    """Convert a decoded JSON payload to single-line-scalar YAML text.

    Every scalar occupies exactly one physical line — no block scalars, no
    folding — which is the contract Stata's Mata YAML reader depends on.
    """
    return "\n".join(_yaml_lines(payload, 0)) + "\n"


# ---------------------------------------------------------------------------
# Download
# ---------------------------------------------------------------------------

def _resolve_format(path: Union[str, Path], format: Optional[str]) -> str:
    if format is not None and str(format).strip():
        wanted = str(format).strip().lower().lstrip(".")
        if wanted in ("yaml", "yml"):
            return "yaml"
        if wanted == "json":
            return "json"
        raise ValueError(
            f"unknown format {format!r} (expected 'yaml' or 'json')"
        )
    suffix = Path(path).suffix.lower().lstrip(".")
    if suffix in ("yaml", "yml"):
        return "yaml"
    return "json"


def rdm_record(
    code: str,
    saving: Optional[Union[str, Path]] = None,
    format: Optional[str] = None,
    replace: bool = False,
    timeout: int = REQUEST_TIMEOUT,
) -> Dict[str, Any]:
    """Download one indicator's **raw** RDM record (export path A).

    This is the live upstream record, not the package's assembled card: use
    :func:`unicefdata.describe_indicator` with ``save=`` for the offline,
    normalised, cross-language-identical card (path B).

    Args:
        code: UNICEF indicator (RDM helix) code, e.g. ``"CME_MRY0T4"``. The
            code route also resolves indicators that are **unpublished** in
            RDM, so reference-only codes such as ``SP_QLTY_MNHC`` work too.
        saving: Optional destination path. ``.json`` writes the API payload
            **verbatim**; ``.yaml`` / ``.yml`` writes the locally converted
            YAML (single-line scalars). Without a suffix, JSON.
        format: ``"json"`` or ``"yaml"``, overriding the extension. An
            unrecognised value raises rather than falling back silently.
        replace: Overwrite an existing file. Without it an existing path
            raises ``FileExistsError`` — the same guard Stata's ``replace``
            option gives.
        timeout: HTTP timeout in seconds.

    Returns:
        The decoded record as a dict (also when ``saving`` is given).

    Raises:
        requests.HTTPError: the API rejected the request (404 for a code RDM
            does not carry).
        FileExistsError: ``saving`` exists and ``replace`` is False.
        ValueError: unknown ``format``.

    Examples:
        >>> record = rdm_record("CME_MRY0T4")                     # doctest: +SKIP
        >>> record["indicatorId"]                                 # doctest: +SKIP
        138
        >>> rdm_record("CME_MRY0T4", saving="CME_MRY0T4.json")    # doctest: +SKIP
        >>> rdm_record("CME_MRY0T4", saving="CME_MRY0T4.yaml")    # doctest: +SKIP
    """
    code = str(code).strip().upper()
    if not code:
        raise ValueError("code must be a non-empty indicator code")

    url = rdm_record_url(code)
    response = requests.get(
        url,
        timeout=timeout,
        headers={
            "Accept": "application/json",
            "User-Agent": "unicefData/rdmrecord (+https://github.com/unicef-drp/unicefData)",
        },
    )
    response.raise_for_status()
    response.encoding = response.encoding or "utf-8"
    text = response.text
    payload = json.loads(text)

    if saving is not None:
        path = Path(saving)
        if path.exists() and not replace:
            raise FileExistsError(
                f"{path} already exists (pass replace=True to overwrite)"
            )
        path.parent.mkdir(parents=True, exist_ok=True)
        if _resolve_format(path, format) == "yaml":
            body = json_to_yaml(payload)
        else:
            # Verbatim: the bytes RDM served, so the file is diffable against
            # upstream without a re-serialisation step in between.
            body = text
        with open(path, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(body)

    return payload
