#!/usr/bin/env python3
"""Downloads the MTA's list of subway stations and writes Shared/Resources/stations.json.

Each entry is one station complex (a place you can walk into), with its platforms: the stop
code used by the live train feeds, the lines that stop there and the words for each direction.
"""
import csv, io, json, os, sys, urllib.request

OUT = sys.argv[1] if len(sys.argv) > 1 else "Shared/Resources/stations.json"


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "stroll"}), timeout=60).read().decode("utf-8-sig")


def candidates():
    # "MTA Subway Stations" on the state's open data site; found by search too in case the id moves.
    yield "39hk-dx4f"
    try:
        found = json.loads(get("https://data.ny.gov/api/catalog/v1?q=MTA%20Subway%20Stations&only=datasets&limit=20"))
        for r in found.get("results", []):
            res = r.get("resource", {})
            print("Found dataset:", res.get("id"), res.get("name"))
            if "gtfs_stop_id" in res.get("columns_field_name", []):
                yield res["id"]
    except Exception as e:
        print("Search failed:", e)


rows = None
for dataset in candidates():
    try:
        raw = get(f"https://data.ny.gov/api/views/{dataset}/rows.csv?accessType=DOWNLOAD")
        rows = list(csv.DictReader(io.StringIO(raw)))
        if rows and any(k.lower().strip() == "gtfs stop id" for k in rows[0]):
            print("Using dataset", dataset)
            break
        rows = None
    except Exception as e:
        print(dataset, "failed:", e)
if not rows:
    sys.exit("Couldn't find the MTA station list")
print("Columns:", list(rows[0].keys()))

def col(row, *names):
    keys = {k.lower().strip(): k for k in row}
    for n in names:
        if n in keys:
            return row[keys[n]].strip()
    raise KeyError(names)

complexes = {}
for r in rows:
    cid = col(r, "complex id")
    stop = col(r, "gtfs stop id")
    lat, lon = float(col(r, "gtfs latitude")), float(col(r, "gtfs longitude"))
    routes = col(r, "daytime routes").split()
    c = complexes.setdefault(cid, {"id": cid, "name": col(r, "stop name"), "borough": col(r, "borough"),
                                   "lats": [], "lons": [], "platforms": []})
    # A complex joining two lines may name its platforms differently ("59 St" and
    # "Lexington Av/59 St"); keep the fuller name.
    if len(col(r, "stop name")) > len(c["name"]):
        c["name"] = col(r, "stop name")
    c["lats"].append(lat); c["lons"].append(lon)
    c["platforms"].append({
        "stop": stop, "routes": routes,
        "north": col(r, "north direction label"), "south": col(r, "south direction label"),
        "lat": round(lat, 6), "lon": round(lon, 6),
    })

out = []
for c in complexes.values():
    out.append({
        "id": c["id"], "name": c["name"], "borough": c["borough"],
        "lat": round(sum(c["lats"]) / len(c["lats"]), 6), "lon": round(sum(c["lons"]) / len(c["lons"]), 6),
        "platforms": c["platforms"],
    })
out.sort(key=lambda c: (c["borough"], c["name"]))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w") as f:
    json.dump(out, f, separators=(",", ":"), ensure_ascii=False)
print(f"{len(rows)} platforms in {len(out)} stations written to {OUT}")
for c in out:
    if "Hunter" in c["name"] or "59 St" in c["name"]:
        print(json.dumps(c))
