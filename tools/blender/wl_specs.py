"""Catalogue of the modelled weapons (phase 2b): the one table that the Blender scripts, the Godot scene builder
(tools/build_weapon_scenes.gd) and the tests (tests/unit/test_phase2b_weapons.gd) all read. `build_weapons.py` writes it as
assets/models/weapons/weapons_catalog.json.

`aabb` is the historical range of the overall size of the object, per Godot axis (x right, y up = long axis, z forward), in
metres. The models are built at the middle of these ranges; the test checks the size of the finished LOD0 against them. The
figures come from the museum and reference works named in `sources` (docs/ASSET_PIPELINE.md 3.7 lists them with the doubts).
`mass_kg` is the mass of the real object, kept as metadata for balancing.
`budget` is the triangle range of LOD0 (ASSET_PIPELINE 3.3); the ammunition is a projectile that a volley of fifty multiplies,
so it has its own, lower budget.
"""
import json
import os

WEAPONS = {
	"arming_sword": {
		"module": "wl_swords", "build": "build_arming", "kind": "sword", "version": "V1",
		"title": "Épée d'armes (Oakeshott XV)", "mass_kg": 1.2, "budget": (2000, 5000),
		"aabb": {"x": (0.14, 0.24), "y": (0.88, 1.06), "z": (0.03, 0.07)},
		"markers": ["Grip", "TraceGuard", "TraceTip"],
		"sources": ["Oakeshott, Records of the Medieval Sword (1991), types XV and XVIII", "Royal Armouries and Wallace Collection catalogues (arming swords, 14th-15th c.)"],
	},
	"longsword": {
		"module": "wl_swords", "build": "build_long", "kind": "sword", "version": "V2",
		"title": "Épée longue (à une main et demie)", "mass_kg": 1.5, "budget": (2000, 5000),
		"aabb": {"x": (0.17, 0.28), "y": (1.05, 1.30), "z": (0.03, 0.07)},
		"markers": ["Grip", "GripOff", "TraceGuard", "TraceTip"],
		"sources": ["Oakeshott, Records of the Medieval Sword (1991), types XVIIIa and XXa", "Royal Armouries (hand-and-a-half swords, 15th c.)"],
	},
	"shield_heater": {
		"module": "wl_shields", "build": "build_heater", "kind": "shield", "version": "V1", "uv2": True,
		"title": "Écu (bouclier en amande), forme à choisir", "mass_kg": 2.6, "budget": (2000, 4000),
		"aabb": {"x": (0.45, 0.62), "y": (0.60, 0.85), "z": (0.05, 0.16)},
		"markers": ["Grip", "ArmStrap", "ShieldCentre"],
		"army_param": "army_color",
		"sources": ["Blair, European Armour; Royal Armouries heater shields (c. 1300-1450)", "Boeheim / Gravett on late heater and kite shields"],
	},
	"shield_round": {
		"module": "wl_shields", "build": "build_round", "kind": "shield", "version": "V1", "uv2": True,
		"title": "Rondache (bouclier rond), forme à choisir", "mass_kg": 2.8, "budget": (2000, 4000),
		"aabb": {"x": (0.50, 0.70), "y": (0.50, 0.70), "z": (0.06, 0.20)},
		"markers": ["Grip", "ArmStrap", "ShieldCentre"],
		"army_param": "army_color",
		"sources": ["Rondaches and bucklers of the 14th-15th c. (Wallace Collection, Metropolitan Museum)", "Gravett and Nicolle on the shields of infantry"],
	},
	"pavise": {
		"module": "wl_shields", "build": "build_pavise", "kind": "shield", "version": "V1", "uv2": True,
		"title": "Pavois de l'arbalétrier (nervure centrale, étai)", "mass_kg": 8.0, "budget": (2000, 4000),
		"aabb": {"x": (0.42, 0.70), "y": (0.95, 1.55), "z": (0.06, 0.80)},
		"markers": ["Grip", "ArmStrap", "ShieldCentre", "GroundContact", "PropFoot"],
		"army_param": "army_color",
		"sources": ["Czech and Italian pavises, 15th c. (Hussite wars, Genoese crossbowmen; Wallace Collection, Royal Armouries)", "Nicolle, Medieval Siege Weapons / The Hussite Wars"],
	},
	"longbow": {
		"module": "wl_bow", "build": "build_longbow", "kind": "bow", "version": "V1",
		"title": "Arc long en if", "mass_kg": 1.0, "budget": (2000, 5000),
		"aabb": {"x": (0.03, 0.09), "y": (1.70, 2.15), "z": (0.10, 0.32)},
		"markers": ["Grip", "NockingPoint", "StringCentre", "ArrowRest", "NockingPointDrawn", "StringCentreDrawn"],
		"shape_keys": ["drawn_71cm"],
		"sources": ["Mary Rose Trust and Hildred (ed.), Weapons of Warre (2011)", "Hardy, The Longbow; Strickland and Hardy, The Great Warbow (2005)"],
	},
	"crossbow": {
		"module": "wl_crossbow", "build": "build_crossbow", "kind": "crossbow", "version": "V1",
		"title": "Arbalète à étrier, noix et détente (15e s., à cranequin)", "mass_kg": 4.8, "budget": (2000, 5000),
		"aabb": {"x": (0.55, 0.90), "y": (0.10, 0.30), "z": (0.65, 0.95)},
		"markers": ["Grip", "GripOff", "Shoulder", "BoltRest", "Nut", "TriggerPoint", "StringCentre", "StringCentreSpanned", "CranequinMount"],
		"shape_keys": ["string_spanned"],
		"sources": ["Payne-Gallwey, The Crossbow (1903)", "Royal Armouries and Wallace Collection (steel crossbows, 15th c.)", "Blackmore, Arms and Armour of the English Crossbow"],
	},
	"cranequin": {
		"module": "wl_crossbow", "build": "build_cranequin", "kind": "accessory", "version": "V1",
		"title": "Cranequin (crémaillère de l'arbalète)", "mass_kg": 2.2, "budget": (1000, 5000),
		"aabb": {"x": (0.05, 0.20), "y": (0.06, 0.25), "z": (0.35, 0.65)},
		"markers": ["Grip", "CranequinMount", "StringHook"],
		"sources": ["Payne-Gallwey, The Crossbow (1903), cranequins of the 15th c.", "Royal Armouries"],
	},
	"arrow_bodkin": {
		"module": "wl_ammo", "build": "build_arrow_bodkin", "kind": "projectile", "version": "V1",
		"title": "Flèche à pointe bodkin", "mass_kg": 0.065, "budget": (300, 1500),
		"aabb": {"x": (0.01, 0.05), "y": (0.01, 0.05), "z": (0.61, 0.86)},
		"markers": ["Nock", "Tip", "CenterOfMass"],
		"sources": ["Mary Rose arrows (61-82 cm, ash, goose-feather fletching), Hildred 2011", "Jessop, Arrowheads from Medieval Sites (1996): bodkin types"],
	},
	"arrow_barbed": {
		"module": "wl_ammo", "build": "build_arrow_barbed", "kind": "projectile", "version": "V1",
		"title": "Flèche à pointe à barbelures", "mass_kg": 0.062, "budget": (300, 1500),
		"aabb": {"x": (0.01, 0.06), "y": (0.01, 0.06), "z": (0.61, 0.86)},
		"markers": ["Nock", "Tip", "CenterOfMass"],
		"sources": ["Mary Rose arrows (61-82 cm), Hildred 2011", "Jessop, Arrowheads from Medieval Sites (1996): barbed broadheads"],
	},
	"bolt": {
		"module": "wl_ammo", "build": "build_bolt", "kind": "projectile", "version": "V1",
		"title": "Carreau d'arbalète", "mass_kg": 0.085, "budget": (300, 1500),
		"aabb": {"x": (0.01, 0.06), "y": (0.01, 0.06), "z": (0.28, 0.45)},
		"markers": ["Nock", "Tip", "CenterOfMass"],
		"sources": ["Payne-Gallwey, The Crossbow (1903): quarrels", "Jessop (1996): square-section quarrel heads"],
	},
	"arrow_bag": {
		"module": "wl_ammo", "build": "build_arrow_bag", "kind": "carrier", "version": "V1",
		"title": "Sac à flèches (lin et cuir) avec ses flèches", "mass_kg": 0.9, "budget": (1000, 4000),
		"aabb": {"x": (0.10, 0.25), "y": (0.40, 0.85), "z": (0.10, 0.25)},
		"markers": ["BeltLoop", "ArrowDraw", "Grip"],
		"sources": ["Hildred 2011 (Mary Rose arrow chests and bags)", "Strickland and Hardy (2005): the archer's equipment"],
	},
	"mace": {
		"module": "wl_melee", "build": "build_mace", "kind": "melee", "version": "V2",
		"title": "Masse à ailettes", "mass_kg": 1.4, "budget": (2000, 5000),
		"aabb": {"x": (0.05, 0.11), "y": (0.45, 0.75), "z": (0.05, 0.11)},
		"markers": ["Grip", "TraceGuard", "TraceTip"],
		"sources": ["Royal Armouries and Metropolitan Museum: flanged maces, c. 1450-1500", "Blair, European Armour"],
	},
	"axe": {
		"module": "wl_melee", "build": "build_axe", "kind": "melee", "version": "V2",
		"title": "Hache d'armes à une main (à barbe)", "mass_kg": 1.3, "budget": (2000, 5000),
		"aabb": {"x": (0.12, 0.30), "y": (0.55, 0.85), "z": (0.03, 0.09)},
		"markers": ["Grip", "TraceGuard", "TraceTip"],
		"sources": ["Royal Armouries and Wallace Collection: one-handed war axes, 14th-15th c.", "Oakeshott, European Weapons and Armour"],
	},
	"spear": {
		"module": "wl_polearms", "build": "build_spear", "kind": "polearm", "version": "V2",
		"title": "Lance d'infanterie (fer à douille et lames)", "mass_kg": 1.8, "budget": (2000, 5000),
		"aabb": {"x": (0.03, 0.10), "y": (1.80, 2.60), "z": (0.03, 0.10)},
		"markers": ["Grip", "GripOff", "TraceGuard", "TraceTip", "Butt"],
		"sources": ["Royal Armouries and Metropolitan Museum: spearheads with langets, 15th c.", "Nicolle / Bradbury on infantry spears and pikes"],
	},
	"halberd": {
		"module": "wl_polearms", "build": "build_halberd", "kind": "polearm", "version": "V2",
		"title": "Hallebarde suisse (15e s.)", "mass_kg": 2.6, "budget": (2000, 5000),
		"aabb": {"x": (0.20, 0.40), "y": (1.60, 2.30), "z": (0.03, 0.09)},
		"markers": ["Grip", "GripOff", "TraceGuard", "TraceTip", "Butt"],
		"sources": ["Swiss halberds of the 15th c. (Swiss National Museum, Landesmuseum Zurich; Royal Armouries)", "Nicolle, Morgarten 1315 / Swiss pikemen and halberdiers"],
	},
}

# Distances (m) at which the levels of detail swap: LOD0 below the first, LOD1 up to the second, LOD2 beyond.
LOD_DISTANCES = {"sword": (5.0, 18.0), "shield": (6.0, 20.0), "bow": (8.0, 25.0), "crossbow": (8.0, 25.0), "accessory": (6.0, 20.0),
	"projectile": (10.0, 30.0), "carrier": (8.0, 25.0), "melee": (5.0, 18.0), "polearm": (8.0, 25.0)}


def write_catalog(path: str) -> None:
	out = {}
	for name, spec in WEAPONS.items():
		entry = {k: v for k, v in spec.items() if k not in ("module", "build")}
		entry["budget"] = list(spec["budget"])
		entry["aabb"] = {axis: list(rng) for axis, rng in spec["aabb"].items()}
		entry["lod_distances"] = list(LOD_DISTANCES[spec["kind"]])
		out[name] = entry
	os.makedirs(os.path.dirname(path), exist_ok=True)
	with open(path, "w", encoding="utf-8") as f:
		json.dump({"units": "metres, kilograms; Godot axes (x right, y up and long axis, z forward)", "weapons": out}, f, indent=1, ensure_ascii=False, sort_keys=True)
		f.write("\n")
