#!/usr/bin/env python3
"""v0.3.0: «водный пакет» региона (речной граф с течением + паромные линии) из OSM.

Вход: <src>/<регион>.osm.pbf (вырезки шага 20_extract_regions.sh), границы tools/data/boundaries/<регион>.geojson.
Выход: <out>/water_<регион>.bin.gz, <out>/ferries_<регион>.json (для чтения глазами), <out>/summary.json.
Нужен osmium-tool. Запуск:
  python3 tools/data/50_multimodal.py --src tools/data/work --out tools/data/work/water [--tol 25]

Течение (ПО УМОЛЧАНИЮ, требует проверки):
  Направление: по направлению линии OSM waterway=river (линия рисуется по течению).
  Скорость течения по «классу» реки = длина связной цепочки реки с этим названием во всех 5 регионах:
    >= 500 км: 4 км/ч;  100..500 км: 3 км/ч;  < 100 км или без названия: 2 км/ч;
    в горных регионах (Республика Алтай, Тыва) +2 км/ч.
  Водохранилища в OSM часто размечены той же линией реки, течение там почти нулевое: не учитываем (требует проверки).

Формат water_<регион>.bin (затем gzip). Числа: varuint (LEB128), zz = zigzag-varint.
  'MNWP' (4 байта), version u8 = 2
  nodeCount; узлы: lon,lat в 1e-5 град, zz дельтой к предыдущему узлу
  edgeCount; рёбра: from, to (from -> to = ВНИЗ по течению), lengthM (по исходной линии),
    nameIdx (0 = нет, иначе 1+индекс), currentDkmh (течение, десятые км/ч),
    ptCount, промежуточные точки zz дельтой от узла from
  ferryCount; паромы: nameIdx, durationS (0 = неизвестно), lengthM, ptCount (>=2),
    первая точка zz от (0,0), остальные zz дельтой
  nameCount; имена: len + UTF-8
Узлы графа: концы рек и места, где сходятся две и более реки (общая точка OSM).
Плотины (waterway=dam): отрезок реки через плотину выкидывается, лодочный путь через плотину невозможен.
"""
import argparse, gzip, json, math, os, subprocess, sys

REGIONS = ['khakassia', 'altai', 'altai_krai', 'tyva', 'krasnoyarsk']
MOUNTAIN = {'altai', 'tyva'}

def current_kmh(name_len_km, region):
    if name_len_km >= 500: c = 4.0
    elif name_len_km >= 100: c = 3.0
    else: c = 2.0
    if region in MOUNTAIN: c += 2.0
    return c

BOUNDARIES = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'boundaries')

def opl_lines(pbf, filt, out_tmp):
    # Сначала фильтр по тегам, затем обрезка по границе региона: в вырезке -s smart -S types=any
    # отношения достраиваются целиком, и туда попадают реки далеко за регионом (Енисей до Карского моря).
    # complete_ways: линия, пересекающая границу, сохраняется целиком (реки не рвутся на границе).
    region = os.path.basename(pbf).split('.')[0]
    pre = out_tmp + '.pre.osm.pbf'
    subprocess.run(['osmium', 'tags-filter', '-O', '-o', pre, pbf] + filt, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(['osmium', 'extract', '-p', os.path.join(BOUNDARIES, region + '.geojson'), '-s', 'complete_ways',
                    '-O', '-o', out_tmp, pre], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.remove(pre)
    p = subprocess.Popen(['osmium', 'add-locations-to-ways', '--keep-untagged-nodes', '-f', 'opl', out_tmp, '-o', '-'],
                         stdout=subprocess.PIPE, text=True)
    for line in p.stdout:
        yield line.rstrip('\n')
    p.wait()

def unesc(s):
    out, i = [], 0
    while i < len(s):
        if s[i] == '%':
            j = s.index('%', i + 1); out.append(chr(int(s[i + 1:j], 16))); i = j + 1
        else:
            out.append(s[i]); i += 1
    return ''.join(out)

def parse_tags(t):
    tags = {}
    for kv in (t.split(',') if t else []):
        if '=' in kv:
            k, v = kv.split('=', 1); tags[unesc(k)] = unesc(v)
    return tags

def parse(lines):
    ways, rels = {}, {}
    for l in lines:
        if not l: continue
        f = {p[0]: p[1:] for p in l.split(' ')}
        typ, oid = l[0], int(l.split(' ')[0][1:])
        if typ == 'w':
            nodes = []
            for n in f.get('N', '').split(','):
                if not n: continue
                if 'x' not in n: nodes = None; break
                nid, rest = n[1:].split('x'); x, y = rest.split('y')
                nodes.append((int(nid), float(x), float(y)))
            ways[oid] = (parse_tags(f.get('T', '')), nodes)
        elif typ == 'r':
            mem = [int(m.split('@')[0][1:]) for m in f.get('M', '').split(',') if m.startswith('w')]
            rels[oid] = (parse_tags(f.get('T', '')), mem)
    return ways, rels

def hav(lon1, lat1, lon2, lat2):
    r = 6371008.8; p = math.radians
    a = math.sin(p(lat2 - lat1) / 2) ** 2 + math.cos(p(lat1)) * math.cos(p(lat2)) * math.sin(p(lon2 - lon1) / 2) ** 2
    return 2 * r * math.asin(min(1, math.sqrt(a)))

def length_m(pts): return sum(hav(*pts[i], *pts[i + 1]) for i in range(len(pts) - 1))

def dp(pts, tol):
    if tol <= 0 or len(pts) < 3: return pts
    lat0 = math.radians(sum(p[1] for p in pts) / len(pts)); kx = 111320 * math.cos(lat0); ky = 110540
    xy = [(p[0] * kx, p[1] * ky) for p in pts]
    keep = [False] * len(pts); keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        (x1, y1), (x2, y2) = xy[a], xy[b]; dx, dy = x2 - x1, y2 - y1; L = math.hypot(dx, dy)
        best, bi = -1, -1
        for i in range(a + 1, b):
            x, y = xy[i]
            d = abs(dy * (x - x1) - dx * (y - y1)) / L if L > 0 else math.hypot(x - x1, y - y1)
            if d > best: best, bi = d, i
        if best > tol:
            keep[bi] = True; stack += [(a, bi), (bi, b)]
    return [p for p, k in zip(pts, keep) if k]

def uv(n, buf):
    while True:
        b = n & 0x7f; n >>= 7
        if n: buf.append(b | 0x80)
        else: buf.append(b); return

def zz(n, buf): uv((n << 1) ^ (n >> 63), buf)
def q(v): return round(v * 1e5)

def ferries(region, src, tmp):
    ways, rels = parse(opl_lines(f'{src}/{region}.osm.pbf', ['w/route=ferry', 'r/route=ferry'], tmp))
    out = {}
    for wid, (tags, nodes) in ways.items():
        if tags.get('route') == 'ferry' and nodes and len(nodes) >= 2: out[wid] = (tags, nodes, None)
    for rid, (rtags, mem) in rels.items():
        for wid in mem:
            if wid in ways and wid not in out and ways[wid][1] and len(ways[wid][1]) >= 2:
                out[wid] = (ways[wid][0], ways[wid][1], rtags)
    feats = []
    for wid, (tags, nodes, rtags) in sorted(out.items()):
        pts = [(x, y) for _, x, y in nodes]
        feats.append({'id': wid, 'name': tags.get('name') or (rtags or {}).get('name') or '',
                      'lenM': round(length_m(pts)),
                      'duration': tags.get('duration') or (rtags or {}).get('duration'),
                      'c': [[q(x), q(y)] for x, y in pts]})
    return feats, len(rels)

def parse_duration(s):
    if not s: return 0
    s = s.strip()
    if s.isdigit(): return int(s) * 60
    p = s.split(':')
    if 2 <= len(p) <= 3 and all(x.isdigit() for x in p):
        h, m = int(p[0]), int(p[1]); sec = int(p[2]) if len(p) == 3 else 0
        if m < 60 and sec < 60: return h * 3600 + m * 60 + sec
    return 0

def dams(region, src, tmp):
    """Плотины (waterway=dam): отрезки линий и контуров. Лодка через плотину не проходит."""
    ways, _ = parse(opl_lines(f'{src}/{region}.osm.pbf', ['w/waterway=dam'], tmp))
    segs = []
    for tags, nodes in ways.values():
        if tags.get('waterway') != 'dam' or not nodes or len(nodes) < 2: continue
        for i in range(1, len(nodes)):
            segs.append((nodes[i - 1][1], nodes[i - 1][2], nodes[i][1], nodes[i][2]))
    grid = {}
    for k, (x1, y1, x2, y2) in enumerate(segs):
        for gx in range(int(math.floor(min(x1, x2) / 0.05)), int(math.floor(max(x1, x2) / 0.05)) + 1):
            for gy in range(int(math.floor(min(y1, y2) / 0.05)), int(math.floor(max(y1, y2) / 0.05)) + 1):
                grid.setdefault((gx, gy), []).append(k)
    return len([w for w in ways.values() if w[0].get('waterway') == 'dam']), segs, grid

def _cross(a, b, c, d):
    def o(p, q, r): return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    d1, d2, d3, d4 = o(c, d, a), o(c, d, b), o(a, b, c), o(a, b, d)
    return ((d1 > 0) != (d2 > 0)) and ((d3 > 0) != (d4 > 0))

def dam_cuts(pts, dam):
    """Номера отрезков линии (i: от точки i-1 к точке i), которые пересекают плотину."""
    _, segs, grid = dam
    out = []
    if not segs: return out
    for i in range(1, len(pts)):
        (x1, y1), (x2, y2) = pts[i - 1], pts[i]
        seen = set()
        for gx in range(int(math.floor(min(x1, x2) / 0.05)), int(math.floor(max(x1, x2) / 0.05)) + 1):
            for gy in range(int(math.floor(min(y1, y2) / 0.05)), int(math.floor(max(y1, y2) / 0.05)) + 1):
                for k in grid.get((gx, gy), ()):
                    if k in seen: continue
                    seen.add(k)
                    s = segs[k]
                    if _cross((x1, y1), (x2, y2), (s[0], s[1]), (s[2], s[3])):
                        out.append(i); break
                if out and out[-1] == i: break
            if out and out[-1] == i: break
    return out

def rivers(region, src, tmp, tol, dam=None):
    ways, _ = parse(opl_lines(f'{src}/{region}.osm.pbf', ['w/waterway=river'], tmp))
    ways = {k: v for k, v in ways.items() if v[0].get('waterway') == 'river' and v[1] and len(v[1]) >= 2}
    use = {}
    for tags, nodes in ways.values():
        for i, (nid, _, _) in enumerate(nodes):
            use[nid] = use.get(nid, 0) + (2 if i in (0, len(nodes) - 1) else 1)
    node_idx, node_xy, edges = {}, [], []
    damcuts = [0]
    raw_pts = simp_pts = 0
    def nidx(nid, x, y):
        if nid not in node_idx: node_idx[nid] = len(node_xy); node_xy.append((q(x), q(y)))
        return node_idx[nid]
    for wid, (tags, nodes) in ways.items():
        raw_pts += len(nodes); nm = tags.get('name', ''); start = 0
        for i in range(1, len(nodes)):
            if i == len(nodes) - 1 or use[nodes[i][0]] >= 2:
                seg = nodes[start:i + 1]
                # Плотина: выкидываем отрезок через неё, река распадается на две части (лодкой не пройти).
                cuts = dam_cuts([(x, y) for _, x, y in seg], dam) if dam is not None else []
                damcuts[0] += len(cuts)
                bounds = [0] + [c for k in cuts for c in (k - 1, k)] + [len(seg) - 1]
                for s0, s1 in zip(bounds[0::2], bounds[1::2]):
                    part = seg[s0:s1 + 1]
                    if len(part) < 2: continue
                    pts = [(x, y) for _, x, y in part]
                    L = length_m(pts); sp = dp(pts, tol); simp_pts += len(sp)
                    a = nidx(part[0][0], *pts[0]); b = nidx(part[-1][0], *pts[-1])
                    edges.append([a, b, round(L), nm, [(q(x), q(y)) for x, y in sp[1:-1]], part[0][0], part[-1][0]])
                start = i
    return {'nodes': node_xy, 'edges': edges, 'ways': len(ways), 'rawPoints': raw_pts, 'simplifiedPoints': simp_pts, 'damCuts': damcuts[0]}

def encode(region, rv, fe, name_len):
    names, name_idx = [], {}
    def ni(nm):
        if not nm: return 0
        if nm not in name_idx: name_idx[nm] = len(names); names.append(nm)
        return name_idx[nm] + 1
    buf = bytearray(b'MNWP'); buf.append(2)
    nodes = rv['nodes']; uv(len(nodes), buf); px = py = 0
    for x, y in nodes: zz(x - px, buf); zz(y - py, buf); px, py = x, y
    uv(len(rv['edges']), buf)
    cls = {}
    for a, b, L, nm, mid, ida, idb in rv['edges']:
        c = current_kmh(name_len.get((nm, ida), 0) / 1000 if nm else 0, region)
        cls[c] = cls.get(c, 0) + L
        uv(a, buf); uv(b, buf); uv(L, buf); uv(ni(nm), buf); uv(round(c * 10), buf); uv(len(mid), buf)
        px, py = nodes[a]
        for x, y in mid: zz(x - px, buf); zz(y - py, buf); px, py = x, y
    uv(len(fe), buf)
    for f in fe:
        uv(ni(f['name']), buf); uv(parse_duration(f['duration']), buf); uv(f['lenM'], buf); uv(len(f['c']), buf)
        px = py = 0
        for x, y in f['c']: zz(x - px, buf); zz(y - py, buf); px, py = x, y
    uv(len(names), buf)
    for nm in names:
        e = nm.encode('utf-8'); uv(len(e), buf); buf += e
    return bytes(buf), {str(k): round(v / 1000) for k, v in sorted(cls.items())}

def components(rv):
    parent = list(range(len(rv['nodes'])))
    def find(i):
        while parent[i] != i: parent[i] = parent[parent[i]]; i = parent[i]
        return i
    for a, b, *_ in rv['edges']: parent[find(a)] = find(b)
    comps = {}
    for a, b, L, *_ in rv['edges']: r = find(a); comps[r] = comps.get(r, 0) + L
    return len(comps), round(max(comps.values()) / 1000) if comps else 0

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--src', required=True); ap.add_argument('--out', required=True)
    ap.add_argument('--tol', type=float, default=25.0); ap.add_argument('--regions', default=','.join(REGIONS))
    a = ap.parse_args(); os.makedirs(a.out, exist_ok=True); tmp = os.path.join(a.out, '_tmp.osm.pbf')
    regions = a.regions.split(','); data = {}; name_len = {}
    for r in regions:
        fe, nrel = ferries(r, a.src, tmp); dm = dams(r, a.src, tmp); rv = rivers(r, a.src, tmp, a.tol, dm); rv['dams'] = dm[0]
        data[r] = (fe, nrel, rv)
    os.remove(tmp)
    # Длина реки = связная цепочка рёбер с одним названием (через общие точки OSM, в том числе между регионами).
    # Так десятки разных «Каменок» не складываются в одну большую реку.
    parent = {}
    def find(k):
        parent.setdefault(k, k)
        while parent[k] != k: parent[k] = parent[parent[k]]; k = parent[k]
        return k
    for r in regions:
        for _, _, L, nm, _, ida, idb in data[r][2]['edges']:
            if nm: parent[find((nm, ida))] = find((nm, idb))
    chain_len = {}
    for r in regions:
        for _, _, L, nm, _, ida, idb in data[r][2]['edges']:
            if nm: k = find((nm, ida)); chain_len[k] = chain_len.get(k, 0) + L
    for k in list(parent): name_len[k] = chain_len.get(find(k), 0)
    # Одинаковые рёбра на границе регионов считаются дважды (требует проверки, влияние небольшое).
    summary = {'tolM': a.tol, 'regions': {}}
    for r in regions:
        fe, nrel, rv = data[r]
        raw, cls = encode(r, rv, fe, name_len)
        gz = gzip.compress(raw, 9)
        open(f'{a.out}/water_{r}.bin.gz', 'wb').write(gz)
        open(f'{a.out}/ferries_{r}.json', 'w').write(json.dumps({'region': r, 'ferries': fe}, ensure_ascii=False))
        nc, big = components(rv)
        summary['regions'][r] = {
            'ferries': len(fe), 'ferryRelations': nrel, 'ferriesWithDuration': sum(1 for f in fe if parse_duration(f['duration'])),
            'riverWays': rv['ways'], 'nodes': len(rv['nodes']), 'edges': len(rv['edges']),
            'lengthKm': round(sum(e[2] for e in rv['edges']) / 1000), 'rawPoints': rv['rawPoints'],
            'simplifiedPoints': rv['simplifiedPoints'], 'components': nc, 'largestComponentKm': big,
            'kmByCurrentKmh': cls, 'dams': rv['dams'], 'damCuts': rv['damCuts'], 'binBytes': len(raw), 'gzBytes': len(gz)}
        print(r, json.dumps(summary['regions'][r], ensure_ascii=False), flush=True)
    top = sorted(chain_len.items(), key=lambda kv: -kv[1])[:12]
    summary['longestRiversKm'] = {k[0]: round(v / 1000) for k, v in top}
    print('top', summary['longestRiversKm'])
    json.dump(summary, open(f'{a.out}/summary.json', 'w'), ensure_ascii=False, indent=1)

if __name__ == '__main__':
    main()
