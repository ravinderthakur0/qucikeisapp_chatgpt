#!/usr/bin/env python3
"""Find official, free-to-access Canadian GTFS candidates near a location."""
import argparse
import csv
import io
import json
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("latitude", type=float)
parser.add_argument("longitude", type=float)
parser.add_argument("--csv", help="Use a local copy of Mobility Database feeds_v2.csv")
args = parser.parse_args()

if args.csv:
    with open(args.csv, encoding="utf-8-sig", newline="") as file:
        rows = list(csv.DictReader(file))
else:
    request = Request("https://files.mobilitydatabase.org/feeds_v2.csv",
                      headers={"User-Agent": "Quickies/2.1 (+https://quickies.online)"})
    with urlopen(request, timeout=25) as response:
        data = response.read(16_000_001)
    if len(data) > 16_000_000:
        parser.error("Mobility Database catalogue exceeds the download limit")
    rows = list(csv.DictReader(io.StringIO(data.decode("utf-8-sig"))))

canadian = {row["id"]: row for row in rows
            if row["location.country_code"] == "CA" and row["status"] == "active"}

def covers(row):
    area = row if row["data_type"] == "gtfs" else canadian.get(row["static_reference"], row)
    def value(name):
        return float(area[f"location.bounding_box.{name}"])
    try:
        return (value("minimum_latitude") <= args.latitude <= value("maximum_latitude")
                and value("minimum_longitude") <= args.longitude <= value("maximum_longitude"))
    except ValueError:
        return False

result = []
for row in canadian.values():
    endpoint = row["urls.direct_download"]
    parsed = urlsplit(endpoint)
    if (row["data_type"] not in {"gtfs", "gtfs-rt"} or
        row["is_official"].lower() not in {"true", "1"} or
        row["urls.authentication_type"] != "0" or parsed.scheme not in {"https", "http"} or
        parsed.username or parsed.password or not covers(row)):
        continue
    result.append({"id": row["id"], "type": row["entity_type"] or row["data_type"],
                   "provider": row["provider"], "endpoint": endpoint,
                   "licence": row["urls.license"] or None})
print(json.dumps(result, ensure_ascii=False, indent=2))
