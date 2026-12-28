#!/usr/bin/env python3
"""Writes apps/windows/data/battle-v1.json from the macOS PetDomain battle catalogs: what the Windows wild battle
reads beyond data/catalog-v1.json (move rules and names, type matchups, encounters, capture and experience yields,
held-item parameters, ability move lists). Run it after the macOS battle catalogs change."""
import json
import pathlib
import re

root = pathlib.Path(__file__).resolve().parents[3]
domain = root / "apps/macos/Projects/Domains/Pet/Domain"
resources = domain / "Resources"


def load(name):
    return json.loads((resources / name).read_text())


def embedded(source):
    swift = (domain / "Sources" / source).read_text()
    return json.loads(re.search(r'static let json = #"""\n(.*?)\n"""#', swift, re.S).group(1))


battle = load("local-battle-v1.json")
species = load("local-species-v1.json")
experience = load("local-battle-experience-v1.json")
encounters = load("local-encounters-v1.json")
abilities = load("local-abilities-v1.json")
metadata = load("local-ability-metadata.json")
damage = load("local-advanced-damage-v1.json")
english = load("game-text-en.json")
move_catalog = embedded("LocalMoveCatalog.swift")
move_names = embedded("MoveDisplayName.swift")

kanto = (domain / "Sources/KantoSpecies.swift").read_text()
level_evolutions = {
    int(source): [int(target), int(level)]
    for source, target, level in re.findall(r"(\d+): \.init\(targetDexNumber: (\d+), minimumLevel: (\d+)\)", kanto)
}
trade = [[int(a), int(b)] for a, b in re.findall(
    r"(\d+): (\d+)", re.search(r"tradeEvolutions: \[Int: Int\] = \[(.*?)\]", kanto).group(1))]
stones_swift = (domain / "Sources/EvolutionStone.swift").read_text()
stone_block = re.search(r"stoneEvolutions: \[InventoryItem: \[Int: Int\]\] = \[(.*?)\n    \]", stones_swift, re.S).group(1)
stones = [[int(a), int(b)] for a, b in re.findall(r"(\d+): (\d+)", stone_block)]
yields = {s["dexNumber"]: s for s in experience["species"]}
# `LocalMoveCatalog.kanto`: the inline catalogue, then the machine moves and the trainer moves; the Johto moves follow.
machine_moves = [
    [int(i), n, int(p), int(pp), t, c] for n, p, pp, i, t, c in re.findall(
        r'GameMove\(name: "([^"]+)", power: (\d+), pp: (\d+), maxPP: \d+, moveId: (\d+), type: "(\w+)", damageClass: "(\w+)"',
        (domain / "Sources/LocalMoveCatalog.swift").read_text())
]
kanto_ids = {m["moveId"] for m in move_catalog["moves"]} | {m[0] for m in machine_moves} | {
    m["id"] for m in battle["moves"] if m.get("trainerMoveDescription") is not None}
johto_moves = [
    [m["id"], m["name"], m["power"], m["pp"], m["type"], m["damageClass"]]
    for m in sorted(battle["moves"], key=lambda m: m["id"]) if m["id"] not in kanto_ids
]

data = {
    "species": [
        {
            "dex": s["dexNumber"],
            "english": english["species"][str(s["dexNumber"])],
            "capture_rate": s["captureRate"],
            "base_experience": yields[s["dexNumber"]]["baseExperienceYield"],
            "effort": yields[s["dexNumber"]]["effortYield"],
            "evolution": level_evolutions.get(s["dexNumber"]),
        }
        for s in species["species"]
    ],
    # Trade and stone evolutions: no level of their own (`LocalWildEvolution.stoneOrTradeLevel`).
    "other_evolutions": trade + stones,
    "rules": [
        {
            "id": m["id"], "name": m["name"], "type": m["type"], "damage_class": m["damageClass"],
            "power": m["power"], "pp": m["pp"], "accuracy": m["accuracy"], "priority": m["priority"],
            "handler": m["handler"], "stat_changes": [[c["stat"], c["change"]] for c in m["statChanges"]],
            "stat_chance": m["statChance"], "self_stats": m["selfStats"], "ailment": m["ailment"],
            "ailment_chance": m["ailmentChance"], "drain": m["drain"], "healing": m["healing"],
            "crit_stage": m["critStage"], "flinch_chance": m["flinchChance"], "effect_id": m["effectId"],
        }
        for m in battle["moves"]
    ],
    # `LocalMoveCatalog.data.moves`, in order: Metronome, Mimic, Copycat and Me First draw from it.
    "callable": [
        [m["moveId"], m["name"], m["power"], m["pp"], m["type"], m["damageClass"]] for m in move_catalog["moves"]
    ] + machine_moves + [
        [m["id"], m["name"], m["power"], m["pp"], m["type"], m["damageClass"]]
        for m in battle["moves"] if m.get("trainerMoveDescription") is not None
    ] + johto_moves,
    # `MoveDisplayName` Korean and `GameText` English move names.
    "move_names": [
        [n["id"], n["korean"], english["moves"].get(str(n["id"]), {}).get("name", n["english"])] for n in move_names
    ],
    "types": {str(s["dexNumber"]): s["types"] for s in battle["species"]},
    "matchups": [[m["attack"], m["defense"], m["factor"]] for m in battle["matchups"] if m["factor"] != 100],
    "encounters": [
        [e["dexNumber"], e["minimumBadges"], e["category"], e["weight"], e["minimumLevel"],
         bool(e.get("requiresSpecialVictories")), e.get("minimumJohtoBadges", 0),
         e.get("minimumMedianLevel", 0), bool(e.get("fixedLevel"))]
        for e in encounters["species"]
    ],
    # Johto stage 4: #152+ rows, drawn with the Kanto ones (`LocalBattleCatalog.johtoEncounterSpecies`).
    "johto_encounters": [
        [e["dexNumber"], e["minimumBadges"], e["category"], e["weight"], e["minimumLevel"],
         bool(e.get("requiresSpecialVictories")), e.get("minimumJohtoBadges", 0),
         e.get("minimumMedianLevel", 0), bool(e.get("fixedLevel"))]
        for e in encounters["johtoSpecies"]
    ],
    "tiers": [[t["badgeCount"], t["basisPoints"]] for t in encounters["tiers"]],
    "sound_moves": abilities["soundMoves"],
    "contact_moves": metadata["contactMoves"],
    "punch_moves": metadata["punchMoves"],
    "item_names": metadata["itemNames"],
    "weights": damage["weights"],
    # `LocalBattleCatalog.machineCompatibility`: TM/HM move id → dex numbers that can learn it.
    "machines": {k: sorted(v) for k, v in load("local-hgss-machine-compatibility.json").items()},
    "items": {
        key: [v["id"], v["holdEffectParam"], v["pluckEffect"], v["flingEffect"], v["flingPower"],
              v["naturalGiftPower"], v["naturalGiftType"], v["berry"]]
        for key, v in damage["items"].items()
    },
}
out = root / "apps/windows/data/battle-v1.json"
out.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
print(out, out.stat().st_size)
