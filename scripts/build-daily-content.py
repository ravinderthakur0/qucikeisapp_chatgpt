#!/usr/bin/env python3
"""Refresh the attributed offline Quickies Daily catalogue."""
import calendar
import datetime
import hashlib
import io
import json
import re
import tarfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.request import Request, urlopen

OUT = Path(__file__).resolve().parents[1] / "shared" / "content"
USER_AGENT = "QuickiesDaily/1.0 (https://github.com/ravinderthakur0/qucikeisapp_chatgpt)"

def fetch(url):
    for delay in (0, 1, 4):
        time.sleep(delay)
        try:
            with urlopen(Request(url, headers={"User-Agent": USER_AGENT}), timeout=18) as response:
                return response.read(15_000_000)
        except OSError as failure:
            error = failure
    raise error

def historical(day):
    url = f"https://en.wikipedia.org/api/rest_v1/feed/onthisday/selected/{day.month:02}/{day.day:02}"
    rows = json.loads(fetch(url))["selected"]
    row = next((row for row in rows if 45 <= len(row["text"]) <= 210 and row.get("pages")), None)
    if not row:
        row = min((row for row in rows if row.get("pages")), key=lambda row:len(row["text"]))
    page = row["pages"][0]
    return {
        "year": row["year"], "text": row["text"],
        "source": page.get("content_urls", {}).get("desktop", {}).get("page", url),
        "attribution": f"https://en.wikipedia.org/wiki/{day.strftime('%B')}_{day.day}",
    }

def words():
    archive = tarfile.open(fileobj=io.BytesIO(fetch("https://wordnetcode.princeton.edu/3.0/WordNet-3.0.tar.gz")))
    candidates = {}
    unwanted = re.compile(r"\b(?:sex|sexual|nazi|hitler|disease|murder|dead|corpse|drunk|racial|racist|stupid|slang|obsolete|disease|weapons?|gun|kill|killing|violence|damn|damned|drugs?|fuck|bitch|shit|fart|viagra|cocaine|heroin|jew|blacks|negro|rape|terrorist|suicide|syphilis|homosexual|penis|breasts?|prostitute|genitals?|crap|hell|war|idiot|excrement)\b", re.I)
    kinds = {"noun": "noun", "verb": "verb", "adj": "adjective", "adv": "adverb"}
    for key, kind in kinds.items():
        lines = archive.extractfile(f"WordNet-3.0/dict/data.{key}").read().decode().splitlines()
        for line in lines:
            if not line or not line[0].isdigit() or " | " not in line:
                continue
            info, gloss = line.split(" | ", 1)
            parts = info.split()
            word = parts[4].lower()
            examples = re.findall(r'"([^"]+)"', gloss)
            meaning = gloss.split('; "')[0].strip()
            if not re.fullmatch(r"[a-z]{5,16}", word) or not 15 <= len(meaning) <= 112 or unwanted.search(gloss):
                continue
            if key == "noun" and parts[1] not in {"04", "06", "07", "09", "10", "13", "14", "17", "20"}:
                continue
            example = next((e for e in examples if 18 <= len(e) <= 95 and re.search(r"\b"+word+r"\w*\b", e, re.I)), "")
            if not example or example[0] in ("(", "[") or len(example.split()) < 4:
                continue
            if word not in candidates:
                candidates[word] = [word, kind, meaning[0].upper()+meaning[1:].rstrip(".")+".",
                                    example[0].upper()+example[1:].rstrip(".")+"."]

    license_file = next(name for name in archive.getnames() if name.endswith("/LICENSE"))
    (OUT / "wordnet-license.txt").write_bytes(archive.extractfile(license_file).read())
    return sorted(candidates.values(), key=lambda item: hashlib.sha256(("quickies:"+item[0]).encode()).digest())[:366]

STEPS = (
    "Make a little room for", "Give your best attention to", "Start with", "Be patient with",
    "Make time for", "Stay curious about", "Notice what helps with", "Ask for help with",
    "Find a calmer way into", "Keep moving gently toward", "Choose a first step for",
    "Celebrate progress on", "Take one honest look at", "Save some energy for",
    "Let yourself learn through", "Bring a little kindness to", "Keep your expectations realistic for",
    "Trust yourself to begin with", "Set aside five quiet minutes for", "Try one new approach to",
    "Let yesterday’s lessons inform", "Notice one thing you can do about", "Make a simple plan for",
    "Stay open to small surprises in", "Give yourself space to rethink", "Bring your full attention to",
    "Find the useful part of", "Make a practical choice about", "Reach out to someone about",
    "Use what you already know for", "Take pride in showing up for",
)
FOCUS = (
    "the small task you can finish today", "a conversation worth having", "something you are still learning",
    "a project you care about", "a change that would make your day easier", "a question you have been putting off",
    "the next thing within your reach", "a promise you made to yourself", "a moment of genuine rest",
    "the work you can do at your own pace", "something that will help tomorrow", "the people who count on you",
)

def run():
    OUT.mkdir(parents=True, exist_ok=True)
    days = [datetime.date(2000, month, d) for month in range(1, 13) for d in range(1, calendar.monthrange(2000, month)[1]+1)]
    with ThreadPoolExecutor(max_workers=5) as pool:
        history = list(pool.map(historical, days))
    vocabulary = words()
    assert len(vocabulary) == len(history) == len(days) == 366
    data = {day.strftime("%m-%d"): {
        "history": history[i], "word": vocabulary[i],
        "motivation": f"{STEPS[(day.day - 1) % len(STEPS)]} {FOCUS[day.month-1]}.",
    } for i, day in enumerate(days)}
    (OUT / "daily.json").write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":"))+"\n")

if __name__ == "__main__":
    run()
