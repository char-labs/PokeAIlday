"""Build an immutable cloud battle catalog from this checkout. Bump the version for gameplay changes."""
import argparse
import json
from pathlib import Path
import re

API = Path(__file__).resolve().parents[1]
ROOT = API.parents[1]
GAME = ROOT / "apps/macos/Projects/Domains/Pet/Domain"
OUT = API / "src/main/resources/catalog/cloud-pvp-v1.json"
PROFILES = {
    "overgrow", "blaze", "torrent", "swarm", "technician", "adaptability",
    "thick-fat", "inner-focus", "clear-body", "keen-eye", "hyper-cutter", "insomnia",
    "vital-spirit", "magma-armor", "immunity", "limber", "water-veil", "own-tempo",
    "sniper", "super-luck", "skill-link", "rock-head",
}


def resource(name):
    return json.loads((GAME / "Resources" / f"local-{name}.json").read_text())


def generate():
    rules = resource("battle-v1")
    traits = resource("abilities-v1")
    species = resource("species-v1")["species"]
    assert traits["sourceRevision"] == rules["sourceRevision"]
    machines = resource("hgss-machine-compatibility")
    inventory = (GAME / "Sources/Inventory.swift").read_text()
    available = set(map(int, re.findall(r'case \.[th]m\d+: \((\d+),', inventory)))
    assert len(available) == 46
    handlers = json.loads((ROOT / "database/reference/hgss-battle-handlers.json").read_text())["effects"]
    moves = {x["id"]: x for x in rules["moves"]}
    # Share only effects implemented by the server. Priority is already resolved by goesFirst.
    for move in moves.values():
        move.pop("trainerMoveDescription", None)
        handler = handlers.get(str(move["effectId"]), "unsupported")
        if move["id"] == 165:
            handler = "struggle"
        elif move["effectId"] == 104 and move["priority"] > 0:
            handler = "damage"
        elif move["id"] == 57:
            # Diving is unavailable in this single-fighter ruleset.
            handler = "damage"
        elif handler == "weather":
            assert move["id"] in (201, 240, 241, 258)
        elif handler != move["handler"] or handler == "escape":
            handler = "unsupported"
        move.update(handler=handler, supported=handler != "unsupported", sound=move["id"] in traits["soundMoves"])
    for trait in traits["abilities"]:
        if trait["identifier"] in PROFILES:
            trait["effect"] = trait["identifier"].upper().replace("-", "_")
    rules["abilities"] = traits["abilities"]
    by_dex = {x["dexNumber"]: x for x in species}
    level_moves = {x["dexNumber"]: x["learnset"] for x in rules["species"]}
    # PokemonLegality.lineage allows the current stage and ancestors, never descendants.
    for entry in rules["species"]:
        dex = entry["dexNumber"]
        entry["abilities"] = traits["species"][str(dex)]
        lineage = set()
        levels = {}
        while dex:
            assert dex not in lineage
            lineage.add(dex)
            for learn in level_moves[dex]:
                key = learn["moveId"]
                levels[key] = min(levels.get(key, 100), learn["level"])
            dex = by_dex[dex].get("evolvesFrom")
        for key in available:
            if key in moves and lineage.intersection(machines[str(key)]):
                levels[key] = 1
        if entry["dexNumber"] == 235:
            levels.update({key: 1 for key in moves if key not in (165, 166, 448)})
        entry["learnset"] = [dict(level=level, moveId=key, order=0) for key, level in sorted(levels.items())]
    for info in species:
        info.pop("evolvesFrom", None)
    rules["cloudSpecies"] = species
    # One record per line keeps catalog reviews manageable.
    lines = ["{"]
    for key, value in rules.items():
        lines.append(f'  "{key}": ' + (
            '[\n' + ',\n'.join('    ' + json.dumps(x, ensure_ascii=False, separators=(",", ":")) for x in value) + '\n  ]'
            if isinstance(value, list) else json.dumps(value)) + ',')
    lines[-1] = lines[-1][:-1]
    return '\n'.join(lines + ['}', ''])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    if parser.parse_args().check:
        if generate() != OUT.read_text():
            raise SystemExit("Cloud catalog drift. Keep existing published versions immutable.")
    else:
        if OUT.exists():
            raise SystemExit("Do not overwrite a pinned catalog.")
        OUT.write_text(generate())
