#!/usr/bin/env python3
"""Offline tests for tools/museum_refs.py: licence, date, origin and piece filters.

Run:  python3 -I tools/test_museum_refs.py        (exit code 1 on failure)
The API answers in tools/testdata/museum_refs/ are real responses, cut down to the fields we read.
"""
import copy
import importlib.util
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "testdata", "museum_refs")

spec = importlib.util.spec_from_file_location("museum_refs", os.path.join(HERE, "museum_refs.py"))
mr = importlib.util.module_from_spec(spec)
sys.modules["museum_refs"] = mr
spec.loader.exec_module(mr)

failures: list[str] = []


def check(name: str, cond: bool, detail: str = "") -> None:
    if not cond:
        failures.append(f"{name} {detail}".strip())
        print(f"FAIL {name} {detail}")


def load(name: str) -> dict:
    with open(os.path.join(DATA, name), encoding="utf-8") as f:
        return json.load(f)


def verdict(rec: dict) -> tuple[bool, str]:
    return mr.evaluate(rec)


# ---- Met -----------------------------------------------------------------------------------------
met = load("met_bascinet_public.json")
rec = mr.normalise_met(met)
ok, why = verdict(rec)
check("met public-domain bascinet kept", ok, why)
check("met piece", mr.classify_piece(rec) == "bassinet", str(mr.classify_piece(rec)))
check("met licence text", "isPublicDomain=true" in rec["licence"])
check("met images keep the Met host", all(i["large"].startswith("https://images.metmuseum.org/") for i in rec["images"]))
check("met small url is the web-large copy", "/web-large/" in rec["images"][0]["small"])

closed = copy.deepcopy(met)
closed["isPublicDomain"] = False
ok, why = verdict(mr.normalise_met(closed))
check("met not public domain rejected", not ok and "licence" in why, why)

string_flag = copy.deepcopy(met)
string_flag["isPublicDomain"] = "true"  # a string is not the boolean we require
check("met string flag rejected", not verdict(mr.normalise_met(string_flag))[0])

rights = copy.deepcopy(met)
rights["rightsAndReproduction"] = "© Some Estate"
check("met with rights notice rejected", not verdict(mr.normalise_met(rights))[0])

late = copy.deepcopy(met)
late["objectBeginDate"], late["objectEndDate"] = 1550, 1600
ok, why = verdict(mr.normalise_met(late))
check("met 16th century rejected", not ok and "date" in why, why)

wide = copy.deepcopy(met)
wide["objectBeginDate"], wide["objectEndDate"] = 1400, 1700
check("met wide date range rejected", not verdict(mr.normalise_met(wide))[0])

near = copy.deepcopy(met)
near["objectBeginDate"], near["objectEndDate"] = 1490, 1510  # "ca. 1500" stays inside the tolerance
check("met ca. 1500 kept", verdict(mr.normalise_met(near))[0])

japan = copy.deepcopy(met)
japan["culture"], japan["country"] = "Japanese", "Japan"
ok, why = verdict(mr.normalise_met(japan))
check("met Japanese helmet rejected", not ok and "origine" in why, why)

nowhere = copy.deepcopy(met)
nowhere["culture"] = nowhere["country"] = nowhere["region"] = nowhere["city"] = ""
check("met unknown origin rejected", not verdict(mr.normalise_met(nowhere))[0])

noimg = copy.deepcopy(met)
noimg["primaryImage"], noimg["additionalImages"] = "", []
check("met without image rejected", not verdict(mr.normalise_met(noimg))[0])

evil = copy.deepcopy(met)
evil["primaryImage"] = "http://evil.example/x.jpg"
evil["additionalImages"] = ["https://evil.example/y.jpg"]
check("met foreign image hosts dropped", mr.normalise_met(evil)["images"] == [])

# ---- Cleveland -----------------------------------------------------------------------------------
cma = load("cleveland_backplate_cc0.json")
rec = mr.normalise_cleveland(cma)
ok, why = verdict(rec)
check("cleveland CC0 gothic backplate kept", ok, why)
check("cleveland piece", mr.classify_piece(rec) == "dossiere", str(mr.classify_piece(rec)))
check("cleveland has the alternate view", len(rec["images"]) == 2, str(len(rec["images"])))

for status in ("Copyrighted", "Public Domain", "", None):
    c = copy.deepcopy(cma)
    c["share_license_status"] = status
    check(f"cleveland status {status!r} rejected", not verdict(mr.normalise_cleveland(c))[0])

c = copy.deepcopy(cma)
c["copyright"] = "© Someone"
check("cleveland with copyright note rejected", not verdict(mr.normalise_cleveland(c))[0])

c = copy.deepcopy(cma)
c["creation_date_earliest"], c["creation_date_latest"] = 1500, 1599  # "1500s"
check("cleveland 1500s rejected", not verdict(mr.normalise_cleveland(c))[0])

c = copy.deepcopy(cma)
c["culture"] = ["Europe", "India"]
check("cleveland Europe+India rejected", not verdict(mr.normalise_cleveland(c))[0])

c = copy.deepcopy(cma)
c["images"]["web"]["url"] = "https://evil.example/a.jpg"
c["alternate_images"] = []
check("cleveland foreign image host dropped", not verdict(mr.normalise_cleveland(c))[0])

# ---- Rijksmuseum ---------------------------------------------------------------------------------
obj = load("rijks_helmet_object.json")
visual = load("rijks_helmet_visual.json")
digital = ["https://iiif.micr.io/nEvPv/full/max/0/default.jpg"]
rec = mr.normalise_rijks(obj, visual, digital)
check("rijks Edo helmet: PD licence read from the VisualItem", rec["licence_ok"])
check("rijks date parsed", (rec["date_begin"], rec["date_end"]) == (1600, 1868), str((rec["date_begin"], rec["date_end"])))
ok, why = verdict(rec)
check("rijks Japanese 1600-1868 helmet rejected", not ok and "date" in why, why)

eu = copy.deepcopy(obj)
span = eu["produced_by"]["timespan"]
span["begin_of_the_begin"], span["end_of_the_end"] = "1400-01-01T00:00:00Z", "1450-12-31T23:59:59Z"
eu["produced_by"]["part"] = [{"referred_to_by": [{"content": "anonymous, Italy", "language": [{"id": "http://vocab.getty.edu/aat/300388277"}]}]}]
rec = mr.normalise_rijks(eu, visual, digital)
check("rijks italian 1400-1450 helmet kept", verdict(rec)[0], verdict(rec)[1])
check("rijks IIIF urls built", rec["images"] and rec["images"][0]["small"].startswith("https://iiif.micr.io/nEvPv/full/"))

no_rights = copy.deepcopy(visual)
no_rights["subject_to"] = []
check("rijks without rights rejected", not verdict(mr.normalise_rijks(eu, no_rights, digital))[0])
check("rijks without VisualItem rejected", not verdict(mr.normalise_rijks(eu, None, digital))[0])
nc = copy.deepcopy(visual)
nc["subject_to"] = [{"type": "Right", "classified_as": [{"id": "https://creativecommons.org/licenses/by-nc/4.0/"}]}]
check("rijks CC BY-NC rejected", not verdict(mr.normalise_rijks(eu, nc, digital))[0])
check("rijks CC0 accepted", verdict(mr.normalise_rijks(eu, load("rijks_helmet_visual.json"), digital))[0])

# ---- piece classification --------------------------------------------------------------------------
CASES = {
    "Bascinet": "bassinet", "Great Bascinet with aventail": "bassinet", "Sallet": "salade", "Closed Sallet": "salade",
    "Armet à Rondelle": "armet", "Kettle Hat (War Hat)": "chapel-de-fer", "War Hat (or Kettle Hat)": "chapel-de-fer",
    "Great Helm": "grand-heaume", "Barbute": "barbute", "Gothic Breastplate": "plastron", "Gothic Backplate": "dossiere",
    "Brigandine": "brigandine", "Body Guard (Brigandine)": "brigandine", "Fauld": "faltes", "Pair of Tassets": "faltes",
    "Pauldron": "epauliere", "Rerebrace": "arriere-bras", "Couter": "cubitiere", "Vambrace": "avant-bras",
    "Gothic Mitten Gauntlet": "gantelet", "Cuisse": "cuissot", "Poleyn": "genouillere", "Greave": "greve",
    "Sabaton": "soleret", "Pavise": "pavois", "Buckler": "rondache", "Shield": "ecu", "Armor": "harnois-complet",
    "Hauberk": "maille", "Sword": "epee", "Dagger": "dague", "Halberd": "arme-d-hast", "Crossbow": "arbalete",
    "Gothic Bevor": "gorgerin", "Forearm Defense (Vambrace)": "avant-bras", "Upper Arm Defense (Rerebrace)": "arriere-bras",
    "Pair of Arm Defenses": "bras-complet", "Lower Plate of a Bascinet": "fragment", "Backplate from a Brigandine": "fragment", "Brigandine Plate": "fragment", "Escutcheon": None,
    "Right Breastplate from a Brigandine": "fragment", "Right Half of Brigandine Breastplate": "fragment", "Body Guard (Brigandine)": "brigandine", "Part of a Forearm Defense (Vambrace)": "fragment",
    "Visor for a Bascinet": "casque-autre", "Breastplate from a Suit of Armor": "plastron", "Gauntlet for the Right Hand": "gantelet", "Pollaxe": "arme-d-hast", "Tournament Helm": "casque-autre",
}
for title, want in CASES.items():
    got = mr.classify_piece({"title": title, "classification": ""})
    check(f"piece of {title!r}", got == want, f"got {got}, wanted {want}")
for title in ("Badge or Harness Pendant", "Parade Saddle", "Pair of Rowel Spurs", "Tile, with helmeted knight on horseback",
              "Noble: Edward III Standing in Ship with Shield", "Tomb Effigy of a Knight in Gothic Armor",
              "Glass Fragment with Soldiers in Armor",
              "The Small Playing Cards: Helmets"):
    check(f"{title!r} is not a piece", mr.classify_piece({"title": title, "classification": "Arms and Armor"}) is None)
check("coin classified object is not a piece", mr.classify_piece({"title": "Ryal: Edward IV in Ship with a Shield", "classification": "Coin"}) is None)
check("stained glass shield is not a piece", mr.classify_piece({"title": "Heraldic Shield", "classification": "Shield / Glass-Stained"}) is None)
check("department label alone is not a harness", mr.classify_piece({"title": "Mystery", "classification": "Arms and Armor"}) is None)
check("composite title", mr.is_composite({"title": "Gothic Breastplate and Taces"}))
check("composite arm title", mr.is_composite({"title": "Upper Arm Defense (Rerebrace) and Elbow Defense (Couter)"}))
check("backplate from a brigandine is one piece", not mr.is_composite({"title": "Backplate from a Brigandine"}))
check("pavise is not a composite of shield names", not mr.is_composite({"title": "Shield (Pavise)"}))
check("single piece is not composite", not mr.is_composite({"title": "Gothic Breastplate"}))
check("unknown object has no piece", mr.classify_piece({"title": "Banner", "classification": "Textile"}) is None)
check("Tripo folders cover the five groups", set(mr.TRIPO_GROUPS) == {"tete", "tronc", "bras", "jambes", "a_part"})
check("every Tripo piece has a folder name", all(mr.PIECE_INFO[p]["folder"] for g in mr.TRIPO_GROUPS.values() for p in g))

# ---- text safety ---------------------------------------------------------------------------------
check("csv formula guard", mr.csv_safe("=cmd()").startswith("'"))
check("control characters removed", "\x00" not in mr.clean_text("a\x00b\nc") and "\n" not in mr.clean_text("a\nb"))
check("accession file name", mr.safe_name("../../etc/passwd") == "etc_passwd", mr.safe_name("../../etc/passwd"))
check("http refused", not mr.allowed_url("http://images.metmuseum.org/a.jpg"))
check("foreign host refused", not mr.allowed_url("https://evil.example/a.jpg"))
check("museum host accepted", mr.allowed_url("https://images.metmuseum.org/a.jpg"))

# ---- image heuristics (needs Pillow and numpy) -----------------------------------------------------
try:
    import tempfile
    from PIL import Image, ImageDraw

    with tempfile.TemporaryDirectory() as tmp:
        good = Image.new("RGB", (600, 700), (200, 200, 200))
        ImageDraw.Draw(good).ellipse([180, 200, 420, 520], fill=(60, 60, 70))
        good.save(os.path.join(tmp, "good.jpg"))
        two = Image.new("RGB", (600, 700), (200, 200, 200))
        d = ImageDraw.Draw(two)
        d.ellipse([40, 200, 240, 500], fill=(60, 60, 70))
        d.ellipse([360, 200, 560, 500], fill=(60, 60, 70))
        two.save(os.path.join(tmp, "two.jpg"))
        cut = Image.new("RGB", (600, 700), (200, 200, 200))
        ImageDraw.Draw(cut).rectangle([100, 100, 599, 699], fill=(60, 60, 70))
        cut.save(os.path.join(tmp, "cut.jpg"))
        busy = Image.effect_noise((600, 700), 80).convert("RGB")
        busy.save(os.path.join(tmp, "busy.jpg"))
        rate = lambda n, p="bassinet": mr.rate_image(mr.analyse_image(os.path.join(tmp, n)), p)
        check("one isolated piece is good", rate("good.jpg")[0], rate("good.jpg")[1])
        check("two pieces are not good", not rate("two.jpg")[0], rate("two.jpg")[1])
        check("cropped piece is not good", not rate("cut.jpg")[0], rate("cut.jpg")[1])
        check("busy background is not good", not rate("busy.jpg")[0], rate("busy.jpg")[1])
        check("complete harness is reference only", not rate("good.jpg", "harnois-complet")[0])
except ImportError as err:
    print(f"image heuristics skipped: {err}")

if failures:
    print(f"{len(failures)} failure(s)")
    sys.exit(1)
print("museum_refs tests: OK")
