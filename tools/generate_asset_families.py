#!/usr/bin/env python3
"""Generate game_client/data/asset-families.json.

The OTClient DAT loader does not check DAT signatures. It selects the DAT
layout with ranged thresholds in src/client/thingtype.cpp:

    740, 755, 780, 860, 1000, 1281 (appearances)

This manifest maps every client version the OTClient advertises in
modules/gamelib/game.lua to the layout family it uses, so tooling and the
client can report "supported by family" without per-version asset packs.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GAME_LUA = ROOT / "game_client" / "modules" / "gamelib" / "game.lua"
OUT = ROOT / "game_client" / "data" / "asset-families.json"

# Keep in sync with src/client/thingtype.cpp (getAssetVersion branches).
LAYOUTS = [740, 755, 780, 860, 1000, 1281]
TESTED = {740: "7.40", 800: "8.00", 860: "8.60", 1098: "10.98", 1310: "13.10"}


def supported_clients() -> list[int]:
    text = GAME_LUA.read_text(encoding="utf-8", errors="ignore")
    match = re.search(r"local supportedClients = \{(.*?)\}", text, re.S)
    if not match:
        raise SystemExit("supportedClients table not found in game.lua")
    return [int(v) for v in re.findall(r"\b(\d{3,4})\b", match.group(1))]


def layout_for(version: int) -> int:
    layout = LAYOUTS[0]
    for threshold in LAYOUTS:
        if version >= threshold:
            layout = threshold
    return layout


def entry(version: int) -> dict:
    layout = layout_for(version)
    modern = version >= 1281
    return {
        "version": version,
        "layout": layout,
        "modern": modern,
        "spritesU32": version >= 960,
        "enhancedAnimations": version >= 1050,
        "idleAnimations": version >= 1057,
        "assetDir": None if modern else f"data/things/{version}",
        "tested": version in TESTED,
        "label": TESTED.get(version),
    }


def main() -> None:
    versions = supported_clients()
    entries = [entry(v) for v in versions]

    families = []
    for layout in LAYOUTS:
        members = [e for e in entries if e["layout"] == layout]
        if not members:
            continue
        families.append({
            "family": layout,
            "min": members[0]["version"],
            "max": members[-1]["version"],
            "count": len(members),
            "modern": members[0]["modern"],
            "versions": [e["version"] for e in members],
        })

    manifest = {
        "generatedFrom": "game_client/modules/gamelib/game.lua + src/client/thingtype.cpp",
        "note": (
            "Range support means the DAT layout is understood. Rendering still "
            "requires that exact version's Tibia.dat/Tibia.spr pair; there is no "
            "cross-version item-ID mapping."
        ),
        "layouts": LAYOUTS,
        "families": families,
        "versions": entries,
    }

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {OUT} ({len(entries)} versions, {len(families)} families)")


if __name__ == "__main__":
    main()
