#!/usr/bin/env python3
"""Build the small Android seed from the reviewed, offline research snapshot."""

import argparse
import collections
from datetime import date
import hashlib
import ipaddress
import json
from pathlib import Path
import re
import sys
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = ROOT / "docs/audio/catalogue-research-2026-12-14.json"
DEFAULT_OUTPUT = ROOT / "app/src/main/assets/audio/catalogue-v1.json"
CATEGORIES = {"News", "Comedy", "Culture", "Business", "Sports", "Education",
              "Technology", "True Crime", "Health"}
LANGUAGE = re.compile(r"[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*")


def safe_url(value):
    if not isinstance(value, str) or len(value) > 2048 or any(ord(c) < 32 for c in value):
        return ""
    try:
        parts = urlsplit(value.strip())
        host = (parts.hostname or "").lower()
        if parts.scheme != "https" or not host or "." not in host or parts.username or parts.password:
            return ""
        if parts.port not in (None, 443) or host.endswith((".local", ".localhost", ".internal")):
            return ""
        try:
            ipaddress.ip_address(host)
            return ""
        except ValueError:
            pass
        return urlunsplit(("https", parts.netloc.lower(), parts.path or "/", parts.query, ""))
    except ValueError:
        return ""


def canonical_feed(value):
    url = safe_url(value)
    if not url:
        return ""
    parts = urlsplit(url)
    query = parse_qsl(parts.query, keep_blank_values=True)
    filtered = [(k, v) for k, v in query if not k.lower().startswith("utm_") and k.lower() != "fbclid"]
    # Preserve byte spelling of functional/signed queries unless tracking really exists.
    return urlunsplit(parts._replace(query=urlencode(filtered) if query != filtered else parts.query))


def text(value, limit, required=False):
    if not isinstance(value, str) or len(value.strip()) > limit or any(ord(c) < 32 for c in value):
        raise ValueError("Invalid catalogue text")
    value = value.strip()
    if required and not value:
        raise ValueError("Missing required catalogue text")
    return value


def build(manifest_bytes):
    if len(manifest_bytes) > 5_000_000:
        raise ValueError("Research manifest exceeds the supported size")
    manifest = json.loads(manifest_bytes)
    if manifest.get("schema_version") != 1:
        raise ValueError("Unsupported research manifest schema")
    sources = []
    seen = set()
    held = collections.Counter()
    for record in manifest["sources"]:
        recommendation = record.get("seed_recommendation")
        if recommendation not in {"candidate", "conditional_candidate"}:
            held[recommendation or "unspecified"] += 1
            continue
        validation = record.get("validation", {})
        if record.get("hold_reasons") or record.get("rights_status") == "explicit_review_required":
            held["blocked"] += 1
            continue
        if not validation.get("rss_audio_enclosures_checked"):
            held["unverified"] += 1
            continue
        if record["kind"] not in {"briefing", "podcast"}:
            raise ValueError("Unexpected audio kind")
        briefing = record["kind"] == "briefing"
        if briefing and validation.get("sample_duration_seconds") is None and validation.get("sample_median_duration_seconds") is None:
            held["unknown_brief_duration"] += 1
            continue
        if validation.get("sample_audio_scheme") == "http":
            # The Android resolver is deliberately restricted to this verified BBC route.
            if not validation.get("bbc_https_response_probe", {}).get("succeeded"):
                held["unverified_https_route"] += 1
                continue
        feed = canonical_feed(record["feed_url"])
        if not feed:
            raise ValueError("Invalid feed URL for " + record.get("title", "unknown record"))
        if feed in seen:
            raise ValueError("Duplicate canonical feed: " + feed)
        seen.add(feed)
        category = {"TrueCrime": "True Crime"}.get(record["category"], record["category"])
        if category not in CATEGORIES:
            raise ValueError("Unsupported category: " + category)
        country = text(record.get("country", ""), 2)
        language = text(record.get("language", ""), 35)
        if country and not re.fullmatch(r"[A-Z]{2}", country):
            raise ValueError("Invalid country for " + feed)
        if language and not LANGUAGE.fullmatch(language):
            raise ValueError("Invalid language for " + feed)
        aliases = {canonical_feed(value) for value in record.get("feed_aliases", [])}
        resolved = canonical_feed(record.get("resolved_feed_url_at_check", ""))
        if resolved:
            aliases.add(resolved)
        aliases.difference_update({"", feed})
        if len(aliases) > 16:
            raise ValueError("Too many verified aliases for " + feed)
        site = safe_url(record.get("publisher_site", "")) or safe_url(record.get("source_url", ""))
        sources.append({
            "feed": feed,
            "title": text(record["title"], 256, required=True),
            "publisher": text(record["publisher"], 256, required=True),
            "language": language,
            "country": country,
            "category": category,
            "site": site,
            "briefing": briefing,
            "featured": briefing,
            "priority": 50,
            "terms": safe_url(record.get("terms_url", "")),
            **({"aliases": sorted(aliases)} if aliases else {}),
        })

    # Round-robin origin countries within each language for a varied, bounded default queue.
    by_language = collections.defaultdict(lambda: collections.defaultdict(list))
    for source in sources:
        if source["briefing"]:
            by_language[source["language"].split("-")[0]][source["country"]].append(source)
    for countries in by_language.values():
        for rows in countries.values():
            rows.sort(key=lambda row: (row["publisher"].casefold(), row["title"].casefold(), row["feed"]))
        rank = 0
        for round_index in range(max(map(len, countries.values()))):
            for country in sorted(countries, key=lambda code: (not bool(code), code)):
                rows = countries[country]
                if round_index < len(rows):
                    rows[round_index]["priority"] = 20 + rank
                    rank += 1
    sources.sort(key=lambda row: (not row["briefing"], row["country"], row["publisher"].casefold(), row["title"].casefold(), row["feed"]))
    if not sources or len(sources) > 1500:
        raise ValueError("Unexpected source count")
    research_date = date.fromisoformat(manifest["research_date_user_timezone"].split()[0]).isoformat()
    header = {"schemaVersion": 1, "researchDate": research_date,
              "researchSha256": hashlib.sha256(manifest_bytes).hexdigest()}
    encode = lambda value: json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    output = (encode(header)[:-1] + ',"sources":[\n' +
              ",\n".join(encode(source) for source in sources) + "\n]}\n").encode("utf-8")
    if len(output) > 500_000:
        raise ValueError("Bundled catalogue exceeds the Android loader's byte limit")
    stats = {
        "bundled_records": len(sources),
        "briefing_records": sum(source["briefing"] for source in sources),
        "podcast_records": sum(not source["briefing"] for source in sources),
        "origin_country_codes": len({source["country"] for source in sources if source["country"]}),
        "base_languages": len({source["language"].split("-")[0] for source in sources if source["language"] not in {"", "mul", "und"}}),
        "bytes": len(output),
        "excluded": dict(held),
        "note": "Existing seven sources are merged at runtime and retain their identities and terms."
    }
    return output, stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--check", action="store_true", help="Fail if the checked-in asset differs; do not write")
    args = parser.parse_args()
    output, stats = build(args.manifest.read_bytes())
    if args.check:
        if not args.output.is_file() or args.output.read_bytes() != output:
            raise SystemExit("Bundled audio asset is out of date. Run scripts/build-audio-catalogue.py.")
    else:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(output)
    print(json.dumps(stats, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        print("Audio catalogue validation failed:", error, file=sys.stderr)
        raise SystemExit(1)
