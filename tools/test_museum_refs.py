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
from PIL import Image  # noqa: E402  (Pillow is needed by the main() tests)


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
check("met licence text", rec["licence"].startswith("CC0") and "isPublicDomain=true" in rec["licence"], rec["licence"])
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
rec = mr.normalise_rijks(obj, [(visual, digital)])
check("rijks Edo helmet: PD licence read from the VisualItem", rec["licence_ok"])
check("rijks date parsed", (rec["date_begin"], rec["date_end"]) == (1600, 1868), str((rec["date_begin"], rec["date_end"])))
ok, why = verdict(rec)
check("rijks Japanese 1600-1868 helmet rejected", not ok and "date" in why, why)

eu = copy.deepcopy(obj)
span = eu["produced_by"]["timespan"]
span["begin_of_the_begin"], span["end_of_the_end"] = "1400-01-01T00:00:00Z", "1450-12-31T23:59:59Z"
eu["produced_by"]["part"] = [{"referred_to_by": [{"content": "anonymous, Italy", "language": [{"id": "http://vocab.getty.edu/aat/300388277"}]}]}]
rec = mr.normalise_rijks(eu, [(visual, digital)])
check("rijks italian 1400-1450 helmet kept", verdict(rec)[0], verdict(rec)[1])
check("rijks IIIF urls built", rec["images"] and rec["images"][0]["small"].startswith("https://iiif.micr.io/nEvPv/full/"))

no_rights = copy.deepcopy(visual)
no_rights["subject_to"] = []
check("rijks without rights rejected", not verdict(mr.normalise_rijks(eu, [(no_rights, digital)]))[0])
check("rijks without VisualItem rejected", not verdict(mr.normalise_rijks(eu, [(None, digital)]))[0])
nc = copy.deepcopy(visual)
nc["subject_to"] = [{"type": "Right", "classified_as": [{"id": "https://creativecommons.org/licenses/by-nc/4.0/"}]}]
check("rijks CC BY-NC rejected", not verdict(mr.normalise_rijks(eu, [(nc, digital)]))[0])
check("rijks CC0 accepted", verdict(mr.normalise_rijks(eu, [(load("rijks_helmet_visual.json"), digital)]))[0])

# ---- Rijksmuseum: rights judged per VisualItem -------------------------------------------------------
PD = "https://creativecommons.org/publicdomain/mark/1.0/"
CC0 = "https://creativecommons.org/publicdomain/zero/1.0/"
COPY = "https://rightsstatements.org/vocab/InC/1.0/"


def visual_with(*rights: str) -> dict:
    return {"id": "x", "type": "VisualItem", "subject_to": [{"type": "Right", "classified_as": [{"id": r}]} for r in rights]}


two = mr.normalise_rijks(eu, [(visual_with(COPY), ["https://iiif.micr.io/AAAA/full/max/0/default.jpg"]),
                              (visual_with(PD), ["https://iiif.micr.io/BBBB/full/max/0/default.jpg"])])
check("rijks: object kept through its public-domain item", two["licence_ok"])
check("rijks: only the images of the passing item are kept", len(two["images"]) == 1 and "/BBBB/" in two["images"][0]["small"],
      str(two["images"]))
check("rijks: licence label says Public Domain Mark", "Public Domain Mark" in two["licence"], two["licence"])
only_bad = mr.normalise_rijks(eu, [(visual_with(COPY), ["https://iiif.micr.io/AAAA/full/max/0/default.jpg"])])
check("rijks: in-copyright item rejected", not only_bad["licence_ok"] and not only_bad["images"])
mixed = mr.normalise_rijks(eu, [(visual_with(COPY, PD), ["https://iiif.micr.io/AAAA/full/max/0/default.jpg"])])
check("rijks: item with a restrictive right next to PD is rejected", not mixed["licence_ok"])
cc0 = mr.normalise_rijks(eu, [(visual_with(CC0), ["https://iiif.micr.io/CCCC/full/max/0/default.jpg"])])
check("rijks: CC0 label", "CC0 1.0" in cc0["licence"], cc0["licence"])

# ---- Met rights field --------------------------------------------------------------------------------
note = copy.deepcopy(met)
note["rightsAndReproduction"] = "Image courtesy of a lender"
check("met: any rights notice rejects the object", not verdict(mr.normalise_met(note))[0])

# ---- output folder guard ---------------------------------------------------------------------------
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    repo = os.path.join(tmp, "repo")
    os.makedirs(os.path.join(repo, "tools"))
    os.makedirs(os.path.join(repo, "docs"))
    subprocess.run(["git", "init", "-q", repo], check=True)
    with open(os.path.join(repo, ".gitignore"), "w") as f:
        f.write("/ignored_out/\n")
    outside = os.path.join(tmp, "elsewhere")
    os.makedirs(outside)
    check("guard: folder outside the repo accepted", mr.check_out_dir(os.path.join(outside, "m"), repo)[0])
    check("guard: <repo>/scratchpad accepted", mr.check_out_dir(os.path.join(repo, "scratchpad", "refs", "museum"), repo)[0])
    check("guard: git-ignored folder accepted", mr.check_out_dir(os.path.join(repo, "ignored_out", "m"), repo)[0])
    check("guard: tracked folder refused", not mr.check_out_dir(os.path.join(repo, "docs", "m"), repo)[0])
    check("guard: repo root refused", not mr.check_out_dir(repo, repo)[0])
    link = os.path.join(outside, "link")
    os.symlink(os.path.join(repo, "docs"), link)
    check("guard: symlink into the repo refused", not mr.check_out_dir(os.path.join(link, "m"), repo)[0])
    link2 = os.path.join(repo, "scratchpad_link")
    os.symlink(outside, link2)
    check("guard: symlink out of the repo accepted", mr.check_out_dir(link2, repo)[0])
    # the repo itself reached through a symlink
    alias = os.path.join(tmp, "alias")
    os.symlink(repo, alias)
    check("guard: repo reached by a symlink refused", not mr.check_out_dir(os.path.join(alias, "docs"), os.path.join(alias, "tools", ".."))[0])

# ---- HTTP layer: 404 marker, redirect guard, failure streak, cache names --------------------------------
class FakeResp:
    def __init__(self, body=b"{}", url="https://collectionapi.metmuseum.org/x", ctype="application/json"):
        self._body, self._url = body, url
        self.headers = {"Content-Type": ctype}

    def read(self, n=-1):
        return self._body

    def geturl(self):
        return self._url

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


class FakeOpener:
    def __init__(self, behaviour):
        self.behaviour, self.calls = behaviour, 0

    def open(self, req, timeout=0):
        self.calls += 1
        return self.behaviour(req)


import urllib.error


def http_error(code, url="https://collectionapi.metmuseum.org/x"):
    return urllib.error.HTTPError(url, code, "x", {}, None)


with tempfile.TemporaryDirectory() as tmp:
    h = mr.Http(tmp, 0.0)
    h.opener = FakeOpener(lambda req: (_ for _ in ()).throw(http_error(404)))
    got = h.get_json("https://collectionapi.metmuseum.org/public/collection/v1/objects/1", "met/obj_1", missing_ok=True)
    check("404 on an object is remembered", got == {"_missing": True} and os.path.exists(os.path.join(tmp, "api", "met", "obj_1.json")))
    calls = h.opener.calls
    h.get_json("https://collectionapi.metmuseum.org/public/collection/v1/objects/1", "met/obj_1", missing_ok=True)
    check("a remembered 404 is not asked again", h.opener.calls == calls)
    try:
        h.get_json("https://collectionapi.metmuseum.org/search", "met/search_x")
        check("404 on a search page is an error", False)
    except urllib.error.HTTPError:
        pass

    h = mr.Http(tmp, 0.0)
    mr.time.sleep = lambda s: None  # no waiting in tests
    h.opener = FakeOpener(lambda req: (_ for _ in ()).throw(http_error(403)))
    aborted = False
    for n in range(20):
        try:
            h.get_json("https://collectionapi.metmuseum.org/o/%d" % n, "met/obj_f%d" % n)
        except mr.Aborted:
            aborted = True
            break
        except urllib.error.HTTPError:
            pass
    check("a host answering 403 to everything stops after a few objects", aborted and n <= mr.MAX_FAIL_STREAK, str(n))
    check("the other hosts are not stopped", h.streak.get("images.metmuseum.org", 0) == 0)

    h = mr.Http(tmp, 0.0)
    ok_body = lambda req: FakeResp(b'{"a": 1}')
    h.opener = FakeOpener(ok_body)
    h.streak["collectionapi.metmuseum.org"] = mr.MAX_FAIL_STREAK - 1
    h.get_json("https://collectionapi.metmuseum.org/ok", "met/obj_ok")
    check("a success resets the failure streak", h.streak["collectionapi.metmuseum.org"] == 0)

handler = mr.GuardedRedirects()
req = mr.urllib.request.Request("https://images.metmuseum.org/a.jpg")
try:
    handler.redirect_request(req, None, 302, "Found", {}, "https://evil.example/steal")
    check("redirect to a foreign host refused before following", False)
except urllib.error.URLError:
    pass
try:
    handler.redirect_request(req, None, 302, "Found", {}, "http://images.metmuseum.org/a.jpg")
    check("redirect to http refused", False)
except urllib.error.URLError:
    pass
check("redirect to an allowed host accepted", handler.redirect_request(req, None, 302, "Found", {}, "https://images.metmuseum.org/b.jpg") is not None)
check("spaces in a Met file name are encoded", mr.quote_url("https://images.metmuseum.org/CRDImages/aa/web-large/A&A04.3.237 mark.jpg").endswith("A&A04.3.237%20mark.jpg"))
check("existing %XX is not encoded twice", "%2520" not in mr.quote_url("https://images.metmuseum.org/a%20b.jpg"))
with tempfile.TemporaryDirectory() as tmp:
    h = mr.Http(tmp, 0.0)
    h.opener = FakeOpener(lambda req: (_ for _ in ()).throw(ValueError("bad url")))
    for n in range(10):
        try:
            h.get_json("https://images.metmuseum.org/x%d" % n, "met/obj_v%d" % n)
        except ValueError:
            pass
    check("a local ValueError never counts against the host", h.streak.get("images.metmuseum.org", 0) == 0)
key = mr.cache_key("search", "../../etc/passwd", "x" * 500)
check("cache names are safe and bounded", "/" not in key and ".." not in key and len(key) <= 150, key)

# ---- collectors: a failing object is a failure, 404 is not -----------------------------------------------
class FakeHttp:
    """Stands in for Http: answers come from a dict, an Exception value is raised."""

    def __init__(self, answers):
        self.answers, self.limit, self.requests = answers, 0, 0

    def get_json(self, url, cache_name, headers=None, missing_ok=False):
        value = self.answers.get(url)
        if value is None and missing_ok:
            return {"_missing": True}
        if isinstance(value, Exception):
            raise value
        if value is None:
            raise urllib.error.HTTPError(url, 404, "nf", {}, None)
        return value


silent = lambda msg: None
mr.met_object_ids = lambda http, log: [23239, 5, 6]  # three ids, whatever the search says
base = mr.MET_API + "/v1/objects/"
fake = FakeHttp({base + "23239": met, base + "5": urllib.error.URLError("boom"), base + "6": None})
records, problems = mr.collect_met(fake, silent)
check("met collector: the good object is read", [r["object_id"] for r in records] == ["23239"], str(records))
check("met collector: a network error is reported, a 404 is not", len(problems) == 1 and "Met 5" in problems[0], str(problems))
fake = FakeHttp({base + "23239": met, base + "5": met, base + "6": met})
check("met collector: no problem when all answers are fine", mr.collect_met(fake, silent)[1] == [])

search = mr.RIJKS_SEARCH + "?type=armor"
ids = ["https://id.rijksmuseum.nl/1", "https://id.rijksmuseum.nl/2", "https://id.rijksmuseum.nl/3"]
answers = {mr.RIJKS_SEARCH + "?type=" + k: {"orderedItems": []} for k in mr.RIJKS_TYPES}
answers[search] = {"orderedItems": [{"id": i} for i in ids]}
answers[ids[0]] = eu
answers[ids[1]] = urllib.error.URLError("down")
records, problems = mr.collect_rijks(FakeHttp(answers), silent)
check("rijks collector: one failing object does not stop the museum", len(records) == 1 and len(problems) == 1, f"{len(records)} {problems}")
check("rijks collector: a missing object (404) is skipped silently", all("/3" not in p and "3:" not in p for p in problems))

# ---- main: a failure never empties the outputs ------------------------------------------------------------
with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, "out")
    cma_rec = mr.normalise_cleveland(cma)
    mr.save_records(os.path.join(out, "cache"), "cleveland", [cma_rec])
    for i in range(len(cma_rec["images"])):
        path = os.path.join(out, "images", "cma", mr.image_file_name(cma_rec, i))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        Image.new("RGB", (500, 600), (200, 200, 200)).save(path)

    # a Met collector that works but finds nothing: Cleveland must stay in the table
    mr.COLLECTORS["met"] = ("Met", lambda http, log: ([], []))
    code = mr.main([out, "--museums", "met", "--no-large"])
    rows = open(os.path.join(out, "table.csv"), encoding="utf-8").read().splitlines() if os.path.exists(os.path.join(out, "table.csv")) else []
    check("--museums met keeps the other museums' rows", code == 0 and len(rows) == 1 + len(cma_rec["images"]), f"code {code}, {len(rows)} rows")
    before = open(os.path.join(out, "table.csv"), encoding="utf-8").read()

    # a Met collector that fails: exit code 1, table untouched, the previous Met records are not lost
    mr.COLLECTORS["met"] = ("Met", lambda http, log: ([], ["Met 7: boom"]))
    code = mr.main([out, "--museums", "met", "--no-large"])
    check("a failed collector gives a non-zero exit code", code == 1, str(code))
    check("a failed collector leaves the table as it was", open(os.path.join(out, "table.csv"), encoding="utf-8").read() == before)
    check("the failure is written in SKIPPED.md", "Met" in open(os.path.join(out, "SKIPPED.md"), encoding="utf-8").read())

    def explode(http, log):
        raise urllib.error.URLError("search page missing")

    mr.COLLECTORS["met"] = ("Met", explode)
    code = mr.main([out, "--museums", "met", "--no-large"])
    check("a collector that raises gives a non-zero exit code and keeps the outputs", code == 1 and open(os.path.join(out, "table.csv"), encoding="utf-8").read() == before)

    # first read of a museum that fails with nothing stored: nothing is written at all
    fresh = os.path.join(tmp, "fresh")
    code = mr.main([fresh, "--museums", "met", "--no-large"])
    check("failure with nothing stored writes no table", code == 1 and not os.path.exists(os.path.join(fresh, "table.csv")))

    # the licence column in the Tripo index
    mr.COLLECTORS["met"] = ("Met", lambda http, log: ([], []))
    mr.main([out, "--museums", "met", "--no-large"])
    header = open(os.path.join(out, "pour_tripo", "INDEX.csv"), encoding="utf-8").readline()
    check("Tripo index has a licence column", "licence_verifiee" in header, header)
    check("Tripo index carries the verified licence", "CC0 (Cleveland" in open(os.path.join(out, "pour_tripo", "INDEX.csv"), encoding="utf-8").read())

    # --limit refuses a folder that already holds outputs
    check("--limit refuses a used folder", mr.main([out, "--museums", "met", "--limit", "3"]) == 2)
    # a folder inside the repository that git does not ignore is refused with code 2
    check("tracked folder refused by main", mr.main([os.path.join(HERE, "..", "docs", "refs_test"), "--museums", "met"]) == 2)

# ---- file names and duplicate detection -------------------------------------------------------------------
a1 = {"accession": "29.150.1", "object_id": "10", "code": "met"}
a2 = {"accession": "29.150.1", "object_id": "11", "code": "met"}
check("same inventory number, different objects: different files", mr.image_file_name(a1, 0) != mr.image_file_name(a2, 0))
b1 = {"accession": "A/B", "object_id": "1", "code": "met"}
b2 = {"accession": "A_B", "object_id": "2", "code": "met"}
check("look-alike inventory numbers: different files", mr.image_file_name(b1, 0) != mr.image_file_name(b2, 0))

def row(n, oid, h):
    return {"number": n, "code": "met", "object_id": oid, "piece": "bassinet", "tripo": "bonne", "date_priority": 0.0,
            "metrics": ({"dhash": h, "bg_ratio": 1, "width": 800, "height": 800} if h is not None else {"bg_ratio": 1, "width": 800, "height": 800})}

no_hash = [row(1, "a", None), row(2, "b", None), row(3, "c", None)]
check("photos without a hash are not duplicates of each other", len(mr.pick_tripo(no_hash, 10)["bassinet"]) == 3)
mixed_hash = [row(1, "a", 0b1010), row(2, "b", None), row(3, "c", 0b1010)]
check("a missing hash is skipped, a real duplicate is still caught", [r["number"] for r in mr.pick_tripo(mixed_hash, 10)["bassinet"]] == [1, 2])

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
