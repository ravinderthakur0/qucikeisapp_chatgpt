#!/usr/bin/env python3
"""Verify the public migration API. Status 75 means D1 is still importing."""
import argparse
import json
import subprocess
from urllib.parse import urlencode, urlsplit


def check(host, require_complete):
    origin = f"https://{host}"

    def get(path, params=None):
        url = origin + path + ("?" + urlencode(params) if params else "")
        raw = subprocess.check_output(
            ["curl", "-sS", "--max-time", "12", "-w", "\n%{http_code}", url],
            text=True,
        )
        payload, status = raw.rsplit("\n", 1)
        if status not in {"200", "503"}:
            raise RuntimeError(f"{path} returned HTTP {status}")
        return json.loads(payload)

    health = get("/health")
    if require_complete and health == {"status": "importing"}:
        return 75
    if require_complete:
        assert health == {"status": "ok", "records": 120308}, health
    query = {"kind": "radio", "q": "0", "language": "de", "country": "DE", "limit": 1}
    first = get("/v1/search", query)
    assert first["items"] and first["nextCursor"]
    next_page = get("/v1/search", {**query, "cursor": first["nextCursor"]})
    assert next_page["items"] and next_page["items"][0]["id"] != first["items"][0]["id"]
    for result in first["items"] + next_page["items"]:
        assert result["country"] == "DE" and result["language"].startswith("de")
        assert "0" in result["title"] and all(urlsplit(url).hostname != host for url in result["streams"])
    if require_complete:
        assert first["complete"] and next_page["complete"]
        brief = get("/v1/search", {"kind": "brief", "language": "en", "category": "sports"})
        assert brief["items"] and all(item["category"].lower() == "sports" for item in brief["items"])
        podcast = get("/v1/search", {"kind": "podcast", "q": "the", "limit": 1})
        assert podcast["items"] and podcast["complete"]
    print(json.dumps({"health": health["status"], "search": "pass",
                      "language_country_filters": "pass", "pagination": "pass",
                      "direct_broadcaster_urls": "pass",
                      "full_catalogue": first["complete"]}))
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="terminal.quickies.online")
    parser.add_argument("--allow-partial", action="store_true")
    args = parser.parse_args()
    raise SystemExit(check(args.host, not args.allow_partial))
