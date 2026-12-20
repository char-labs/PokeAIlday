#!/usr/bin/env python3
"""Writes apps/windows/data/catalog-v1.json from the macOS PetDomain catalog: only what the Windows pet reads
(species stats, learnsets, abilities, gender rates, level evolutions, natures, level-up moves). Run it after the macOS catalog changes."""
import json
import pathlib
import re

root = pathlib.Path(__file__).resolve().parents[3]
domain = root / "apps/macos/Projects/Domains/Pet/Domain"
resources = domain / "Resources"

swift = (domain / "Sources/LocalMoveCatalog.swift").read_text()
moves_json = json.loads(re.search(r'static let json = #"""\n(.*?)\n"""#', swift, re.S).group(1))
species = json.loads((resources / "local-species-v1.json").read_text())
battle = json.loads((resources / "local-battle-v1.json").read_text())
abilities = json.loads((resources / "local-abilities-v1.json").read_text())
metadata = json.loads((resources / "local-ability-metadata.json").read_text())
experience = json.loads((resources / "local-battle-experience-v1.json").read_text())
descriptions = json.loads((resources / "local-ability-descriptions-ko.json").read_text())["descriptions"]
english = json.loads((resources / "game-text-en.json").read_text())
display = (domain / "Sources/PokemonDisplayName.swift").read_text()
korean_species = re.search(r'private static let korean = "([^"]*)"', display).group(1).split(" ")
natures_swift = (domain / "Sources/NatureDisplayName.swift").read_text()
korean_natures = dict(re.findall(r'"(\w+)": "([^"]+)"', natures_swift))
growth = {s["dexNumber"]: s["growthRate"] for s in experience["species"]}
kanto = (domain / "Sources/KantoSpecies.swift").read_text()
# `KantoSpecies.levelEvolutions`: target dex and minimum level.
level_evolutions = {
    int(source): [int(target), int(level)]
    for source, target, level in re.findall(r"(\d+): \.init\(targetDexNumber: (\d+), minimumLevel: (\d+)\)", kanto)
}

types = {s["dexNumber"]: s["types"] for s in battle["species"]}
learnsets = {s["dexNumber"]: [[e["level"], e["moveId"]] for e in s["learnset"]] for s in moves_json["species"]}
# `LocalMoveCatalog.data`: #1-151 keep the inline learnsets; #152-251 come from local-battle-v1.json.
learnsets |= {s["dexNumber"]: [[e["level"], e["moveId"]] for e in s["learnset"]] for s in battle["species"] if s["dexNumber"] > 151}
kanto_move_ids = {m["moveId"] for m in moves_json["moves"]}
johto_moves = [
    {"moveId": m["id"], "name": m["name"], "displayName": m["displayName"], "type": m["type"],
     "damageClass": m["damageClass"], "power": m["power"], "pp": m["pp"]}
    for m in sorted(battle["moves"], key=lambda m: m["id"]) if m["id"] not in kanto_move_ids
]
learned = {m for l in learnsets.values() for _, m in l}

catalog = {
    "species": [
        {
            "dex": s["dexNumber"],
            "name": s["name"],
            "korean": korean_species[s["dexNumber"] - 1],
            "growth": growth[s["dexNumber"]],
            "base": s["baseStats"],
            "types": types[s["dexNumber"]],
            "learnset": learnsets.get(s["dexNumber"], []),
            "abilities": [[a["slot"], a["abilityId"]] for a in abilities["species"].get(str(s["dexNumber"]), [])],
            "gender_rate": metadata["genderRates"].get(str(s["dexNumber"]), -1),
            "evolution": level_evolutions.get(s["dexNumber"]),
            # PokeAPI `evolves_from_species_id`: `PokemonLegality.lineage` follows it.
            "evolves_from": s.get("evolvesFrom"),
        }
        for s in species["species"]
    ],
    # Identifier, raised stat, lowered stat, Korean name, English name.
    "natures": [
        [n["name"], n["increasedStat"], n["decreasedStat"], korean_natures[n["name"]], english["natures"][n["name"]]]
        for n in species["natures"]
    ],
    "growth_tables": experience["growthTables"],
    "moves": [
        {k: m.get(k) for k in ("moveId", "name", "displayName", "type", "damageClass", "power", "pp")}
        | {"english": english["moves"].get(str(m["moveId"]), {}).get("name", m["name"])}
        for m in moves_json["moves"] + johto_moves
        if m["moveId"] in learned
    ],
    "abilities": [
        {
            "id": a["id"],
            "identifier": a["identifier"],
            "name": a["displayName"],
            "description": descriptions.get(str(a["id"]), ""),
            "english": english["abilities"].get(str(a["id"]), {}).get("name", a["displayName"]),
            "english_description": english["abilities"].get(str(a["id"]), {}).get("description", ""),
        }
        for a in abilities["abilities"]
    ],
}
out = root / "apps/windows/data/catalog-v1.json"
out.write_text(json.dumps(catalog, ensure_ascii=False, separators=(",", ":")) + "\n")
print(out, out.stat().st_size)
