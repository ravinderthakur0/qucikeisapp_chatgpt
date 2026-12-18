#!/usr/bin/env python3
"""Build a compact stop lookup and route labels from an official GTFS ZIP."""
import argparse
import csv
import io
import json
from pathlib import Path
import zipfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("feed", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
with zipfile.ZipFile(args.feed) as feed:
    def rows(name):
        with feed.open(name) as item:
            yield from csv.DictReader(io.TextIOWrapper(item, encoding="utf-8-sig"))

    info = next(rows("feed_info.txt"), {})
    data = {
        "expires": info.get("feed_end_date"),
        "stops": {r["stop_id"]: [r["stop_name"], float(r["stop_lat"]), float(r["stop_lon"])]
                  for r in rows("stops.txt") if r["stop_lat"] and r["stop_lon"]},
        "routes": {r["route_id"]: [r["route_short_name"] or r["route_long_name"], int(r["route_type"])]
                   for r in rows("routes.txt")},
    }
args.output.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
