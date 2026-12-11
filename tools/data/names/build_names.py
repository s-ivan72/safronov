#!/usr/bin/env python3
"""Пакет «Подписи и данные» региона: названия для офлайн-поиска + избушки.

Вход: geojsonseq из `osmium export` (объекты с name: населённые пункты, реки/ручьи, озёра, вершины...),
границы регионов tools/data/boundaries/<код>.geojson, избушки huts.geojson.
Выход: data_<код>.json = {"version":..., "names":[[name, kind, lat, lon], ...], "huts":[{...}]}

Реки и ручьи в OSM порезаны на много отрезков: склеиваем отрезки с одним именем, а для каждой
связной части берём одну точку (середину самой длинной линии) — так «Большой Пит» находится один раз
(или несколько, если это разные реки с одним именем).
"""
import json, sys, collections
from shapely.geometry import shape, Point
from shapely.ops import unary_union, linemerge
from shapely.prepared import prep
from shapely.strtree import STRtree

REGIONS = ["khakassia", "altai", "altai_krai", "tyva", "krasnoyarsk"]
HUT_REGION = {"khakassia": "khakassia", "altai_republic": "altai", "altai": "altai",
              "altai_krai": "altai_krai", "tyva": "tyva", "krasnoyarsk": "krasnoyarsk"}

def kind_of(p):
    if "place" in p: return p["place"]
    if "waterway" in p: return p["waterway"]
    if p.get("natural") == "water" or p.get("landuse") == "reservoir":
        return p.get("water", "lake") if p.get("water") in ("lake", "reservoir", "pond", "oxbow") else "lake"
    return p.get("natural", "other")

def main(seq, bdir, huts_path, outdir, version):
    bounds = {}
    for r in REGIONS:
        d = json.load(open(f"{bdir}/{r}.geojson"))
        feats = d["features"] if d.get("type") == "FeatureCollection" else [d]
        bounds[r] = prep(unary_union([shape(f.get("geometry", f)) for f in feats]))
    points = collections.defaultdict(list)       # region -> [name, kind, lat, lon]
    lines = collections.defaultdict(list)        # (name, kind) -> [LineString]
    river_geoms = collections.defaultdict(list)  # name -> линии рек с этим именем
    for line in open(seq):
        line = line.strip().lstrip("\x1e")
        if not line: continue
        f = json.loads(line)
        p = f["properties"]
        name = p.get("name:ru") or p.get("name")
        if not name: continue
        if p.get("natural") == "water" and p.get("water") in ("river", "stream", "canal", "riverbank"):
            continue  # площадь русла: реку уже даёт линия waterway
        k = kind_of(p)
        g = shape(f["geometry"])
        if k in ("river", "stream", "canal") and g.geom_type in ("LineString", "MultiLineString"):
            lines[(name, k)].append(g)
            continue
        pt = g if g.geom_type == "Point" else g.representative_point()
        for r in REGIONS:
            if bounds[r].contains(pt):
                points[r].append([name, k, round(pt.y, 5), round(pt.x, 5)])
                break
    for (name, k), gs in lines.items():
        u = unary_union(gs)
        if u.geom_type == "LineString":
            merged = u
        else:
            try:
                merged = linemerge(u)
            except ValueError:
                merged = u
        parts = [g for g in getattr(merged, "geoms", [merged]) if g.geom_type == "LineString"]
        # Части ближе ~5 км друг к другу (цепочкой) считаем одной рекой.
        n = len(parts)
        parent = list(range(n))
        def find(i):
            while parent[i] != i:
                parent[i] = parent[parent[i]]; i = parent[i]
            return i
        tree = STRtree(parts)
        for i, part in enumerate(parts):
            for j in tree.query(part.buffer(0.05)):
                j = int(j)
                if j != i and part.distance(parts[j]) < 0.05:
                    parent[find(i)] = find(j)
        groups = collections.defaultdict(list)
        for i in range(n):
            groups[find(i)].append(parts[i])
        river_geoms[name].extend(parts)
        for c in groups.values():
            longest = max(c, key=lambda x: x.length)
            pt = longest.interpolate(0.5, normalized=True)
            for r in REGIONS:
                if bounds[r].contains(pt):
                    points[r].append([name, k, round(pt.y, 5), round(pt.x, 5)])
                    break
    # Озёра-«протоки» с именем реки рядом с ней (части русла в OSM) — не нужны в поиске.
    for r in REGIONS:
        keep = []
        for x in points[r]:
            if x[1] in ("lake", "oxbow") and x[0] in river_geoms:
                pt = Point(x[3], x[2])
                if any(g.distance(pt) < 0.03 for g in river_geoms[x[0]]):
                    continue
            keep.append(x)
        points[r] = keep
    huts = collections.defaultdict(list)
    for f in json.load(open(huts_path))["features"]:
        p = f["properties"]; lon, lat = f["geometry"]["coordinates"]
        pt = Point(lon, lat)
        reg = next((r for r in REGIONS if bounds[r].contains(pt)), None)
        if reg is None: continue
        huts[reg].append({"name": p.get("name") or "", "kind": p.get("kind") or "hut",
                          "near_river": bool(p.get("near_river")), "river_dist_m": p.get("river_dist_m"),
                          "lat": round(lat, 5), "lon": round(lon, 5)})
    for r in REGIONS:
        names = sorted({tuple(x) for x in points[r]}, key=lambda x: x[0])
        out = {"version": version, "region": r, "names": [list(x) for x in names], "huts": huts[r]}
        with open(f"{outdir}/data_{r}.json", "w") as fo:
            json.dump(out, fo, ensure_ascii=False, separators=(",", ":"))
        print(r, len(names), "названий,", len(huts[r]), "избушек")

if __name__ == "__main__":
    main(*sys.argv[1:6])
