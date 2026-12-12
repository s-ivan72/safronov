#!/usr/bin/env python3
"""v0.3.0, шаг 1: паромные линии и речной граф из OSM для пяти регионов.

Вход: <src>/<регион>.osm.pbf (вырезки шага 20_extract_regions.sh).
Выход: <out>/ferries_<регион>.json, <out>/rivers_<регион>.bin.gz, <out>/summary.json.
Нужен osmium-tool. Запуск:
  python3 tools/data/50_multimodal.py --src tools/data/work --out tools/data/work/multimodal [--tol 25]

Формат rivers_<регион>.bin (затем gzip), все числа little-endian:
  magic 'MNRV' (4 байта), version u8 = 1
  nodeCount varuint; затем для каждого узла lon,lat в 1e-5 град (zigzag-varint, дельта к предыдущему узлу)
  edgeCount varuint; для каждого ребра:
    from varuint, to varuint (индексы узлов), lengthM varuint (метры, по исходной геометрии),
    nameIdx varuint (0 = без имени, иначе 1+индекс в таблице имён),
    ptCount varuint (промежуточные точки), затем точки zigzag-varint дельтой от узла from (1e-5 град)
  nameCount varuint; для каждого имени: len varuint + UTF-8 байты
Узлы графа: концы рек и места, где сходятся две и более реки (общая точка OSM).
"""
import argparse, gzip, json, math, os, subprocess, sys, urllib.parse

REGIONS = ['khakassia', 'altai', 'altai_krai', 'tyva', 'krasnoyarsk']

def opl_lines(pbf, filt, out_tmp):
    subprocess.run(['osmium', 'tags-filter', '-O', '-o', out_tmp, pbf] + filt, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    p = subprocess.Popen(['osmium', 'add-locations-to-ways', '--keep-untagged-nodes', '-f', 'opl', out_tmp, '-o', '-'],
                         stdout=subprocess.PIPE, text=True)
    for line in p.stdout:
        yield line.rstrip('\n')
    p.wait()

def unesc(s):
    # OPL: спецсимволы как %xxxx%
    out, i = [], 0
    while i < len(s):
        if s[i] == '%':
            j = s.index('%', i + 1)
            out.append(chr(int(s[i + 1:j], 16))); i = j + 1
        else:
            out.append(s[i]); i += 1
    return ''.join(out)

def parse_tags(t):
    tags = {}
    if not t: return tags
    for kv in t.split(','):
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

def length_m(pts):
    return sum(hav(*pts[i], *pts[i + 1]) for i in range(len(pts) - 1))

def dp(pts, tol):
    """Дуглас-Пекер в метрах (локальная равнопромежуточная проекция)."""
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
        if tags.get('route') == 'ferry' and nodes:
            out[wid] = (tags, nodes, None)
    rel_only = 0
    for rid, (rtags, mem) in rels.items():
        for wid in mem:
            if wid in ways and wid not in out and ways[wid][1]:
                out[wid] = (ways[wid][0], ways[wid][1], rtags); rel_only += 1
    feats = []
    for wid, (tags, nodes, rtags) in sorted(out.items()):
        pts = [(x, y) for _, x, y in nodes]
        nm = tags.get('name') or (rtags or {}).get('name') or ''
        feats.append({'id': wid, 'name': nm, 'lenM': round(length_m(pts)),
                      'duration': tags.get('duration') or (rtags or {}).get('duration'),
                      'motorVehicle': tags.get('motor_vehicle') or tags.get('motorcar'),
                      'seasonal': tags.get('seasonal') or tags.get('opening_hours'),
                      'c': [[q(x), q(y)] for x, y in pts]})
    return feats, len(rels), rel_only

def rivers(region, src, tmp, tol):
    ways, _ = parse(opl_lines(f'{src}/{region}.osm.pbf', ['w/waterway=river'], tmp))
    ways = {k: v for k, v in ways.items() if v[0].get('waterway') == 'river' and v[1] and len(v[1]) >= 2}
    use = {}
    for tags, nodes in ways.values():
        for i, (nid, _, _) in enumerate(nodes):
            use[nid] = use.get(nid, 0) + (2 if i in (0, len(nodes) - 1) else 1)
    node_idx, node_xy, edges, names, name_idx = {}, [], [], [], {}
    raw_pts = 0; total_len = 0.0; simp_pts = 0
    def nidx(nid, x, y):
        if nid not in node_idx:
            node_idx[nid] = len(node_xy); node_xy.append((q(x), q(y)))
        return node_idx[nid]
    for wid, (tags, nodes) in ways.items():
        raw_pts += len(nodes)
        nm = tags.get('name', '')
        ni = 0
        if nm:
            if nm not in name_idx: name_idx[nm] = len(names); names.append(nm)
            ni = name_idx[nm] + 1
        start = 0
        for i in range(1, len(nodes)):
            if i == len(nodes) - 1 or use[nodes[i][0]] >= 2:
                seg = nodes[start:i + 1]; pts = [(x, y) for _, x, y in seg]
                L = length_m(pts); total_len += L
                sp = dp(pts, tol); simp_pts += len(sp)
                a = nidx(seg[0][0], *pts[0]); b = nidx(seg[-1][0], *pts[-1])
                edges.append((a, b, round(L), ni, [(q(x), q(y)) for x, y in sp[1:-1]]))
                start = i
    buf = bytearray(b'MNRV'); buf.append(1)
    uv(len(node_xy), buf); px = py = 0
    for x, y in node_xy: zz(x - px, buf); zz(y - py, buf); px, py = x, y
    uv(len(edges), buf)
    for a, b, L, ni, mid in edges:
        uv(a, buf); uv(b, buf); uv(L, buf); uv(ni, buf); uv(len(mid), buf)
        px, py = node_xy[a]
        for x, y in mid: zz(x - px, buf); zz(y - py, buf); px, py = x, y
    uv(len(names), buf)
    for nm in names:
        e = nm.encode('utf-8'); uv(len(e), buf); buf += e
    # связность: компоненты
    parent = list(range(len(node_xy)))
    def find(i):
        while parent[i] != i: parent[i] = parent[parent[i]]; i = parent[i]
        return i
    for a, b, *_ in edges: parent[find(a)] = find(b)
    comps = {}
    for a, b, L, *_ in edges: r = find(a); comps[r] = comps.get(r, 0) + L
    biggest = max(comps.values()) if comps else 0
    stats = {'ways': len(ways), 'namedRivers': len(names), 'rawPoints': raw_pts, 'simplifiedPoints': simp_pts,
             'nodes': len(node_xy), 'edges': len(edges), 'lengthKm': round(total_len / 1000),
             'components': len(comps), 'largestComponentKm': round(biggest / 1000)}
    return bytes(buf), stats, (node_xy, edges, names)

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--src', required=True); ap.add_argument('--out', required=True)
    ap.add_argument('--tol', type=float, default=25.0); ap.add_argument('--regions', default=','.join(REGIONS))
    a = ap.parse_args(); os.makedirs(a.out, exist_ok=True); tmp = os.path.join(a.out, '_tmp.osm.pbf')
    summary = {'tolM': a.tol, 'regions': {}}
    for r in a.regions.split(','):
        fe, nrel, rel_only = ferries(r, a.src, tmp)
        fj = json.dumps({'region': r, 'ferries': fe}, ensure_ascii=False, separators=(',', ':')).encode()
        open(f'{a.out}/ferries_{r}.json', 'wb').write(fj)
        raw, st, _ = rivers(r, a.src, tmp, a.tol)
        gz = gzip.compress(raw, 9)
        open(f'{a.out}/rivers_{r}.bin.gz', 'wb').write(gz)
        st.update({'binBytes': len(raw), 'gzBytes': len(gz)})
        summary['regions'][r] = {'ferries': {'lines': len(fe), 'ferryRelations': nrel, 'fromRelationsOnly': rel_only,
                                             'named': sum(1 for f in fe if f['name']),
                                             'withDuration': sum(1 for f in fe if f['duration']),
                                             'jsonBytes': len(fj), 'gzBytes': len(gzip.compress(fj, 9))},
                                 'rivers': st}
        print(r, json.dumps(summary['regions'][r], ensure_ascii=False), flush=True)
    os.remove(tmp)
    json.dump(summary, open(f'{a.out}/summary.json', 'w'), ensure_ascii=False, indent=1)

if __name__ == '__main__':
    main()
