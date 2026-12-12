#!/usr/bin/env python3
"""Координаты ледовых переправ из набора assets/data/ice_crossings.json по данным OSM.

Метод (не измерение на месте!): берём населённый пункт из источника (узел place=* с таким name
в регионе) и реку из источника (waterway=river с таким name); точка переправы = ближайшая к
населённому пункту точка реки (не дальше MAX_KM). Если рядом (до FERRY_KM) есть паромная линия OSM,
пишем её название: это подсказка, а не доказательство. Все координаты помечаются coordVerified=false.

Запуск: python3 tools/data/60_ice_crossings_coords.py /workspace/safronov-routing
"""
import json, math, os, subprocess, sys

MAX_KM = 6.0
FERRY_KM = 5.0
# Переправы, у которых в OSM есть паромная линия с тем же названием, что в источнике.
FERRY_HINTS = {'ty-ust-buren': 'Сарыг-Сеп - Балгазын', 'ty-enisey-eylig-khem': 'Шагонар - Эйлиг-Хем'}
HINTS = {
    'kr-taseeva-pervomaysk': ('Первомайск', ['Тасеева']),
    'kr-angara-rybnoe': ('Рыбное', ['Ангара']),
    'kr-enisey-yuzhakovo': ('Южаково', ['Енисей']),
    'ty-enisey-eylig-khem': ('Эйлиг-Хем', ['Енисей', 'Улуг-Хем']),
    'ty-belbey': ('Бельбей', ['Малый Енисей', 'Каа-Хем']),
    'ra-barangol': ('Барангол', ['Катунь']),
    'ra-kanachak': ('Каначак', ['Бия']),
    'ra-daybovo': ('Дайбово', ['Бия']),
    'ra-katanda': ('Катанда', ['Катунь']),
    'ra-krasnoyarka': ('Красноярка', ['Кокса']),
    'ak-kamen-ob': ('Камень-на-Оби', ['Обь']),
    'kh-arbaty-kharachul': ('Арбаты', ['Абакан']),
}


def km(a, b):
    la = math.radians((a[1] + b[1]) / 2)
    dx = (a[0] - b[0]) * 111.32 * math.cos(la)
    dy = (a[1] - b[1]) * 110.57
    return math.hypot(dx, dy)


def seg_nearest(p, a, b):
    la = math.cos(math.radians(p[1]))
    ax, ay, bx, by, px, py = a[0] * la, a[1], b[0] * la, b[1], p[0] * la, p[1]
    dx, dy = bx - ax, by - ay
    t = 0 if dx == dy == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def geojsonseq(pbf, flt, tmp):
    subprocess.run(['osmium', 'tags-filter', '-O', '-o', tmp, pbf] + flt, check=True, capture_output=True)
    out = subprocess.run(['osmium', 'export', '-f', 'geojsonseq', '-u', 'type_id', tmp], check=True, capture_output=True, text=True).stdout
    return [json.loads(l.strip('\x1e')) for l in out.splitlines() if l.strip('\x1e').strip()]


def main(base):
    path = 'assets/data/ice_crossings.json'
    data = json.load(open(path, encoding='utf-8'))
    cache = {}
    report = []
    for c in data['crossings']:
        h = HINTS.get(c['id'])
        fh = FERRY_HINTS.get(c['id'])
        for k in ('lat', 'lon', 'coordMethod', 'coordVerified', 'nearFerry'):
            c.pop(k, None)
        if fh:
            fl = json.load(open(f'{base}/water/ferries_{c["region"]}.json', encoding='utf-8'))['ferries']
            m = [f for f in fl if f.get('name') == fh]
            if len(m) == 1:
                cs = [(x / 1e5, y / 1e5) for x, y in m[0]['c']]
                mid = cs[len(cs) // 2] if len(cs) > 2 else ((cs[0][0] + cs[-1][0]) / 2, (cs[0][1] + cs[-1][1]) / 2)
                c['lat'], c['lon'] = round(mid[1], 5), round(mid[0], 5)
                c['coordVerified'] = False
                c['coordMethod'] = f'OSM: середина паромной линии «{fh}» (way {m[0]["id"]}); название совпадает с источником. Требует проверки на месте.'
                c['nearFerry'] = f'{fh} (0 км)'
                report.append((c['id'], f'{c["lat"]}, {c["lon"]} · по паромной линии OSM'))
                continue
        if not h:
            report.append((c['id'], 'нет подсказки (река в источнике не названа) — без координат'))
            continue
        reg = c['region']
        if reg not in cache:
            places = geojsonseq(f'{base}/{reg}.osm.pbf', ['n/place'], '/tmp/ic_places.pbf')
            rivers = geojsonseq(f'{base}/{reg}.river.osm.pbf', ['w/waterway=river'], '/tmp/ic_rivers.pbf')
            ferries = json.load(open(f'{base}/water/ferries_{reg}.json', encoding='utf-8'))
            cache[reg] = (places, rivers, ferries)
        places, rivers, ferries = cache[reg]
        pts = [f for f in places if f['properties'].get('name') == h[0]]
        best = None
        for pl in pts:
            p = pl['geometry']['coordinates']
            for rv in rivers:
                if rv['properties'].get('name') not in h[1] or rv['geometry']['type'] != 'LineString':
                    continue
                cs = rv['geometry']['coordinates']
                for a, b in zip(cs, cs[1:]):
                    q = seg_nearest(p, a, b)
                    d = km(p, q)
                    if best is None or d < best[0]:
                        best = (d, q, pl, rv['properties'].get('name'))
        if best is None or best[0] > MAX_KM:
            report.append((c['id'], f'не найдено: мест «{h[0]}» {len(pts)}, ближайшая река {None if best is None else round(best[0], 1)} км'))
            continue
        d, q, pl, rname = best
        near = None
        fl = ferries if isinstance(ferries, list) else ferries.get('ferries', [])
        for f in fl:
            coords = [(x / 1e5, y / 1e5) for x, y in f.get('c', [])]
            for pt in coords:
                dd = km(q, pt)
                if dd <= FERRY_KM and (near is None or dd < near[0]):
                    near = (dd, f.get('name') or 'без названия')
        c['lat'] = round(q[1], 5)
        c['lon'] = round(q[0], 5)
        c['coordVerified'] = False
        c['coordMethod'] = (f'OSM: ближайшая точка реки «{rname}» к н.п. «{h[0]}» ({pl["id"]}, {d:.1f} км); '
                            f'мест с таким названием в регионе: {len(pts)}. Требует проверки на месте.')
        if near:
            c['nearFerry'] = f'{near[1]} ({near[0]:.1f} км)'
        report.append((c['id'], f'{c["lat"]}, {c["lon"]} · до реки {d:.1f} км · мест {len(pts)} · паром: {c.get("nearFerry")}'))
    json.dump(data, open(path, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    for r in report:
        print(*r, sep=': ')


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else '/workspace/safronov-routing')
