"""Open Sefaria targums. The versions API was checked before each text was accepted.

Public Domain and CC-BY-SA editions are kept. CC-BY-NC editions (Sifsei Chachomim, Torat Emet)
are never requested. Daniel, Ezra and Nehemiah have no targum in the Sefaria library.
"""
import json, re, time, urllib.parse, urllib.request
from pathlib import Path

UA = {"User-Agent": "ZagrosBibleStudy/1.0.3 licence-check"}
OPEN = {"Public Domain", "CC0", "CC-BY", "CC-BY-SA"}

JONATHAN = [("JOS","Targum Jonathan on Joshua"),("JDG","Targum Jonathan on Judges"),("1SA","Targum Jonathan on I Samuel"),
            ("2SA","Targum Jonathan on II Samuel"),("1KI","Targum Jonathan on I Kings"),("2KI","Targum Jonathan on II Kings"),
            ("ISA","Targum Jonathan on Isaiah"),("JER","Targum Jonathan on Jeremiah"),("EZK","Targum Jonathan on Ezekiel"),
            ("HOS","Targum Jonathan on Hosea"),("JOL","Targum Jonathan on Joel"),("AMO","Targum Jonathan on Amos"),
            ("OBA","Targum Jonathan on Obadiah"),("JON","Targum Jonathan on Jonah"),("MIC","Targum Jonathan on Micah"),
            ("NAM","Targum Jonathan on Nahum"),("HAB","Targum Jonathan on Habakkuk"),("ZEP","Targum Jonathan on Zephaniah"),
            ("HAG","Targum Jonathan on Haggai"),("ZEC","Targum Jonathan on Zechariah"),("MAL","Targum Jonathan on Malachi")]
ONKELOS = [("GEN","Onkelos Genesis"),("EXO","Onkelos Exodus"),("LEV","Onkelos Leviticus"),("NUM","Onkelos Numbers"),("DEU","Onkelos Deuteronomy")]
WRITINGS = [("PSA","Aramaic Targum to Psalms"),("PRO","Aramaic Targum to Proverbs"),("JOB","Aramaic Targum to Job"),
            ("SNG","Aramaic Targum to Song of Songs"),("RUT","Aramaic Targum to Ruth"),("LAM","Aramaic Targum to Lamentations"),
            ("ECC","Aramaic Targum to Ecclesiastes"),("EST","Aramaic Targum to Esther"),
            ("1CH","Aramaic Targum to I Chronicles"),("2CH","Aramaic Targum to II Chronicles")]

def _get(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=180) as r:
        return json.load(r)

def _plain(v):
    if isinstance(v, list):
        parts = [_plain(x) for x in v]
        return re.sub(r"\s+", " ", " ".join(p for p in parts if p)).strip()
    if not isinstance(v, str):
        return ""
    s = re.sub(r"<[^>]+>", "", v)
    s = s.replace("&nbsp;", " ").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
    return re.sub(r"\s+", " ", s).strip()

def _chapters(he):
    if not he:
        return []
    if isinstance(he[0], (str, type(None), dict)):
        return [he]
    return he

def _choose(title, must):
    versions = _get("https://www.sefaria.org/api/texts/versions/" + urllib.parse.quote(title))
    for v in versions:
        if v.get("language") != "he":
            continue
        if (v.get("license") or "") not in OPEN:
            continue
        if must and must not in (v.get("versionTitle") or ""):
            continue
        return v
    raise SystemExit(f"no open Hebrew Sefaria version for {title}")

def _jobs():
    for code, title in JONATHAN:
        yield "jonathan", code, title, "Mikraot Gedolot"
    for code, title in ONKELOS:
        yield "onkelos", code, title, "Yemenite Taj"
    for code, title in WRITINGS:
        must = "Wikisource" if code in ("1CH", "2CH") else "Mikraot Gedolot"
        yield "writings", code, title, must

def ensure(dl):
    """Download any missing targum JSON into src/dl/sefaria. Returns manifest entries {relative path: url}."""
    root = Path(dl) / "sefaria"
    out = {}
    for group, code, title, must in _jobs():
        rel = f"sefaria/{group}/{code}.json"
        dest = Path(dl) / rel
        page = "https://www.sefaria.org/" + urllib.parse.quote(title.replace(" ", "_"))
        out[rel] = page
        if dest.exists() and dest.stat().st_size > 100:
            continue
        version = None
        for attempt in range(3):
            try:
                version = _choose(title, must)
                url = ("https://www.sefaria.org/api/texts/" + urllib.parse.quote(title)
                       + "?context=0&commentary=0&pad=0&vhe=" + urllib.parse.quote(version["versionTitle"]))
                data = _get(url)
                break
            except Exception:
                time.sleep(2)
                if attempt == 2:
                    raise
        lic = data.get("heLicense") or version.get("license")
        if lic not in OPEN:
            raise SystemExit(f"refusing {title}: licence {lic}")
        chapters = [[_plain(verse) for verse in (chapter if isinstance(chapter, list) else [chapter])] for chapter in _chapters(data.get("he") or [])]
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(json.dumps({
            "book": code, "title": title,
            "versionTitle": data.get("heVersionTitle") or version["versionTitle"],
            "license": lic,
            "versionSource": data.get("heVersionSource") or version.get("versionSource") or "",
            "chapters": chapters,
        }, ensure_ascii=False), encoding="utf-8")
        print("sefaria", rel, lic)
    return out
