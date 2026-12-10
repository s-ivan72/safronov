#!/usr/bin/env bash
# Необязательно. Обновить tools/data/boundaries/*.geojson из Overpass API (нужен интернет).
# Пример использования: ./15_refresh_boundaries.sh https://overpass-api.de/api/interpreter
# Публичные Overpass-серверы бывают недоступны; при сбое пробуйте другое зеркало.
# Требует python3 с пакетом shapely (pip install shapely). Не проверялось в CI (требует проверки).
source "$(dirname "$0")/config.sh"
OVERPASS="${1:-https://overpass-api.de/api/interpreter}"
OUT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/boundaries"
python3 - "$OVERPASS" "$OUT" "${REGIONS[@]}" <<'PY'
import json, sys, urllib.parse, urllib.request
from shapely.geometry import LineString, mapping
from shapely.ops import linemerge, polygonize, unary_union

overpass, out, *regions = sys.argv[1:]
for entry in regions:
    code, rel = entry.split(":")
    q = f"[out:json][timeout:240];rel(id:{rel});out geom;"
    data = urllib.parse.urlencode({"data": q}).encode()
    j = json.loads(urllib.request.urlopen(urllib.request.Request(overpass, data), timeout=300).read())
    outer = []
    for m in j["elements"][0]["members"]:
        if m["type"] == "way" and m.get("geometry") and m["role"] != "inner":
            outer.append(LineString([(p["lon"], p["lat"]) for p in m["geometry"]]))
    poly = unary_union(list(polygonize(unary_union(linemerge(outer)))))
    fc = {"type": "FeatureCollection", "features": [{"type": "Feature",
          "properties": {"osm_relation": int(rel)}, "geometry": mapping(poly)}]}
    with open(f"{out}/{code}.geojson", "w", encoding="utf-8") as f:
        json.dump(fc, f, separators=(",", ":"), ensure_ascii=False)
    print(code, poly.geom_type, poly.is_valid)
PY
