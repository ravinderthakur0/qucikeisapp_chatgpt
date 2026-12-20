#!/usr/bin/env python3
"""Stage the Quickies catalogue locally or upload a quota-bounded UTC batch."""
import argparse
import datetime
import fcntl
import hashlib
import ipaddress
import json
import os
import re
import sqlite3
import sys
import time
import unicodedata
from pathlib import Path

from cloudflare_mcp import CloudflareMcp, DailyQuota
from urllib.error import HTTPError
from urllib.parse import parse_qsl, urlsplit
from urllib.request import Request, urlopen

ROOT = Path(__file__).parent
SOURCES = {"radio": ("radio", 68940), "podcast": ("podcasts", 50000),
           "brief": ("news_briefs", 1368)}
INDEXED_WRITES = 6
DAILY_BUDGET = 78000
URL_SECRET = re.compile(r"auth|token|key|secret|pass|signature|session|credential|jwt", re.I)


def safe_url(raw, https_only=False):
    try:
        url = urlsplit((raw or "").strip())
        if (url.scheme not in (("https",) if https_only else ("https", "http"))
                or not url.hostname or "." not in url.hostname
                or url.username or url.password
                or url.hostname.endswith((".local", ".localhost", ".internal"))
                or any(URL_SECRET.search(k) for k, _ in parse_qsl(url.query))
                or any(len(part) >= 64 and re.fullmatch(r"[\w=-]+", part)
                       for part in url.path.split("/"))):
            return ""
        try:
            if not ipaddress.ip_address(url.hostname).is_global:
                return ""
        except ValueError:
            pass
        return url.geturl()
    except ValueError:
        return ""


def key(text):
    return " ".join("".join(
        ch if unicodedata.category(ch)[0] in "LN" else
        "" if unicodedata.category(ch)[0] == "M" else " "
        for ch in unicodedata.normalize("NFKD", text).lower()
    ).split())


def audio_rows(source):
    offset = 0
    for kind, (table, expected) in SOURCES.items():
        count = source.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
        if count != expected:
            raise RuntimeError(f"{table}: expected {expected}, found {count}")
        for ordinal, row in enumerate(source.execute(f"SELECT * FROM {table} ORDER BY rowid"), 1):
            record_id = offset + ordinal
            title = (row["name" if kind == "radio" else "title"] or "").strip()
            source_urls = [row["url"]]
            if kind == "radio":
                source_urls.insert(0, row["url_resolved"])
            urls = list(dict.fromkeys(filter(None, (
                safe_url(url, https_only=kind != "radio") for url in source_urls
            ))))
            language = ((row["languagecodes"] or row["language"]) if kind == "radio"
                        else row["language"]) or ""
            category = (row[{"radio": "tags", "podcast": "category1", "brief": "category"}[kind]]
                        or "").split(",")[0].strip()
            country = (row["countrycode"] if kind == "radio" else
                       row["country"] if kind == "brief" else "") or ""
            artwork = safe_url(row["favicon" if kind == "radio" else "artwork"])
            item = dict(title=title, country=country.upper(), language=language, artwork=artwork)
            if kind == "radio":
                item.update(id=row["stationuuid"] or f"radio:{record_id}", streams=urls,
                            live=True, genre=category, state=row["state"] or "", publisher=title)
            else:
                item.update(feed=urls[0] if urls else "", category=category,
                            publisher=row["author" if kind == "podcast" else "publisher"] or "",
                            briefing=kind == "brief")
            payload = json.dumps({"available": int(bool(urls and title)), "item": item},
                                 ensure_ascii=False, separators=(",", ":"))
            yield (record_id, kind, key(title), language.split(",")[0].split("-")[0].strip().lower(),
                   key(category), country.upper(), payload)
        offset += count


def local_stage(source, target, digest):
    with sqlite3.connect(target) as db:
        db.executescript((ROOT / "schema.sql").read_text())
        existing = db.execute("SELECT value FROM migration WHERE key='source'").fetchone()
        if existing and existing[0] != digest:
            raise RuntimeError("The staging database belongs to another backup")
        if not existing or not db.execute("SELECT 1 FROM migration WHERE key='ready'").fetchone():
            with db:
                db.executemany("INSERT OR IGNORE INTO audio VALUES (?,?,?,?,?,?,?)",
                               audio_rows(source))
                db.executemany("INSERT OR REPLACE INTO migration VALUES (?,?)",
                               [("source", digest), ("ready", "120308")])
        counts = list(db.execute("SELECT kind,count(*),"
                     "sum(json_extract(payload,'$.available')) FROM audio GROUP BY kind"))
        if {kind: count for kind, count, _ in counts} != {
            kind: expected for kind, (_, expected) in SOURCES.items()
        }:
            raise RuntimeError("Staging counts do not match the original database")
        print(json.dumps(counts), flush=True)


def api(token, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    request = Request("https://api.cloudflare.com/client/v4" + path, data=data,
                      headers={"Authorization": "Bearer " + token,
                               "Content-Type": "application/json"})
    try:
        with urlopen(request, timeout=55) as response:
            result = json.load(response)
    except HTTPError as error:
        raise RuntimeError(f"Cloudflare HTTP {error.code}; reserved writes remain reserved") from None
    if not result.get("success"):
        raise RuntimeError("Cloudflare rejected the request")
    return result["result"]


def sql_literal(item):
    if isinstance(item, int):
        return str(item)
    return "'" + item.replace("\x00", "").replace("'", "''") + "'"


def remote_import(staged, account, database, state, request, confirmed_free):
    for identifier in (account, database):
        if not re.fullmatch("[a-f0-9-]{32,36}", identifier):
            raise ValueError("Invalid Cloudflare resource ID")
    base = f"/accounts/{account}"
    plans = [] if confirmed_free else request("GET", base + "/subscriptions")
    for plan in plans:
        name = " ".join(str(value) for value in (plan.get("rate_plan") or {}).values())
        if "worker" in name.lower() and ("free" not in name.lower() or plan.get("price", 0)):
            raise RuntimeError("This account has a Workers subscription other than Free")
    path = base + f"/d1/database/{database}/query"

    def query(statement):
        return request("POST", path, {"sql": statement})

    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (state / f"{account}.lock").open("a") as lock, sqlite3.connect(staged) as db:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        digest, = db.execute("SELECT value FROM migration WHERE key = 'source'").fetchone()
        ledger = sqlite3.connect(state / "import.sqlite3")
        ledger.execute("CREATE TABLE IF NOT EXISTS usage(day TEXT, account TEXT, "
                       "writes INTEGER, PRIMARY KEY(day, account))")
        ledger.execute("CREATE TABLE IF NOT EXISTS progress(database_id TEXT PRIMARY KEY, "
                       "source TEXT, last_id INTEGER)")
        progress = ledger.execute("SELECT source,last_id FROM progress WHERE database_id=?",
                                  (database,)).fetchone()
        if progress and progress[0] != digest:
            raise RuntimeError("Destination ID already belongs to a different snapshot")
        last = progress[1] if progress else 0

        def write(statement, reserve):
            day = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
            used = ledger.execute("SELECT writes FROM usage WHERE day=? AND account=?",
                                  (day, account)).fetchone()
            if (used[0] if used else 0) + reserve > DAILY_BUDGET:
                print(f"Daily reserve reached at row {last}. Resume after 00:00 UTC.", flush=True)
                return False
            with ledger:
                ledger.execute("INSERT INTO usage VALUES(?,?,?) ON CONFLICT(day,account) "
                               "DO UPDATE SET writes=writes+excluded.writes",
                               (day, account, reserve))
            try:
                result = query(statement)
            except DailyQuota:
                print(f"Cloudflare quota reached at row {last}. Resume after 00:00 UTC.", flush=True)
                return False
            actual = sum(item.get("meta", {}).get("rows_written", 0) for item in result)
            if actual > reserve:
                with ledger:
                    ledger.execute("UPDATE usage SET writes=writes+? WHERE day=? AND account=?",
                                   (actual - reserve, day, account))
                raise RuntimeError(f"D1 reported {actual} writes against {reserve} reserved")
            return True

        if not progress:
            for statement in (ROOT / "schema.sql").read_text().split(";"):
                if statement.strip() and not write(statement, 4):
                    return False
            if not write("INSERT OR IGNORE INTO migration VALUES ('source',"
                         + sql_literal(digest) + ")", 4):
                return False
        destination = query("SELECT value FROM migration WHERE key='source'")[0]["results"]
        if destination != [{"value": digest}]:
            raise RuntimeError("Remote database belongs to a different source")
        while True:
            rows = db.execute("SELECT * FROM audio WHERE id > ? ORDER BY id LIMIT 125",
                              (last,)).fetchall()
            if not rows:
                break
            prefix = "INSERT OR IGNORE INTO audio VALUES "
            batch = []
            size = len(prefix)
            for row in rows:
                value = "(" + ",".join(map(sql_literal, row)) + ")"
                size += len(value.encode()) + 1
                if size > 90000:
                    break
                batch.append(value)
            if not batch:
                raise RuntimeError("One record exceeds the D1 query size limit")
            rows = rows[:len(batch)]
            statement = prefix + ",".join(batch)
            if not write(statement, len(rows) * INDEXED_WRITES):
                return False
            last = rows[-1][0]
            with ledger:
                ledger.execute("INSERT INTO progress VALUES(?,?,?) ON CONFLICT(database_id) "
                               "DO UPDATE SET last_id=excluded.last_id", (database, digest, last))
            if last // 1000 != (last - len(rows)) // 1000:
                print(f"Confirmed row {last}", flush=True)
        result = query("SELECT kind, count(*) AS count FROM audio GROUP BY kind")[0]["results"]
        expected = {kind: count for kind, (_, count) in SOURCES.items()}
        if {row["kind"]: row["count"] for row in result} != expected:
            raise RuntimeError("Cloudflare catalogue counts do not match the backup")
        if not write("INSERT OR REPLACE INTO migration VALUES ('ready','120308')", 4):
            return False
        print(json.dumps(result), flush=True)
        return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backup", type=Path)
    parser.add_argument("staged", type=Path)
    parser.add_argument("--account")
    parser.add_argument("--database")
    parser.add_argument("--state", type=Path)
    parser.add_argument("--mcp", action="store_true", help="Use the configured Codex Cloudflare OAuth connection")
    parser.add_argument("--confirmed-workers-free", action="store_true",
                        help="Account owner verified Workers Free in the dashboard")
    parser.add_argument("--continue-across-days", action="store_true",
                        help="Wait for the next UTC budget and resume automatically")
    args = parser.parse_args()
    if any((args.account, args.database, args.state)) and not all((args.account, args.database, args.state)):
        parser.error("Remote upload requires --account, --database and --state")
    if args.continue_across_days and not args.database:
        parser.error("--continue-across-days requires a remote database")
    os.umask(0o077)
    with args.backup.open("rb") as handle:
        digest = hashlib.file_digest(handle, "sha256").hexdigest()
    with sqlite3.connect(args.backup.resolve().as_uri() + "?mode=ro", uri=True) as source:
        source.row_factory = sqlite3.Row
        local_stage(source, args.staged, digest)
    if args.database:
        def upload():
            if args.mcp:
                with CloudflareMcp(args.account) as client:
                    return remote_import(args.staged, args.account, args.database, args.state,
                                         client.call, args.confirmed_workers_free)
            token = os.environ["CLOUDFLARE_API_TOKEN"]
            def request(method, path, body=None):
                return api(token, path, body)
            return remote_import(args.staged, args.account, args.database, args.state,
                                 request, args.confirmed_workers_free)

        while not upload():
            if not args.continue_across_days:
                break
            now = datetime.datetime.now(datetime.timezone.utc)
            reset = datetime.datetime.combine(
                now.date() + datetime.timedelta(days=1),
                datetime.time(0, 1, tzinfo=datetime.timezone.utc),
            )
            time.sleep((reset - now).total_seconds())


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, sqlite3.Error, KeyError) as error:
        sys.exit(str(error))
