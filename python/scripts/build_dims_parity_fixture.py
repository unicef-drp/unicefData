#!/usr/bin/env python3
"""Generate the cross-language ``dims[]`` parity fixture.

The fixture (``stata/qa/fixtures/card_dims_parity.yaml``) pins the card's
disaggregation contract — dimension ids, their codelist values and their labels
— for a broad set of indicators spanning many dataflows, so the Python, R and
Stata cards can each be asserted against **the same expected strings** rather
than against one hardcoded indicator (roadmap pass ③b, "dims parity").

Two scalars per indicator, in the exact shapes the three implementations build:

``dims``   ``"DIM (c1 c2 …)|DIM2 (c3 …)"`` — Stata's ``r(dims)`` verbatim;
           a dimension whose code list is above the shared cap
           (``CARD_MAX_CODES``) contributes its bare id, never a partial list.
``names``  ``"DIM (label ~ label …) ;; DIM2 (…)"`` — only the dimensions whose
           labels differ from their codes (the card's own rule for emitting
           ``names``).

Regenerate after a metadata resync::

    python python/scripts/build_dims_parity_fixture.py

and re-run the three suites; a diff here is a real change in what the card
reports, and it must be identical in all three languages.
"""

from __future__ import annotations

import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "python"))

from unicefdata.indicator_card import get_indicator_card  # noqa: E402

FIXTURE = REPO / "stata" / "qa" / "fixtures" / "card_dims_parity.yaml"

#: 30 indicators over 14 dataflows: the rich probe codes, both KNOWN_CORRECT_
#: DATAFLOWS override families (PT_FGM / EDUCATION_UIS_SDG / CHLD_PVTY), a
#: dimension over the code cap (MNCH.DATA_SOURCE), a tier-2 code with no
#: dataflow at all, and a registry-only code with no RDM record.
CODES = [
    "CME_MRY0T4",
    "CME_MRM0",
    "CME_MRY0",
    "CME_SBR",
    "MNCH_ANC4",
    "MNCH_SAB",
    "MNCH_MMR",
    "NT_ANT_HAZ_NE2",
    "NT_BF_EIBF",
    "NT_CF_MAD",
    "IM_DTP3",
    "IM_MCV1",
    "WS_PPL_W-SM",
    "WS_PPL_S-SM",
    "ED_ANAR_L1",
    "ED_ANAR_L2",
    "ED_ANAR_L02",
    "ED_MAT_L1",
    "ED_READ_L2",
    "HVA_PREV_STIGMA",
    "HVA_EPI_INF_RT_0-14",
    "PT_F_15-49_FGM",
    "PT_CHLD_5-17_LBR_ECON",
    "PT_M_18-29_SX-V_AGE-18",
    "PV_CHLD_DPRV-S-L1-HS",
    "DM_POP_U18",
    "ECON_GOV_EXP_EDU",
    "GN_LGL_MINAGE_MRG_W",
    "MG_INTNL_MG_CNTRY_DEST",
    "COD_DENGUE",
]

SEP_DIMS = "|"
SEP_NAMES = " ;; "
SEP_LABEL = " ~ "


def dims_string(card: dict) -> str:
    items = []
    for dim in card.get("dims") or []:
        codes = dim.get("codes") or []
        items.append(
            f"{dim['dimension']} ({' '.join(codes)})" if codes else dim["dimension"]
        )
    return SEP_DIMS.join(items)


def names_string(card: dict) -> str:
    items = []
    for dim in card.get("dims") or []:
        names = dim.get("names") or []
        if names:
            items.append(f"{dim['dimension']} ({SEP_LABEL.join(names)})")
    return SEP_NAMES.join(items)


def main() -> int:
    from unicefdata import __version__

    lines = [
        "# Cross-language dims[] parity fixture - GENERATED, do not hand-edit.",
        "# python python/scripts/build_dims_parity_fixture.py",
        "#",
        "# Asserted by python/tests/test_indicator_card.py,",
        "# r/tests/testthat/test-indicator-card.R and stata/qa/test_rdm_card.do:",
        "# all three must reproduce these strings exactly.",
        "_metadata:",
        "  content_type: card_dims_parity",
        f"  generated_by: unicefData python {__version__}",
        f"  n_indicators: {len(CODES)}",
    ]

    written = 0
    for code in CODES:
        card = get_indicator_card(code)
        if not card.get("found"):
            print(f"  SKIP (not in the registry): {code}")
            continue
        dims = dims_string(card)
        names = names_string(card)
        n_dims = len(card.get("dims") or [])
        lines.append(f"{code}:")
        lines.append(f'  dims: "{dims}"')
        lines.append(f'  names: "{names}"')
        lines.append(f"  n_dims: {n_dims}")
        written += 1

    lines[9] = f"  n_indicators: {written}"
    FIXTURE.parent.mkdir(parents=True, exist_ok=True)
    FIXTURE.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {FIXTURE} ({written} indicators)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
