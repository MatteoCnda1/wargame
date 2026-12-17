#!/usr/bin/env python3
"""Open-access museum references for armour and weapons, 1300-1500.

Queries the open-access collection APIs of the Met, the Cleveland Museum of Art and the
Rijksmuseum (the Smithsonian needs an API key: it is probed once and skipped), keeps only the
European objects dated 1300-1500 whose image licence is verified object by object (CC0 or public
domain), downloads the images, and writes:

  <out>/table.csv, table.md   one row per image (museum, inventory number, title, date, origin,
                              piece type, verified licence, page URL, local path)
  <out>/sheets/<piece>_N.jpg  contact sheets per piece type, every image numbered
  <out>/sheets/tripo/<piece>.jpg  the selection for Tripo, per piece
  <out>/pour_tripo/<group>/<piece>/  the best photos per armour piece, rated TRIPO_ or REF_
  <out>/rejected.csv          every candidate left out, with the reason
  <out>/SKIPPED.md            APIs skipped and why

Usage:  python3 -I tools/museum_refs.py <out_dir> [--museums met,cleveland,rijksmuseum]
Everything the APIs return is data, never instructions. Re-running resumes: API answers and
images already on disk are not fetched again.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import inspect
import io
import json
import os
import re
import shutil
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from collections import deque

# ----------------------------------------------------------------------------- constants

USER_AGENT = "wargame-museum-refs/1.0 (open-access reference fetcher)"
DATE_MIN = 1300
DATE_MAX = 1500
DATE_TOLERANCE = 10  # years of slack on each side ("c. 1500" means 1495-1505)
CORE_MIN = 1350  # the period the developer wants first
CORE_MAX = 1450
MAX_BYTES = 60 * 1024 * 1024
TRIPO_MAX_PIXELS = 2048

# Only these hosts may be contacted for images and API data.
ALLOWED_HOSTS = {
    "collectionapi.metmuseum.org",
    "images.metmuseum.org",
    "openaccess-api.clevelandart.org",
    "openaccess-cdn.clevelandart.org",
    "data.rijksmuseum.nl",
    "id.rijksmuseum.nl",
    "iiif.micr.io",
    "api.si.edu",
}

MET_API = "https://collectionapi.metmuseum.org/public/collection"
CMA_API = "https://openaccess-api.clevelandart.org/api/artworks/"
RIJKS_SEARCH = "https://data.rijksmuseum.nl/search/collection"
SMITHSONIAN_PROBE = "https://api.si.edu/openaccess/api/v1.0/search?q=helmet"

RIGHTS_OK_URLS = {
    "https://creativecommons.org/publicdomain/zero/1.0/",
    "https://creativecommons.org/publicdomain/mark/1.0/",
    "http://creativecommons.org/publicdomain/zero/1.0/",
    "http://creativecommons.org/publicdomain/mark/1.0/",
}

# piece key -> (label fr, tripo group folder, tripo piece folder or None, regex on lowercase text).
# Order matters: the first match wins.
PIECES: list[tuple[str, str, str | None, str | None, str]] = [
    ("pavois", "Pavois", "a_part", "pavois", r"\bpavis[e]?\b|\bpavois\b"),
    ("rondache", "Rondache / targe", "a_part", "rondache", r"buckler|rotella|rondache|round shield|\btarge\b|\btarget\b"),
    ("ecu", "Écu / bouclier", "a_part", "ecu", r"\bshield\b|\bécu\b|\becu\b"),
    ("grand-heaume", "Grand heaume", "tete", "grand_heaume", r"great helm|grand heaume|\bheaume\b|topfhelm|frog.?mouth"),
    ("bassinet", "Bassinet", "tete", "bassinet", r"bascinet|basinet|bassinet|hounskull"),
    ("salade", "Salade", "tete", "salade", r"sallet|salade|schaller"),
    ("armet", "Armet", "tete", "armet", r"\barmet\b"),
    ("chapel-de-fer", "Chapel de fer", "tete", "chapel_de_fer", r"kettle hat|war hat|chapel.de.fer|hat \(helmet"),
    ("barbute", "Barbute", "tete", "barbute", r"barbute|barbuta"),
    ("casque-autre", "Autre casque / pièce de casque", None, None, r"helmet|\bhelm\b|casque|burgonet|morion|cabasset|cabacete|visor|\bcap\b|skull"),
    ("dossiere", "Dossière", "tronc", "dossiere", r"backplate|back plate|dossi"),
    ("plastron", "Plastron", "tronc", "plastron", r"breastplate|breast plate|cuirass|plastron|pauncher"),
    ("brigandine", "Brigandine", "tronc", "brigandine", r"brigandine|jack of plates|coat of plates|body guard|jazerant|corazzina"),
    ("faltes", "Faltes / tassettes", "tronc", "faltes", r"fauld|tasset|\btaces?\b|\bculet\b|\bskirt\b"),
    ("epauliere", "Épaulière", "bras", "epauliere", r"pauldron|spaulder|shoulder|espalier|epauli|besague"),
    ("arriere-bras", "Arrière-bras", "bras", "arriere_bras", r"rerebrace|upper cannon|upper (right |left )?arm"),
    ("avant-bras", "Avant-bras", "bras", "avant_bras", r"vambrace|lower cannon|forearm|arm guard|bracer"),
    ("cubitiere", "Cubitière", "bras", "cubitiere", r"couter|cowter|elbow|cubit"),
    ("bras-complet", "Défense de bras entière", None, None, r"arm defen[cs]e"),
    ("gantelet", "Gantelet", "bras", "gantelet", r"gauntlet|\bglove|mitten|gantelet"),
    ("cuissot", "Cuissot", "jambes", "cuissot", r"cuisse|cuissard|thigh"),
    ("genouillere", "Genouillère", "jambes", "genouillere", r"poleyn|\bknee|genouill"),
    ("greve", "Grève", "jambes", "greve", r"greave|leg guard|\bshin|schynbald|leg defen|jambi"),
    ("soleret", "Soleret", "jambes", "soleret", r"sabaton|solleret|soleret|foot defen"),
    ("gorgerin", "Gorgerin / bavière", None, None, r"gorget|bevor|\bbuffe\b|\bcollar\b|standard of mail|\bbuff\b"),
    ("maille", "Maille", None, None, r"hauberk|haubergeon|chain.?mail|\bmail\b|aventail|camail|coif of mail|sleeves? of"),
    ("harnois-complet", "Harnois complet", "a_part", "harnois_complet", r"\barmou?r\b|garniture|suit of"),
    ("arbalete", "Arbalète", None, None, r"crossbow|cranequin|\bbolt\b|quarrel|arbal"),
    ("arme-d-hast", "Arme d'hast", None, None, r"halberd|glaive|\bbill\b|guisarme|partisan|\bspear|\blance\b|\bpike\b|spetum|ranseur|voulge|fauchard|pole.?arm|bardiche|pol+axe|pole axe|staff weapon"),
    ("hache-masse", "Hache / masse / marteau", None, None, r"\baxe\b|\bmace\b|hammer|flail|\bpick\b|horseman"),
    ("dague", "Dague", None, None, r"dagger|dague|baselard|misericord|anelace|\bknife\b|\bdirk\b"),
    ("epee", "Épée", None, None, r"sword|estoc|falchion|\bépée\b|spadone|\bbrand\b|\bblade\b"),
]
PIECE_INFO = {key: {"label": label, "group": group, "folder": folder} for key, label, group, folder, _ in PIECES}
PIECE_REGEX = [(key, re.compile(rx)) for key, _, _, _, rx in PIECES]

# Tripo folders: group -> ordered piece keys (a piece with no photo still gets its folder)
TRIPO_GROUPS = {
    "tete": ["bassinet", "salade", "armet", "chapel-de-fer", "grand-heaume", "barbute"],
    "tronc": ["plastron", "dossiere", "brigandine", "faltes"],
    "bras": ["epauliere", "arriere-bras", "cubitiere", "avant-bras", "gantelet"],
    "jambes": ["cuissot", "genouillere", "greve", "soleret"],
    "a_part": ["harnois-complet", "ecu", "rondache", "pavois"],
}
REFERENCE_ONLY = {"harnois-complet"}  # complete harnesses are never rated "good for Tripo"

EUROPE_RX = re.compile(
    r"ital|german|austria|tyrol|franc|french|engl|brit|scot|irel|flem|flanders|netherl|dutch|burgund|"
    r"spain|spanish|hispano|swiss|switzerland|hungar|bohemi|czech|poland|polish|europe|scandinav|swed|"
    r"denmark|danish|norw|milan|augsburg|nurember|nürnberg|innsbruck|brescia|venice|venet|genoa|landshut|"
    r"solingen|passau|portug|croat|lombard|saxon|rhine|bavari|brabant|bruges|burgos|toledo|"
    r"low countries|holland|utrecht|antwerp|ghent|florence|tuscan|rome|naples|sicil|steyr|vienna|salzburg|western|silesia|lithuan|baltic"
)
NOT_EUROPE_RX = re.compile(
    r"japan|chin(a|ese)|india|persia|iran|ottoman|turk|mamluk|islamic|egypt|syria|korea|mughal|tibet|"
    r"nepal|java|indones|burma|thai|africa|arab|moorish|nasrid|caucas|russia|safavid|central asia|"
    r"philippin|vietnam|malay|sri lanka|ceylon|ethiop|sudan|morocc|mexic|peru|aztec"
)

# ----------------------------------------------------------------------------- text helpers


def clean_text(value: object, limit: int = 300) -> str:
    """Untrusted API text -> short single-line string without control characters."""
    if value is None:
        return ""
    if isinstance(value, (list, tuple)):
        value = "; ".join(clean_text(v, limit) for v in value if v)
    text = unicodedata.normalize("NFC", str(value))
    text = "".join(ch if (ch.isprintable() and ch not in "  ") else " " for ch in text)
    text = re.sub(r"\s+", " ", text).strip()
    return text[:limit]


def safe_name(value: str) -> str:
    """File-name-safe version of an inventory number."""
    out = re.sub(r"[^A-Za-z0-9._-]+", "_", value).strip("._")
    return out[:80] or "x"


def csv_safe(value: object) -> str:
    text = clean_text(value, 600)
    if text[:1] in ("=", "+", "-", "@"):
        text = "'" + text
    return text


def md_cell(value: object) -> str:
    return clean_text(value, 120).replace("|", "\\|")


def https_host(url: str) -> str | None:
    try:
        parts = urllib.parse.urlsplit(url)
    except ValueError:
        return None
    if parts.scheme != "https" or not parts.hostname:
        return None
    return parts.hostname.lower()


def quote_url(url: str) -> str:
    """Percent-encode what a museum left raw in a URL (some Met file names hold spaces), keeping existing %XX."""
    parts = urllib.parse.urlsplit(url)
    path = urllib.parse.quote(parts.path, safe="/%:@!$&'()*+,;=~-._")
    query = urllib.parse.quote(parts.query, safe="/%:@!$&'()*+,;=~-._?")
    return urllib.parse.urlunsplit((parts.scheme, parts.netloc, path, query, ""))


def allowed_url(url: str, hosts: set[str] | None = None) -> bool:
    host = https_host(url)
    return host is not None and host in (hosts or ALLOWED_HOSTS)


# ----------------------------------------------------------------------------- record logic (pure, tested)


def new_record(museum: str, code: str, object_id: str) -> dict:
    return {
        "museum": museum,
        "code": code,
        "object_id": object_id,
        "accession": "",
        "title": "",
        "date_text": "",
        "date_begin": None,
        "date_end": None,
        "origin": "",
        "classification": "",
        "url": "",
        "licence": "",
        "licence_ok": False,
        "images": [],  # dicts: small, large, label
    }


def normalise_met(obj: dict) -> dict:
    rec = new_record("Met", "met", str(obj.get("objectID", "")))
    rec["accession"] = clean_text(obj.get("accessionNumber"), 60)
    rec["title"] = clean_text(obj.get("title") or obj.get("objectName"), 160)
    rec["date_text"] = clean_text(obj.get("objectDate"), 80)
    begin, end = obj.get("objectBeginDate"), obj.get("objectEndDate")
    rec["date_begin"] = begin if isinstance(begin, int) and not isinstance(begin, bool) else None
    rec["date_end"] = end if isinstance(end, int) and not isinstance(end, bool) else None
    rec["origin"] = clean_text(
        [obj.get(k) for k in ("culture", "country", "region", "city") if obj.get(k)], 160
    )
    rec["classification"] = clean_text(
        " / ".join(x for x in (obj.get("objectName"), obj.get("classification")) if x), 160
    )
    rec["url"] = clean_text(obj.get("objectURL"), 200)
    rights = clean_text(obj.get("rightsAndReproduction"), 200)
    public = obj.get("isPublicDomain") is True
    rec["licence_ok"] = public and not rights  # any rights notice makes the case unclear: leave it out
    if not public:
        rec["licence"] = "Met isPublicDomain=false"
    elif rights:
        rec["licence"] = f"Met isPublicDomain=true but rightsAndReproduction={rights[:60]}"
    else:
        rec["licence"] = "CC0 (Met isPublicDomain=true)"
    urls: list[str] = []
    for u in [obj.get("primaryImage")] + list(obj.get("additionalImages") or []):
        if isinstance(u, str) and allowed_url(u, {"images.metmuseum.org"}) and u not in urls:
            urls.append(u)
    for i, u in enumerate(urls):
        small = u.replace("/original/", "/web-large/")
        rec["images"].append({"small": small, "large": u, "label": "principale" if i == 0 else f"vue {i + 1}"})
    return rec


def normalise_cleveland(obj: dict) -> dict:
    rec = new_record("Cleveland", "cma", str(obj.get("id", "")))
    rec["accession"] = clean_text(obj.get("accession_number"), 60)
    rec["title"] = clean_text(obj.get("title"), 160)
    rec["date_text"] = clean_text(obj.get("creation_date"), 80)
    begin, end = obj.get("creation_date_earliest"), obj.get("creation_date_latest")
    rec["date_begin"] = begin if isinstance(begin, int) and not isinstance(begin, bool) else None
    rec["date_end"] = end if isinstance(end, int) and not isinstance(end, bool) else None
    rec["origin"] = clean_text(obj.get("culture"), 160)
    rec["classification"] = clean_text(obj.get("type"), 80)
    rec["url"] = clean_text(obj.get("url"), 200)
    status = obj.get("share_license_status")
    rec["licence_ok"] = status == "CC0" and not obj.get("copyright")
    rec["licence"] = "CC0 (Cleveland share_license_status=CC0)" if rec["licence_ok"] else f"Cleveland share_license_status={clean_text(status, 30)}"
    images = []
    for i, img in enumerate([obj.get("images")] + list(obj.get("alternate_images") or [])):
        if not isinstance(img, dict):
            continue
        web = (img.get("web") or {}).get("url")
        print_ = (img.get("print") or {}).get("url")
        if isinstance(web, str) and allowed_url(web, {"openaccess-cdn.clevelandart.org"}):
            large = print_ if isinstance(print_, str) and allowed_url(print_, {"openaccess-cdn.clevelandart.org"}) else web
            images.append({"small": web, "large": large, "label": "principale" if i == 0 else f"vue {i + 1}"})
    rec["images"] = images
    return rec


def as_dicts(value: object) -> list[dict]:
    """A Linked Art field can be one object or a list: always give a list of dicts."""
    if isinstance(value, dict):
        return [value]
    if isinstance(value, list):
        return [v for v in value if isinstance(v, dict)]
    return []


def _year(stamp: object) -> int | None:
    m = re.match(r"^(-?\d{1,4})-", str(stamp or ""))
    return int(m.group(1)) if m else None


def _en_texts(nodes: list, lang_en: str = "http://vocab.getty.edu/aat/300388277") -> list[str]:
    out = []
    for n in nodes or []:
        if not isinstance(n, dict):
            continue
        langs = [l.get("id") for l in n.get("language", []) if isinstance(l, dict)]
        if lang_en in langs and n.get("content"):
            out.append(str(n["content"]))
    return out


RIGHTS_LABELS = {
    "creativecommons.org/publicdomain/zero/1.0": "CC0 1.0",
    "creativecommons.org/publicdomain/mark/1.0": "Public Domain Mark 1.0",
}


def rijks_visual_rights(visual: dict | None) -> list[str]:
    rights = []
    for r in as_dicts((visual or {}).get("subject_to")):
        for c in as_dicts(r.get("classified_as")):
            if isinstance(c.get("id"), str):
                rights.append(c["id"])
    return rights


def rijks_visual_ok(visual: dict | None) -> bool:
    """One VisualItem passes only if it states rights and every one of them is CC0 or Public Domain Mark."""
    rights = rijks_visual_rights(visual)
    return bool(rights) and all(r in RIGHTS_OK_URLS for r in rights)


def normalise_rijks(obj: dict, visuals: list[tuple[dict | None, list[str]]]) -> dict:
    """Linked Art object plus its VisualItems. `visuals` is a list of (VisualItem, IIIF identifiers);
    the rights are judged per VisualItem and only the images of a passing one are kept."""
    oid = str(obj.get("id", "")).rsplit("/", 1)[-1]
    rec = new_record("Rijksmuseum", "rijks", oid)
    for ident in as_dicts(obj.get("identified_by")):
        cls = [c.get("id") for c in as_dicts(ident.get("classified_as"))]
        if "http://vocab.getty.edu/aat/300312355" in cls and ident.get("content"):
            rec["accession"] = clean_text(ident["content"], 60)
    names = [i for i in as_dicts(obj.get("identified_by")) if i.get("type") == "Name"]
    en = _en_texts(names)
    rec["title"] = clean_text(en[0] if en else (names[0].get("content") if names else ""), 160)
    prods = as_dicts(obj.get("produced_by"))
    spans = [sp for pr in prods for sp in as_dicts(pr.get("timespan"))]
    begins = [y for y in (_year(sp.get("begin_of_the_begin")) for sp in spans) if y is not None]
    ends = [y for y in (_year(sp.get("end_of_the_end")) for sp in spans) if y is not None]
    rec["date_begin"] = min(begins) if begins else None
    rec["date_end"] = max(ends) if ends else None
    rec["date_text"] = clean_text((_en_texts([n for sp in spans for n in as_dicts(sp.get("identified_by"))]) or [""])[0], 80)
    origin = []
    for pr in prods:
        for part in [pr] + as_dicts(pr.get("part")):
            origin += _en_texts(as_dicts(part.get("referred_to_by")))
            for place in as_dicts(part.get("took_place_at")):
                for note in as_dicts(place.get("notation")):
                    if note.get("@language") == "en":
                        origin.append(str(note.get("@value", "")))
    rec["origin"] = clean_text(list(dict.fromkeys(origin)), 160)
    classes = []
    for c in as_dicts(obj.get("classified_as")):
        for note in as_dicts(c.get("notation")):
            if note.get("@language") == "en":
                classes.append(str(note.get("@value", "")))
    rec["classification"] = clean_text(classes, 160)
    for subject in as_dicts(obj.get("subject_of")):
        for carrier in as_dicts(subject.get("digitally_carried_by")):
            for ap in as_dicts(carrier.get("access_point")):
                u = ap.get("id", "")
                if isinstance(u, str) and https_host(u) == "www.rijksmuseum.nl" and not rec["url"]:
                    rec["url"] = u
    good = [(v, ids) for v, ids in visuals if rijks_visual_ok(v)]
    rec["licence_ok"] = bool(good)
    if good:
        labels = sorted({RIGHTS_LABELS[r.split("://", 1)[1].rstrip("/")] for v, _ in good for r in rijks_visual_rights(v)})
        rec["licence"] = " + ".join(labels) + " (Rijksmuseum VisualItem)"
    else:
        rec["licence"] = "Rijksmuseum VisualItem rights=" + (clean_text([r for v, _ in visuals for r in rijks_visual_rights(v)], 120) or "none")
    n = 0
    for _, ids in good:
        for ident in ids:
            m = re.match(r"^https://iiif\.micr\.io/([A-Za-z0-9_-]+)/", ident)
            if m:
                base = f"https://iiif.micr.io/{m.group(1)}/full"
                rec["images"].append(
                    {"small": f"{base}/1000,/0/default.jpg", "large": f"{base}/2400,/0/default.jpg",
                     "label": "principale" if n == 0 else f"vue {n + 1}"}
                )
                n += 1
    return rec


def date_fit(rec: dict) -> tuple[bool, str]:
    begin, end = rec.get("date_begin"), rec.get("date_end")
    if begin is None or end is None:
        return False, "date inconnue"
    if begin < DATE_MIN - DATE_TOLERANCE or end > DATE_MAX + DATE_TOLERANCE:
        return False, f"date hors 1300-1500 ({begin}-{end})"
    return True, ""


def origin_fit(rec: dict) -> tuple[bool, str]:
    text = (rec.get("origin") or "").lower()
    if not text:
        return False, "origine inconnue"
    if NOT_EUROPE_RX.search(text):
        return False, f"origine non européenne ({rec['origin']})"
    if not EUROPE_RX.search(text):
        return False, f"origine non reconnue ({rec['origin']})"
    return True, ""


EXCLUDE_RX = re.compile(
    r"playing card|\btile\b|\bprint\b|drawing|painting|textile|\bcup\b|pendant|badge|\bspurs?\b|stirrup|saddle|"
    r"bridle|curb bit|\bbuckles?\b|horse trapping|rowel|ornament|\bbutton|\bring\b|purse|powder|banner|saint george|medal|"
    r"\bnoble\b|\bcoin\b|florin|groat|jeton|effigy|\bglass\b|stained|relief|\btomb\b|statue|sculpture|\bpanel\b|manuscript|\bleaf\b|miniature"
)
EXCLUDE_CLASS_RX = re.compile(r"glass|coin|medal|textile|painting|print|drawing|manuscript|sculpture|ceramic|enamel|jewel|ivor|miniature")
TITLE_ONLY = {"harnois-complet"}  # "Arms and Armor" appears in every department / type label
TRIPO_KEYS = [k for pieces in TRIPO_GROUPS.values() for k in pieces if k not in REFERENCE_ONLY]


QUALIFIER_RX = re.compile(r"\b(from|of|for|to) an? ")
FRAGMENT = "fragment"
PIECE_INFO[FRAGMENT] = {"label": "Fragment ou plaque d'une autre pièce", "group": None, "folder": None}


def first_piece(text: str, title_only_too: bool = True) -> str | None:
    for key, rx in PIECE_REGEX:
        if (title_only_too or key not in TITLE_ONLY) and rx.search(text):
            return key
    return None


def classify_piece(rec: dict) -> str | None:
    """Piece type from the title. "X from a Y" names X as the piece; when X is not Y, or not a piece
    at all ("Lower Plate of a Bascinet"), the object is a fragment, not a whole piece."""
    title = rec.get("title", "").lower()
    if EXCLUDE_RX.search(title) or EXCLUDE_CLASS_RX.search(rec.get("classification", "").lower()):
        return None
    m = QUALIFIER_RX.search(title)
    if m:
        head, qualifier = title[:m.start()], title[m.start():]
        head_key, qual_key = first_piece(head), first_piece(qualifier)
        if qual_key and qual_key not in ("casque-autre", "harnois-complet"):
            if head_key is None or head_key != qual_key and head_key != "casque-autre":
                return FRAGMENT
        if head_key:
            return head_key
    key = first_piece(title)
    if key and key != "brigandine" and "brigandine" in title:
        return FRAGMENT  # "Right Half of Brigandine Breastplate": a plate of a brigandine
    if key == "brigandine" and re.search(r"\bplates?\b", title):
        return FRAGMENT  # a loose plate, not the garment
    if key and "fragment" in title:
        return FRAGMENT
    if key:
        return key
    return first_piece(rec.get("classification", "").lower(), title_only_too=False)


SHIELD_FAMILY = {"ecu", "rondache", "pavois"}
COMPOSITE_QUALIFIER_RX = re.compile(r"\b(from|of|for|to) an? [^,()]*")


def is_composite(rec: dict) -> bool:
    """A title naming two armour pieces ("Breastplate and Taces") shows an assembly, not one piece.
    "Backplate from a Brigandine" is one piece: the part after "from a" only says where it comes from."""
    title = COMPOSITE_QUALIFIER_RX.sub(" ", rec.get("title", "").lower())
    rx = dict(PIECE_REGEX)
    found = {("bouclier" if k in SHIELD_FAMILY else k) for k in TRIPO_KEYS if rx[k].search(title)}
    return len(found) >= 2


def evaluate(rec: dict) -> tuple[bool, str]:
    """Decide whether a record is kept. Returns (keep, reason when rejected)."""
    ok, why = date_fit(rec)
    if not ok:
        return False, why
    ok, why = origin_fit(rec)
    if not ok:
        return False, why
    if classify_piece(rec) is None:
        return False, "type de pièce non reconnu"
    if not rec.get("licence_ok"):
        return False, f"licence non vérifiée ({rec.get('licence')})"
    if not rec.get("images"):
        return False, "aucune image"
    return True, ""


def date_priority(rec: dict) -> float:
    """0 for objects inside 1350-1450, growing with the distance to that window."""
    begin, end = rec.get("date_begin"), rec.get("date_end")
    if begin is None or end is None:
        return 999.0
    mid = (begin + end) / 2
    if CORE_MIN <= mid <= CORE_MAX:
        return 0.0
    return min(abs(mid - CORE_MIN), abs(mid - CORE_MAX)) / 10.0


# ----------------------------------------------------------------------------- HTTP with cache and pacing


class Aborted(RuntimeError):
    """A host failed several times in a row: stop asking it instead of spending hours on retries."""


MAX_FAIL_STREAK = 5


class GuardedRedirects(urllib.request.HTTPRedirectHandler):
    """Refuse a redirection to a host that is not allowed *before* following it."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):  # noqa: D401
        if not allowed_url(newurl):
            raise urllib.error.URLError(f"redirect to a host not allowed: {clean_text(newurl, 80)}")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def cache_key(*parts: object) -> str:
    """Cache file name from untrusted pieces: safe characters, bounded length."""
    return "_".join(safe_name(str(p))[:60] for p in parts)[:150]


class Http:
    def __init__(self, cache_dir: str, pause: float, refresh: bool = False) -> None:
        self.cache_dir = cache_dir
        self.pause = pause
        self.refresh = refresh
        self.last: dict[str, float] = {}
        self.streak: dict[str, int] = {}
        self.requests = 0
        self.no_large = False
        self.limit = 0  # >0: read only that many objects per museum (trial runs)
        self.opener = urllib.request.build_opener(GuardedRedirects())

    def _wait(self, host: str) -> None:
        delta = time.monotonic() - self.last.get(host, 0.0)
        if delta < self.pause:
            time.sleep(self.pause - delta)
        self.last[host] = time.monotonic()

    def _open(self, url: str, headers: dict[str, str]) -> tuple[bytes, str]:
        if not allowed_url(url):
            raise ValueError(f"host not allowed: {url}")
        host = https_host(url) or ""
        if self.streak.get(host, 0) >= MAX_FAIL_STREAK:
            raise Aborted(f"{host}: {MAX_FAIL_STREAK} échecs de suite, on s'arrête")
        try:
            result = self._fetch(url, headers, host)
        except urllib.error.HTTPError as err:
            # a 404 is an answer, the server is fine; anything else counts against the host
            self.streak[host] = 0 if err.code == 404 else self.streak.get(host, 0) + 1
            raise
        except (urllib.error.URLError, OSError):  # network trouble; a local ValueError (bad URL) is not the host's fault
            self.streak[host] = self.streak.get(host, 0) + 1
            raise
        self.streak[host] = 0
        return result

    def _fetch(self, url: str, headers: dict[str, str], host: str) -> tuple[bytes, str]:
        delay = 2.0
        for attempt in range(5):
            self._wait(host)
            self.requests += 1
            req = urllib.request.Request(quote_url(url), headers={"User-Agent": USER_AGENT, **headers})
            try:
                with self.opener.open(req, timeout=60) as resp:
                    final = resp.geturl()
                    if not allowed_url(final):
                        raise ValueError(f"redirect to a host not allowed: {final}")
                    body = resp.read(MAX_BYTES + 1)
                    if len(body) > MAX_BYTES:
                        raise ValueError(f"response too large: {url}")
                    return body, resp.headers.get("Content-Type", "")
            except urllib.error.HTTPError as err:
                if err.code in (403, 429, 500, 502, 503, 504) and attempt < 4:
                    retry = err.headers.get("Retry-After", "") if err.headers else ""
                    time.sleep(min(float(retry), 60.0) if retry.isdigit() else delay)
                    delay *= 2
                    continue
                raise
            except (urllib.error.URLError, TimeoutError, ConnectionError):
                if attempt < 4:
                    time.sleep(delay)
                    delay *= 2
                    continue
                raise
        raise RuntimeError("unreachable")

    def get_json(self, url: str, cache_name: str, headers: dict[str, str] | None = None, missing_ok: bool = False) -> object:
        """Cached JSON. With missing_ok (one object among thousands) a 404 is remembered as {"_missing": true};
        without it (a search page) a 404 is an error."""
        path = os.path.join(self.cache_dir, "api", cache_name + ".json")
        if os.path.exists(path) and not self.refresh:
            try:
                with open(path, encoding="utf-8") as f:
                    return json.load(f)
            except (OSError, ValueError):
                pass  # unreadable cache file: ask again
        try:
            body, _ = self._open(url, {"Accept": "application/json", **(headers or {})})
        except urllib.error.HTTPError as err:
            if err.code == 404 and missing_ok:
                data = {"_missing": True}
                write_atomic(path, json.dumps(data).encode("utf-8"))
                return data
            raise
        data = json.loads(body.decode("utf-8"))
        write_atomic(path, json.dumps(data, ensure_ascii=False).encode("utf-8"))
        return data

    def download_image(self, url: str, dest: str) -> bool:
        """Fetch an image once. Returns False if the answer is not a valid image."""
        if os.path.exists(dest):
            return True
        body, ctype = self._open(url, {"Accept": "image/jpeg,image/png"})
        if not ctype.lower().startswith("image/"):
            return False
        from PIL import Image  # local import: only the download and analysis stages need it

        try:
            with Image.open(io.BytesIO(body)) as im:
                im.verify()
        except Exception:
            return False
        write_atomic(dest, body)
        return True


def write_atomic(path: str, data: bytes) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


# ----------------------------------------------------------------------------- collectors


MET_TERMS_DEPT17 = ["helmet", "bascinet", "armor", "shield", "gauntlet", "breastplate", "sallet", "pauldron", "sword"]


def met_object_ids(http: Http, log) -> list[int]:
    ids: list[int] = []
    queries = [("*", 4)] + [(t, 17) for t in MET_TERMS_DEPT17]
    for term, dept in queries:
        offset = 0
        total = 0
        while True:
            q = urllib.parse.urlencode(
                {"q": term, "dateBegin": DATE_MIN - DATE_TOLERANCE, "dateEnd": DATE_MAX + DATE_TOLERANCE,
                 "departmentId": dept, "limit": 100, "offset": offset}
            )
            data = http.get_json(f"{MET_API}/v1.1/search?{q}", "met/" + cache_key("search", term, dept, offset))
            batch = [i for i in (data or {}).get("objectIDs") or [] if isinstance(i, int)]
            ids += batch
            total = int((data or {}).get("total") or 0)
            offset += 100
            if not batch or offset >= total:
                break
        log(f"  Met: recherche « {term} » (département {dept}) -> {total} objets")
    return sorted(set(ids))


def collect_met(http: Http, log) -> tuple[list[dict], list[str]]:
    """Returns (records, failures). A search page that fails stops the museum; one object that fails is a failure."""
    ids = met_object_ids(http, log)
    if http.limit:
        ids = ids[:http.limit]
    log(f"  Met: {len(ids)} objets à lire")
    records: list[dict] = []
    failures: list[str] = []
    for n, oid in enumerate(ids, 1):
        try:
            obj = http.get_json(f"{MET_API}/v1/objects/{oid}", "met/" + cache_key("obj", oid), missing_ok=True)
            if isinstance(obj, dict) and obj.get("objectID") == oid:
                records.append(normalise_met(obj))
        except Aborted:
            raise
        except Exception as err:
            failures.append(f"Met {oid}: {type(err).__name__} {clean_text(err, 80)}")
            log(f"  {failures[-1]}")
        if n % 100 == 0:
            log(f"  Met: {n}/{len(ids)}")
    return records, failures


CMA_FIELDS = (
    "id,accession_number,title,creation_date,creation_date_earliest,creation_date_latest,culture,type,"
    "collection,department,share_license_status,copyright,url,images,alternate_images"
)
CMA_QUERIES = [
    {"collection": "MED - Arms & Armor"},
    {"q": "helmet"}, {"q": "shield"}, {"q": "armor"}, {"q": "gauntlet"}, {"q": "sword"},
]


def collect_cleveland(http: Http, log) -> tuple[list[dict], list[str]]:
    seen: dict[int, dict] = {}
    for query in CMA_QUERIES:
        skip = 0
        total = 0
        while True:
            params = {**query, "created_after": DATE_MIN - DATE_TOLERANCE - 1,
                      "created_before": DATE_MAX + DATE_TOLERANCE + 1, "has_image": 1,
                      "limit": 100, "skip": skip, "fields": CMA_FIELDS}
            name = cache_key("search", *query.values(), skip)
            data = http.get_json(f"{CMA_API}?{urllib.parse.urlencode(params)}", "cleveland/" + name)
            rows = (data or {}).get("data") or []
            for row in rows:
                if isinstance(row, dict) and isinstance(row.get("id"), int):
                    seen[row["id"]] = row
            total = int(((data or {}).get("info") or {}).get("total") or 0)
            skip += 100
            if not rows or skip >= total:
                break
        log(f"  Cleveland: requête {query} -> {total} objets")
    rows = list(seen.values())
    return [normalise_cleveland(o) for o in (rows[:http.limit] if http.limit else rows)], []


RIJKS_TYPES = ["armor", "helmet", "shield", "breastplate", "sword", "dagger", "crossbow", "halberd", "gauntlet"]
RIJKS_LD = {"Accept": "application/ld+json"}


def read_rijks_object(http: Http, ident: str) -> dict | None:
    """One object, its VisualItems and their IIIF identifiers. None when the object is gone (404)."""
    oid = ident.rsplit("/", 1)[-1]
    obj = http.get_json(ident, "rijksmuseum/" + cache_key("obj", oid), RIJKS_LD, missing_ok=True)
    if not isinstance(obj, dict) or obj.get("_missing"):
        return None
    ok, _ = date_fit(normalise_rijks(obj, []))
    if not ok:  # do not fetch images and rights for objects that are out of range anyway
        return normalise_rijks(obj, [])
    visuals: list[tuple[dict | None, list[str]]] = []
    for shown in as_dicts(obj.get("shows")):
        vid = shown.get("id", "")
        if not (isinstance(vid, str) and allowed_url(vid)):
            continue
        visual = http.get_json(vid, "rijksmuseum/" + cache_key("visual", vid.rsplit("/", 1)[-1]), RIJKS_LD, missing_ok=True)
        if not isinstance(visual, dict) or visual.get("_missing"):
            continue
        digital: list[str] = []
        for dref in as_dicts(visual.get("digitally_shown_by")):
            did = dref.get("id", "")
            if isinstance(did, str) and allowed_url(did):
                dobj = http.get_json(did, "rijksmuseum/" + cache_key("digital", did.rsplit("/", 1)[-1]), RIJKS_LD, missing_ok=True)
                for ap in as_dicts((dobj or {}).get("access_point")):
                    if isinstance(ap.get("id"), str):
                        digital.append(ap["id"])
        visuals.append((visual, digital))
    return normalise_rijks(obj, visuals)


def collect_rijks(http: Http, log) -> tuple[list[dict], list[str]]:
    ids: list[str] = []
    for kind in RIJKS_TYPES:
        page_url = f"{RIJKS_SEARCH}?{urllib.parse.urlencode({'type': kind})}"
        for _ in range(20):  # follow `next` pages
            data = http.get_json(page_url, "rijksmuseum/" + cache_key("search", kind, hashlib.sha1(page_url.encode()).hexdigest()[:8]), RIJKS_LD)
            items = (data or {}).get("orderedItems") or []
            ids += [i["id"] for i in items if isinstance(i, dict) and isinstance(i.get("id"), str)]
            nxt = ((data or {}).get("next") or {}).get("id") if isinstance(data, dict) else None
            if not isinstance(nxt, str) or not allowed_url(nxt):
                break
            page_url = nxt
    ids = sorted(set(i for i in ids if re.match(r"^https://id\.rijksmuseum\.nl/\d+$", i)))
    if http.limit:
        ids = ids[:http.limit]
    log(f"  Rijksmuseum: {len(ids)} objets à lire")
    records: list[dict] = []
    failures: list[str] = []
    for ident in ids:
        try:
            rec = read_rijks_object(http, ident)
            if rec is not None:
                records.append(rec)
        except Aborted:
            raise
        except Exception as err:
            failures.append(f"Rijksmuseum {ident.rsplit('/', 1)[-1]}: {type(err).__name__} {clean_text(err, 80)}")
            log(f"  {failures[-1]}")
    return records, failures


def probe_smithsonian(http: Http) -> str:
    try:
        body, _ = http._open(SMITHSONIAN_PROBE, {"Accept": "application/json"})
        return "ok" if b"API_KEY_MISSING" not in body else "key"
    except urllib.error.HTTPError as err:
        try:
            if b"API_KEY_MISSING" in err.read():
                return "key"
        except Exception:
            pass
        return f"HTTP {err.code}"
    except Exception as err:  # network down etc.
        return f"erreur ({type(err).__name__})"


# ----------------------------------------------------------------------------- image analysis


def analyse_image(path: str) -> dict:
    """Cheap heuristics on a photo: uniform background, a single isolated object, not cropped."""
    import numpy as np
    from PIL import Image

    with Image.open(path) as im:
        full_w, full_h = im.size
        im = im.convert("RGB")
        im.thumbnail((192, 192))
        a = np.asarray(im, dtype=np.float32)
    h, w, _ = a.shape
    band = max(2, int(0.06 * min(h, w)))
    # background model from the four border bands (handles the soft gradients of studio backdrops)
    left, right = a[:, :band].mean(axis=1), a[:, -band:].mean(axis=1)
    top, bottom = a[:band].mean(axis=0), a[-band:].mean(axis=0)
    ys = (np.arange(h) / max(1, h - 1))[:, None, None]
    xs = (np.arange(w) / max(1, w - 1))[None, :, None]
    bg = 0.5 * (left[:, None, :] * (1 - xs) + right[:, None, :] * xs + top[None, :, :] * (1 - ys) + bottom[None, :, :] * ys)
    dist = np.sqrt(((a - bg) ** 2).sum(axis=2))
    ring_dist = np.concatenate([dist[:band].ravel(), dist[-band:].ravel(), dist[:, :band].ravel(), dist[:, -band:].ravel()])
    bg_ratio = float((ring_dist < 28).mean())
    border_std = float(np.mean([left.std(axis=0).mean(), right.std(axis=0).mean(), top.std(axis=0).mean(), bottom.std(axis=0).mean()]))
    mask = dist > 45
    fg_fraction = float(mask.mean())
    edge = max(1, int(0.02 * min(h, w)))
    edge_px = np.concatenate([mask[:edge].ravel(), mask[-edge:].ravel(), mask[:, :edge].ravel(), mask[:, -edge:].ravel()])
    touches = float(edge_px.mean())
    # connected components on the mask (4-neighbourhood, small grid)
    seen = np.zeros_like(mask, dtype=bool)
    sizes: list[int] = []
    for y in range(h):
        for x in range(w):
            if mask[y, x] and not seen[y, x]:
                q = deque([(y, x)])
                seen[y, x] = True
                n = 0
                while q:
                    cy, cx = q.popleft()
                    n += 1
                    for ny, nx in ((cy + 1, cx), (cy - 1, cx), (cy, cx + 1), (cy, cx - 1)):
                        if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True
                            q.append((ny, nx))
                sizes.append(n)
    total = max(1, int(mask.sum()))
    sizes.sort(reverse=True)
    big = sum(1 for s in sizes if s >= 0.08 * total)
    second = (sizes[1] / sizes[0]) if len(sizes) > 1 else 0.0  # a shadow is small, a second piece is not
    gray = np.asarray(Image.fromarray(a.astype("uint8")).convert("L").resize((9, 8)), dtype=np.int16)
    bits = (gray[:, 1:] > gray[:, :-1]).ravel()
    dhash = int("".join("1" if b else "0" for b in bits), 2)
    return {"dhash": dhash, "bg_ratio": round(bg_ratio, 3), "border_std": round(border_std, 1), "fg_fraction": round(fg_fraction, 3), "touches_border": round(touches, 3),
            "components": big, "second_ratio": round(second, 3), "width": full_w, "height": full_h}


def rate_image(metrics: dict, piece: str, composite: bool = False) -> tuple[bool, str]:
    """Automatic rating: (good for Tripo, reason)."""
    if piece in REFERENCE_ONLY:
        return False, "harnois complet: référence seulement"
    reasons = []
    if composite:
        reasons.append("assemblage de plusieurs pièces (titre)")
    if metrics["bg_ratio"] < 0.85 or metrics.get("border_std", 0) > 25:
        reasons.append("fond non uniforme")
    if metrics["fg_fraction"] < 0.12:
        reasons.append("pièce trop petite")
    elif metrics["fg_fraction"] > 0.8:
        reasons.append("pièce trop grande ou fond chargé")
    if metrics["touches_border"] > 0.05:
        reasons.append("pièce coupée par le cadre")
    if metrics.get("second_ratio", 0) >= 0.3:
        reasons.append("plusieurs pièces")
    if min(metrics["width"], metrics["height"]) < 350:
        reasons.append("image trop petite")
    return (not reasons), ", ".join(reasons) or "fond uniforme, une pièce"


# ----------------------------------------------------------------------------- state: stable image numbers


class Numbers:
    """Image numbers (#001...) stay the same across runs."""

    def __init__(self, path: str) -> None:
        self.path = path
        self.map: dict[str, int] = {}
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                self.map = {str(k): int(v) for k, v in json.load(f).items()}

    def get(self, key: str) -> int:
        if key not in self.map:
            self.map[key] = max(self.map.values(), default=0) + 1
        return self.map[key]

    def save(self) -> None:
        write_atomic(self.path, json.dumps(self.map, indent=0, sort_keys=True).encode("utf-8"))


# ----------------------------------------------------------------------------- outputs


def image_file_name(rec: dict, index: int) -> str:
    """Unique per object: two objects with the same (or look-alike) inventory number never share a file."""
    return f"{safe_name(rec['accession'] or rec['object_id'])}_{safe_name(rec['object_id'])}_{index + 1}.jpg"


def legacy_image_file_name(rec: dict, index: int) -> str:
    return f"{safe_name(rec['accession'] or rec['object_id'])}_{index + 1}.jpg"


def image_rows(records: list[dict], out_dir: str, numbers: Numbers) -> list[dict]:
    rows = []
    for rec in records:
        piece = classify_piece(rec)
        for i, img in enumerate(rec["images"]):
            key = f"{rec['code']}:{rec['object_id']}:{i}"
            rel = os.path.join("images", rec["code"], image_file_name(rec, i))
            rows.append({**{k: rec[k] for k in ("museum", "code", "accession", "title", "date_text", "origin", "url",
                                                  "licence", "date_begin", "date_end")},
                         "number": numbers.get(key), "piece": piece, "view": img["label"], "small_url": img["small"],
                         "large_url": img["large"], "path": rel, "object_id": rec["object_id"], "image_index": i,
                         "date_priority": date_priority(rec), "composite": is_composite(rec)})
    return rows


def write_table(rows: list[dict], out_dir: str) -> None:
    fields = ["number", "museum", "accession", "title", "date_text", "origin", "piece", "view", "licence", "url",
              "path", "tripo", "tripo_reason"]
    with open(os.path.join(out_dir, "table.csv"), "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["numero", "musee", "inventaire", "titre", "date", "origine", "type_de_piece", "vue",
                    "licence_verifiee", "url_page", "chemin_local", "tripo", "tripo_raison"])
        for r in rows:
            w.writerow([r["number"], r["museum"], csv_safe(r["accession"]), csv_safe(r["title"]), csv_safe(r["date_text"]),
                        csv_safe(r["origin"]), r["piece"], r["view"], csv_safe(r["licence"]), csv_safe(r["url"]),
                        r["path"], r.get("tripo", ""), csv_safe(r.get("tripo_reason", ""))])
    with open(os.path.join(out_dir, "table.md"), "w", encoding="utf-8") as f:
        f.write("| N° | Musée | Inventaire | Titre | Date | Origine | Pièce | Licence vérifiée | Page | Fichier | Tripo |\n")
        f.write("|---|---|---|---|---|---|---|---|---|---|---|\n")
        for r in rows:
            f.write(f"| {r['number']} | {r['museum']} | {md_cell(r['accession'])} | {md_cell(r['title'])} | "
                    f"{md_cell(r['date_text'])} | {md_cell(r['origin'])} | {r['piece']} | {md_cell(r['licence'])} | "
                    f"{md_cell(r['url'])} | {r['path']} | {r.get('tripo', '')} |\n")


def same_photo(a: dict, b: dict) -> bool:
    """Near-identical pictures (dhash within 5 bits). A missing hash never counts as a duplicate."""
    ha, hb = (a.get("metrics") or {}).get("dhash"), (b.get("metrics") or {}).get("dhash")
    if ha is None or hb is None:
        return False
    return bin(ha ^ hb).count("1") <= 5


def pick_tripo(rows: list[dict], per_piece: int, max_per_object: int = 2) -> dict[str, list[dict]]:
    """Per armour piece: good photos first, 1350-1450 first, then the largest; at most 2 photos per object."""
    chosen: dict[str, list[dict]] = {}
    for group in TRIPO_GROUPS.values():
        for piece in group:
            cand = [r for r in rows if r["piece"] == piece]
            cand.sort(key=lambda r: (r.get("tripo") != "bonne", r["date_priority"], -(r.get("metrics") or {}).get("bg_ratio", 0),
                                     -min((r.get("metrics") or {}).get("width", 0), (r.get("metrics") or {}).get("height", 0)),
                                     r["number"]))
            per_obj: dict[tuple[str, str], int] = {}
            picked = []
            for r in cand:
                k = (r["code"], r["object_id"])
                if per_obj.get(k, 0) >= max_per_object:
                    continue
                if any(same_photo(r, q) for q in picked):
                    continue  # the same photo filed under two inventory numbers
                picked.append(r)
                per_obj[k] = per_obj.get(k, 0) + 1
                if len(picked) >= per_piece:
                    break
            chosen[piece] = picked
    return chosen


def font(size: int):
    from PIL import ImageFont

    for p in ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(p, size)
        except OSError:
            continue
    return ImageFont.load_default()


def contact_sheet(rows: list[dict], out_dir: str, title: str, dest: str, cols: int = 5, tile: int = 280) -> None:
    from PIL import Image, ImageDraw

    label_h = 52
    n_rows = (len(rows) + cols - 1) // cols
    head = 44
    sheet = Image.new("RGB", (cols * tile, head + n_rows * (tile + label_h)), (24, 24, 24))
    d = ImageDraw.Draw(sheet)
    d.text((10, 10), title, fill=(240, 240, 240), font=font(20))
    f_small = font(13)
    for i, r in enumerate(rows):
        x, y = (i % cols) * tile, head + (i // cols) * (tile + label_h)
        path = os.path.join(out_dir, r["path"])
        try:
            with Image.open(path) as im:
                im = im.convert("RGB")
                im.thumbnail((tile - 8, tile - 8))
                sheet.paste(im, (x + (tile - im.width) // 2, y + 4 + (tile - 8 - im.height) // 2))
        except Exception:
            d.text((x + 10, y + 10), "image illisible", fill=(255, 80, 80), font=f_small)
        good = r.get("tripo") == "bonne"
        d.rectangle([x + 1, y + 1, x + tile - 2, y + tile + label_h - 2], outline=(60, 190, 90) if good else (90, 90, 90), width=3 if good else 1)
        d.text((x + 6, y + tile), f"#{r['number']:03d} {r['code']} {r['accession']}", fill=(255, 255, 255), font=f_small)
        d.text((x + 6, y + tile + 16), clean_text(r["title"], 40), fill=(200, 200, 200), font=f_small)
        d.text((x + 6, y + tile + 32), f"{clean_text(r['date_text'], 22)} {'TRIPO' if good else 'ref'}", fill=(120, 220, 140) if good else (150, 150, 150), font=f_small)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    sheet.save(dest, "JPEG", quality=88)


def build_sheets(rows: list[dict], out_dir: str, tripo: dict[str, list[dict]]) -> list[str]:
    paths = []
    shutil.rmtree(os.path.join(out_dir, "sheets"), ignore_errors=True)  # derived output: rebuilt every run
    by_piece: dict[str, list[dict]] = {}
    for r in rows:
        by_piece.setdefault(r["piece"], []).append(r)
    for piece, items in sorted(by_piece.items()):
        items.sort(key=lambda r: (r.get("tripo") != "bonne", r["date_priority"], r["number"]))
        pages = [items[i:i + 20] for i in range(0, len(items), 20)]
        for p, page in enumerate(pages, 1):
            dest = os.path.join(out_dir, "sheets", f"{piece}_{p}.jpg")
            contact_sheet(page, out_dir, f"{PIECE_INFO[piece]['label']} - page {p}/{len(pages)} ({len(items)} images)", dest)
            paths.append(dest)
    for piece, items in tripo.items():
        if items:
            dest = os.path.join(out_dir, "sheets", "tripo", f"{piece}.jpg")
            contact_sheet(items, out_dir, f"Pour Tripo - {PIECE_INFO[piece]['label']} (sélection)", dest, cols=5)
            paths.append(dest)
    return paths


def save_for_tripo(sources: list[str], dest: str, log, number: int) -> None:
    """Write the Tripo copy (<= 2048 px) from the first source that opens; an unreadable large file is dropped."""
    from PIL import Image

    last: Exception | None = None
    for src in sources:
        if not os.path.exists(src):
            continue
        try:
            with Image.open(src) as im:
                im = im.convert("RGB")
                im.thumbnail((TRIPO_MAX_PIXELS, TRIPO_MAX_PIXELS), Image.LANCZOS)
                tmp = dest + ".part"
                im.save(tmp, "JPEG", quality=92)
            os.replace(tmp, dest)
            return
        except Exception as err:
            last = err
            log(f"  image #{number} illisible ({os.path.basename(src)}: {type(err).__name__}), suivante")
            if "images_large" in src:
                try:
                    os.remove(src)  # so that the next run fetches it again
                except OSError:
                    pass
    raise RuntimeError(f"no readable image for #{number}: {last}")


def build_tripo_folder(http: Http, tripo: dict[str, list[dict]], out_dir: str, log) -> list[dict]:
    from PIL import Image

    root = os.path.join(out_dir, "pour_tripo")
    index = []
    for group, pieces in TRIPO_GROUPS.items():
        for piece in pieces:
            folder = os.path.join(root, group, PIECE_INFO[piece]["folder"])
            os.makedirs(folder, exist_ok=True)
            for r in tripo.get(piece, []):
                tag = "TRIPO" if r.get("tripo") == "bonne" else "REF"
                name = f"{tag}_{r['number']:03d}_{r['code']}_{safe_name(r['accession'])}_{r['image_index'] + 1}.jpg"
                dest = os.path.join(folder, name)
                if not os.path.exists(dest):
                    large = os.path.join(out_dir, "images_large", r["code"], os.path.basename(r["path"]))
                    if r["large_url"] != r["small_url"] and not http.no_large:
                        try:
                            http.download_image(r["large_url"], large)
                        except Aborted:
                            http.no_large = True  # the host is failing: keep the small versions
                            log("  grandes images: l'hôte échoue, versions réduites gardées")
                        except Exception as err:  # fall back to the small version
                            log(f"  grande image #{r['number']}: {type(err).__name__}, version réduite gardée")
                    try:
                        save_for_tripo([large, os.path.join(out_dir, r["path"])], dest, log, r["number"])
                    except RuntimeError as err:
                        log(f"  {err}, photo laissée de côté")
                        continue
                index.append({"group": group, "piece": piece, "file": os.path.relpath(dest, root), "number": r["number"],
                              "tripo": r.get("tripo", ""), "reason": r.get("tripo_reason", ""), "museum": r["museum"],
                              "accession": r["accession"], "title": r["title"], "date": r["date_text"], "url": r["url"],
                              "licence": r["licence"]})
    expected = {os.path.join(root, e["file"]) for e in index}
    for dirpath, _, files in os.walk(root):  # photos of an earlier selection no longer wanted
        for name in files:
            full = os.path.join(dirpath, name)
            if name.endswith(".jpg") and full not in expected:
                os.remove(full)
    with open(os.path.join(root, "INDEX.csv"), "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["groupe", "piece", "fichier", "numero", "note", "raison", "musee", "inventaire", "titre", "date", "licence_verifiee", "url"])
        for e in index:
            w.writerow([e["group"], e["piece"], e["file"], e["number"], e["tripo"], csv_safe(e["reason"]), e["museum"],
                        csv_safe(e["accession"]), csv_safe(e["title"]), csv_safe(e["date"]), csv_safe(e["licence"]), csv_safe(e["url"])])
    with open(os.path.join(root, "INDEX.md"), "w", encoding="utf-8") as f:
        f.write("# Photos pour Tripo\n\n`TRIPO_` = bonne photo (une pièce isolée sur fond uniforme) ; `REF_` = référence seulement.\n")
        for group, pieces in TRIPO_GROUPS.items():
            f.write(f"\n## {group}\n")
            for piece in pieces:
                items = [e for e in index if e["piece"] == piece]
                good = sum(1 for e in items if e["tripo"] == "bonne")
                f.write(f"\n### {PIECE_INFO[piece]['label']} ({good} bonnes, {len(items) - good} références)\n\n")
                for e in items:
                    f.write(f"- `{e['file']}` : {md_cell(e['museum'])} {md_cell(e['accession'])}, {md_cell(e['title'])}, "
                            f"{md_cell(e['date'])}, {md_cell(e['licence'])} ({e['tripo'] or 'ref'}: {md_cell(e['reason'])})\n")
    return index


# ----------------------------------------------------------------------------- main


def load_overrides(path: str) -> dict[str, str]:
    """overrides.json: {"<image number>": "bonne" | "ref" | "exclu"} written after the visual check."""
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return {str(k): str(v) for k, v in data.items() if str(v) in ("bonne", "ref", "exclu")}


def check_out_dir(out_dir: str, repo_root: str) -> tuple[bool, str]:
    """The images must stay out of version control. A folder inside the repository is accepted only if git
    ignores it or it is under <repo>/scratchpad. Symbolic links are resolved first."""
    real_out = os.path.realpath(out_dir)
    real_repo = os.path.realpath(repo_root)
    if os.path.commonpath([real_out, real_repo]) != real_repo:
        return True, ""
    scratch = os.path.join(real_repo, "scratchpad")
    if os.path.commonpath([real_out, scratch]) == scratch:
        return True, ""
    rel = os.path.relpath(real_out, real_repo)
    try:
        res = subprocess.run(["git", "-C", real_repo, "check-ignore", "-q", "--", rel + "/"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
        if res.returncode == 0:
            return True, ""
    except (OSError, subprocess.SubprocessError):
        pass
    return False, f"le dossier de sortie {real_out} est dans le dépôt et n'est pas ignoré par git (les images restent hors dépôt)"


COLLECTORS = {"met": ("Met", collect_met), "cleveland": ("Cleveland", collect_cleveland), "rijksmuseum": ("Rijksmuseum", collect_rijks)}
CODES = {"met": "met", "cleveland": "cma", "rijksmuseum": "rijks"}


def normaliser_fingerprint() -> str:
    """Changes whenever the code that decides licence, dates or images of a record changes, so that a
    records cache written by older rules is never reused."""
    parts = [inspect.getsource(f) for f in (normalise_met, normalise_cleveland, normalise_rijks, rijks_visual_ok,
                                            rijks_visual_rights, as_dicts, _year, _en_texts, new_record, clean_text)]
    parts.append(repr(sorted(RIGHTS_OK_URLS)))
    return hashlib.sha1("\n".join(parts).encode("utf-8")).hexdigest()[:16]


def load_records(cache_dir: str, museum: str) -> list[dict] | None:
    path = os.path.join(cache_dir, "records", museum + ".json")
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict) or data.get("fingerprint") != normaliser_fingerprint():
        return None
    return data.get("records") if isinstance(data.get("records"), list) else None


def save_records(cache_dir: str, museum: str, records: list[dict]) -> None:
    payload = {"fingerprint": normaliser_fingerprint(), "records": records}
    write_atomic(os.path.join(cache_dir, "records", museum + ".json"), json.dumps(payload, ensure_ascii=False).encode("utf-8"))


def migrate_image_names(out_dir: str, records: list[dict]) -> None:
    """Images saved before the object id entered the file name: rename them when the old name was unambiguous."""
    owners: dict[str, int] = {}
    for rec in records:
        for i in range(len(rec["images"])):
            key = os.path.join(rec["code"], legacy_image_file_name(rec, i))
            owners[key] = owners.get(key, 0) + 1
    for rec in records:
        for i in range(len(rec["images"])):
            old_key = os.path.join(rec["code"], legacy_image_file_name(rec, i))
            if owners[old_key] != 1:
                continue
            for folder in ("images", "images_large"):
                old = os.path.join(out_dir, folder, old_key)
                new = os.path.join(out_dir, folder, rec["code"], image_file_name(rec, i))
                if os.path.exists(old) and not os.path.exists(new):
                    os.replace(old, new)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out_dir", help="output folder (outside version control: ignored by git or under scratchpad/)")
    ap.add_argument("--museums", default="met,cleveland,rijksmuseum,smithsonian",
                    help="museums to (re)read; the others keep their last read records")
    ap.add_argument("--per-piece", type=int, default=10, help="photos kept per armour piece in pour_tripo")
    ap.add_argument("--pause", type=float, default=0.3, help="seconds between two requests to the same host")
    ap.add_argument("--limit", type=int, default=0, help="read only the first N objects of each museum (quick trial)")
    ap.add_argument("--refresh", action="store_true", help="ignore cached API answers")
    ap.add_argument("--offline", action="store_true", help="use only what is already on disk")
    ap.add_argument("--no-large", action="store_true", help="do not fetch the large versions for pour_tripo")
    args = ap.parse_args(argv)

    wanted = {m.strip() for m in args.museums.split(",") if m.strip()}
    unknown = wanted - set(COLLECTORS) - {"smithsonian"}
    if unknown:
        ap.error(f"unknown museum(s): {', '.join(sorted(unknown))}")

    repo_root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    ok, why = check_out_dir(args.out_dir, repo_root)
    if not ok:
        print("refus : " + why, file=sys.stderr)
        return 2
    out_dir = os.path.realpath(args.out_dir)
    if args.limit and os.path.exists(os.path.join(out_dir, "table.csv")):
        print("refus : --limit sert aux essais et réécrirait les sorties ; prends un dossier neuf", file=sys.stderr)
        return 2
    os.makedirs(out_dir, exist_ok=True)
    cache_dir = os.path.join(out_dir, "cache")
    http = Http(cache_dir, args.pause, args.refresh)
    http.limit = args.limit
    if args.offline:
        def _no_net(*a, **k):
            raise RuntimeError("offline mode: network access needed")
        http._open = _no_net  # type: ignore[assignment]

    def log(msg: str) -> None:
        print(msg, flush=True)

    failed: list[str] = []  # anything here makes the exit code non-zero
    notes: list[str] = []
    records: list[dict] = []
    for name, (label, fn) in COLLECTORS.items():
        previous = load_records(cache_dir, name)
        if name in wanted and not (args.offline and previous is not None):
            log(f"[{name}] collecte")
            try:
                got, problems = fn(http, log)
            except Exception as err:
                got, problems = None, [f"{type(err).__name__}: {clean_text(err, 120)}"]
                log(f"  {name}: erreur {problems[0]}")
            if problems:
                failed.append(label)
                notes.append(f"- {label} : lecture incomplète ({len(problems)} problème(s), le premier : {problems[0]}) ; "
                             "les derniers enregistrements complets sont gardés, les réponses déjà reçues sont reprises au lancement suivant.")
            if got is not None and not problems and not args.limit:
                save_records(cache_dir, name, got)
                records += got
            elif previous is not None:
                records += previous
            elif got is not None:
                records += got  # first read, incomplete: shown this time, not stored
            else:
                log(f"  {name}: aucune lecture complète ni ancienne, sorties non réécrites")
                return 1
        elif previous is not None:
            records += previous
        elif name in wanted:  # offline with nothing stored
            failed.append(label)
            notes.append(f"- {label} : rien en cache hors ligne.")
            return 1
        else:
            log(f"  {label}: pas de lecture enregistrée, absent de cette sortie")

    probe_file = os.path.join(cache_dir, "smithsonian_probe.txt")
    if "smithsonian" in wanted and not args.offline:
        write_atomic(probe_file, probe_smithsonian(http).encode("utf-8"))
    status = open(probe_file, encoding="utf-8").read() if os.path.exists(probe_file) else None
    if status == "key":
        notes.append("- Smithsonian Open Access (api.si.edu) : sauté, l'API exige une clé (api.data.gov, réponse `API_KEY_MISSING`) et le lot interdit de demander une clé.")
    elif status == "ok":
        notes.append("- Smithsonian Open Access : l'API répond sans clé, mais aucun collecteur n'est écrit (à faire).")
    elif status is not None:
        notes.append(f"- Smithsonian Open Access : sauté, sonde sans réponse exploitable ({status}).")
    else:
        notes.append("- Smithsonian Open Access : jamais sondé.")

    kept, rejected = [], []
    for rec in records:
        good, why = evaluate(rec)
        if good:
            kept.append(rec)
        else:
            rejected.append((rec, why))
    log(f"{len(records)} objets lus, {len(kept)} retenus, {len(rejected)} écartés")
    with open(os.path.join(out_dir, "rejected.csv"), "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["musee", "inventaire", "titre", "date", "origine", "licence", "raison"])
        for rec, why in rejected:
            w.writerow([rec["museum"], csv_safe(rec["accession"]), csv_safe(rec["title"]), csv_safe(rec["date_text"]),
                        csv_safe(rec["origin"]), csv_safe(rec["licence"]), csv_safe(why)])
    with open(os.path.join(out_dir, "SKIPPED.md"), "w", encoding="utf-8") as f:
        f.write("# API sautées ou incomplètes\n\n" + "\n".join(notes) + "\n")

    migrate_image_names(out_dir, kept)
    numbers = Numbers(os.path.join(out_dir, "numbers.json"))
    rows = image_rows(kept, out_dir, numbers)
    numbers.save()

    log(f"[images] {len(rows)} images à vérifier ou télécharger")
    image_problems = 0
    for n, r in enumerate(rows, 1):
        dest = os.path.join(out_dir, r["path"])
        if not os.path.exists(dest) and not args.offline:
            try:
                if not http.download_image(r["small_url"], dest):
                    log(f"  #{r['number']}: pas une image valide, ignorée")
                    image_problems += 1
            except Aborted as err:
                log(f"  images: {err}")
                failed.append("images")
                break
            except Exception as err:
                log(f"  #{r['number']}: {type(err).__name__} {clean_text(err, 80)}, ignorée")
                image_problems += 1
        if n % 100 == 0:
            log(f"  images {n}/{len(rows)}")
    if "images" in failed:
        log("téléchargement interrompu : tableaux, planches et pour_tripo ne sont pas réécrits")
        return 1
    rows = [r for r in rows if os.path.exists(os.path.join(out_dir, r["path"]))]

    overrides = load_overrides(os.path.join(out_dir, "overrides.json"))
    rows = [r for r in rows if overrides.get(str(r["number"])) != "exclu"]
    for r in rows:
        try:
            r["metrics"] = analyse_image(os.path.join(out_dir, r["path"]))
            good, reason = rate_image(r["metrics"], r["piece"], r["composite"])
        except Exception as err:
            r["metrics"] = {"bg_ratio": 0, "fg_fraction": 0, "touches_border": 1, "components": 9, "second_ratio": 1, "width": 0, "height": 0}
            good, reason = False, f"image illisible ({type(err).__name__})"
        ov = overrides.get(str(r["number"]))
        if ov in ("bonne", "ref") and r["piece"] not in REFERENCE_ONLY:
            good, reason = ov == "bonne", f"vérification visuelle: {ov}"
        r["tripo"] = "bonne" if good else "ref"
        r["tripo_reason"] = reason
    rows.sort(key=lambda r: r["number"])
    write_table(rows, out_dir)

    tripo = pick_tripo(rows, args.per_piece)
    sheets = build_sheets(rows, out_dir, tripo)
    http.no_large = args.no_large or args.offline
    index = build_tripo_folder(http, tripo, out_dir, log)

    # summary
    lines = ["# Résumé", "", f"Objets retenus : {len(kept)} ; images : {len(rows)}", ""]
    lines.append("| Musée | Objets | Images |\n|---|---|---|")
    for code, label in (("met", "Met"), ("cma", "Cleveland"), ("rijks", "Rijksmuseum")):
        lines.append(f"| {label} | {len({r['object_id'] for r in rows if r['code'] == code})} | {sum(1 for r in rows if r['code'] == code)} |")
    lines += ["", "| Pièce | Objets | Images | Bonnes pour Tripo | Dans pour_tripo |\n|---|---|---|---|---|"]
    for key, info in PIECE_INFO.items():
        its = [r for r in rows if r["piece"] == key]
        if its:
            lines.append(f"| {info['label']} | {len({(r['code'], r['object_id']) for r in its})} | {len(its)} | "
                         f"{sum(1 for r in its if r['tripo'] == 'bonne')} | {len(tripo.get(key, []))} |")
    with open(os.path.join(out_dir, "SUMMARY.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    log("\n".join(lines))
    log(f"{len(sheets)} planches dans {os.path.join(out_dir, 'sheets')}")
    log(f"dossier pour Tripo : {os.path.join(out_dir, 'pour_tripo')} ({len(index)} fichiers)")
    log(f"requêtes réseau : {http.requests}")
    if image_problems:
        log(f"{image_problems} image(s) non téléchargées (relancer pour les reprendre)")
    if failed:
        log("ÉCHEC partiel : " + ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
