#!/usr/bin/env python3
"""Растровый пакет «Спутник» региона: EOxCloudless 2016 (CC BY 4.0) -> PMTiles (JPEG).

Лицензия: слой s2cloudless_3857 (2016) — CC BY 4.0, коммерческое и офлайн-использование разрешено
с подписью «EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus
Sentinel data 2016)». Публичный сервис EOX просит «разумный трафик»: качаем в 2 потока, с паузами,
один раз, и дальше раздаём пакеты из своего релиза.

Запуск: build_sat.py <boundary.geojson> <out.pmtiles> <maxzoom>
Нужны: pip install pmtiles mercantile shapely
"""
import json, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
import mercantile
from shapely.geometry import shape, box
from shapely.prepared import prep
from pmtiles.tile import zxy_to_tileid, TileType, Compression
from pmtiles.writer import Writer

URL = "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg"
UA = "MojNavigator-packbuilder/0.2 (github.com/s-ivan72/safronov; one-time offline pack build)"
ATTR = ("EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH "
        "(Contains modified Copernicus Sentinel data 2016), CC BY 4.0")

def load(path):
    d = json.load(open(path))
    if d.get("type") == "FeatureCollection":
        from shapely.ops import unary_union
        return unary_union([shape(f["geometry"]) for f in d["features"]])
    return shape(d.get("geometry", d))

def tiles_for(geom, maxz):
    g = prep(geom.buffer(0.02))
    w, s, e, n = geom.bounds
    for z in range(0, maxz + 1):
        for t in mercantile.tiles(w, s, e, n, [z]):
            b = mercantile.bounds(t)
            if g.intersects(box(b.west, b.south, b.east, b.north)):
                yield t

def fetch(t):
    url = URL.format(z=t.z, y=t.y, x=t.x)
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
            time.sleep(0.05)
            return t, data
        except Exception as ex:
            time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"не скачан {url}")

def main():
    geom = load(sys.argv[1]); out = sys.argv[2]; maxz = int(sys.argv[3])
    tiles = sorted(tiles_for(geom, maxz), key=lambda t: zxy_to_tileid(t.z, t.x, t.y))
    print(f"{len(tiles)} тайлов", flush=True)
    with open(out, "wb") as f:
        w = Writer(f)
        done = 0
        with ThreadPoolExecutor(2) as ex:
            for t, data in ex.map(fetch, tiles):
                w.write_tile(zxy_to_tileid(t.z, t.x, t.y), data)
                done += 1
                if done % 500 == 0:
                    print(done, flush=True)
        west, south, east, north = geom.bounds
        w.finalize(
            {"tile_type": TileType.JPEG, "tile_compression": Compression.NONE,
             "min_zoom": 0, "max_zoom": maxz,
             "min_lon_e7": int(west * 1e7), "min_lat_e7": int(south * 1e7),
             "max_lon_e7": int(east * 1e7), "max_lat_e7": int(north * 1e7),
             "center_zoom": max(0, maxz - 4),
             "center_lon_e7": int((west + east) / 2 * 1e7), "center_lat_e7": int((south + north) / 2 * 1e7)},
            {"attribution": ATTR, "name": "EOxCloudless 2016", "type": "baselayer", "format": "jpg"},
        )
    print("готово", out, flush=True)

main()
