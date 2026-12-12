#!/usr/bin/env python3
"""Посёлки у рек для точек спуска лодки (assets/data/river_settlements.json).

Метод (данные OSM, не проверка на месте): узлы place=city/town/village с именем, которые лежат
не дальше MAX_KM от линии waterway=river, у которой суммарная длина реки с этим названием в регионе
не меньше MIN_RIVER_KM (по маленьким речкам на лодке из посёлка обычно не выйти). Подъезд на машине
(у города/пгт до MAX_KM_TOWN) приложение проверяет само (Valhalla), здесь только кандидаты.

Запуск: python3 tools/data/70_river_settlements.py /workspace/safronov-routing
"""
import json, math, os, subprocess, sys, tempfile

REGIONS = ['khakassia', 'altai', 'altai_krai', 'tyva', 'krasnoyarsk']
MAX_KM = 1.5
# Город/посёлок городского типа большой: узел place стоит в центре, до берега бывает дальше.
MAX_KM_TOWN = 4.0
MIN_RIVER_KM = 50.0
PLACES = ('city', 'town', 'village')


def xy(lon, lat, la0):
    return lon * 111.32 * math.cos(la0), lat * 110.57


def geojsonseq(pbf, flt, tmp):
    subprocess.run(['osmium', 'tags-filter', '-O', '-o', tmp, pbf] + flt, check=True, capture_output=True)
    out = subprocess.run(['osmium', 'export', '-f', 'geojsonseq', tmp], check=True, capture_output=True, text=True).stdout
    return [json.loads(l.strip('\x1e')) for l in out.splitlines() if l.strip('\x1e').strip()]


def lines_of(f):
    g = f['geometry']
    if g['type'] == 'LineString':
        return [g['coordinates']]
    if g['type'] == 'MultiLineString':
        return g['coordinates']
    return []


def region(base, code, tmpdir):
    rivers = geojsonseq(os.path.join(base, code + '.river.osm.pbf'), ['w/waterway=river'], os.path.join(tmpdir, 'r.pbf'))
    places = geojsonseq(os.path.join(base, code + '.osm.pbf'), ['n/place=' + ','.join(PLACES)], os.path.join(tmpdir, 'p.pbf'))
    la0 = math.radians(sum(p['geometry']['coordinates'][1] for p in places) / max(1, len(places)))
    total = {}
    segs = []
    for f in rivers:
        name = (f.get('properties') or {}).get('name')
        if not name:
            continue
        for line in lines_of(f):
            for a, b in zip(line, line[1:]):
                ax, ay = xy(a[0], a[1], la0)
                bx, by = xy(b[0], b[1], la0)
                total[name] = total.get(name, 0) + math.hypot(bx - ax, by - ay)
                segs.append((name, ax, ay, bx, by))
    big = {n for n, l in total.items() if l >= MIN_RIVER_KM}
    cell = 2.0
    grid = {}
    for s in segs:
        if s[0] not in big:
            continue
        for gx in range(int(min(s[1], s[3]) // cell), int(max(s[1], s[3]) // cell) + 1):
            for gy in range(int(min(s[2], s[4]) // cell), int(max(s[2], s[4]) // cell) + 1):
                grid.setdefault((gx, gy), []).append(s)
    out = []
    for p in places:
        pr = p.get('properties') or {}
        name = pr.get('name')
        if not name:
            continue
        lon, lat = p['geometry']['coordinates']
        px, py = xy(lon, lat, la0)
        best = None
        for gx in (int(px // cell) - 1, int(px // cell), int(px // cell) + 1):
            for gy in (int(py // cell) - 1, int(py // cell), int(py // cell) + 1):
                for (rn, ax, ay, bx, by) in grid.get((gx, gy), ()):
                    dx, dy = bx - ax, by - ay
                    t = 0 if dx == dy == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
                    d = math.hypot(ax + dx * t - px, ay + dy * t - py)
                    if best is None or d < best[0]:
                        best = (d, rn)
        if best and best[0] <= (MAX_KM_TOWN if pr['place'] in ('city', 'town') else MAX_KM):
            out.append([name, pr['place'], round(lat, 5), round(lon, 5), best[1]])
    order = {'city': 0, 'town': 1, 'village': 2}
    out.sort(key=lambda r: (order[r[1]], r[0]))
    return out


def main(base):
    res = {}
    with tempfile.TemporaryDirectory() as tmp:
        for code in REGIONS:
            res[code] = region(base, code, tmp)
            c = {k: sum(1 for r in res[code] if r[1] == k) for k in PLACES}
            print(code, len(res[code]), c, file=sys.stderr)
    doc = {
        'version': 1,
        'source': 'OpenStreetMap (ODbL): place=village не дальше %g км, city/town не дальше %g км от реки длиной от %g км' % (MAX_KM, MAX_KM_TOWN, MIN_RIVER_KM),
        'fields': ['name', 'place', 'lat', 'lon', 'river'],
        'verified': False,
        'regions': res,
    }
    with open('assets/data/river_settlements.json', 'w', encoding='utf-8') as f:
        json.dump(doc, f, ensure_ascii=False, separators=(',', ':'))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else '/workspace/safronov-routing')
