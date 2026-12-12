import 'dart:convert' show utf8;
import 'dart:io' show gzip;
import 'dart:typed_data';

/// Ребро речного графа. Направление from -> to = вниз по течению (как линия OSM waterway=river).
class RiverEdge {
  RiverEdge({
    required this.from,
    required this.to,
    required this.lengthM,
    required this.nameIdx,
    required this.currentKmh,
    required this.lons,
    required this.lats,
  });

  final int from;
  final int to;

  /// Длина по исходной (неупрощённой) линии OSM, метры.
  final int lengthM;

  /// 0 = без названия, иначе 1 + индекс в [WaterPack.names].
  final int nameIdx;

  /// Скорость течения по умолчанию (требует проверки), км/ч.
  final double currentKmh;

  /// Все точки ребра, включая концы, в 1e-5 градуса.
  final Int32List lons;
  final Int32List lats;
}

/// Паромная линия OSM (route=ferry).
class FerryLine {
  FerryLine({
    required this.name,
    required this.durationS,
    required this.lengthM,
    required this.lons,
    required this.lats,
  });

  final String name;

  /// Длительность из тега OSM duration; null = неизвестно.
  final int? durationS;
  final int lengthM;
  final Int32List lons;
  final Int32List lats;
}

/// «Водный пакет» региона: water_<регион>.bin.gz (формат MNWP v2, см. tools/data/50_multimodal.py).
class WaterPack {
  WaterPack({
    required this.nodeLons,
    required this.nodeLats,
    required this.edges,
    required this.ferries,
    required this.names,
  });

  final Int32List nodeLons;
  final Int32List nodeLats;
  final List<RiverEdge> edges;
  final List<FerryLine> ferries;
  final List<String> names;

  int get nodeCount => nodeLons.length;

  String? edgeName(RiverEdge e) => e.nameIdx == 0 ? null : names[e.nameIdx - 1];

  static WaterPack decodeGz(List<int> gz) =>
      decode(Uint8List.fromList(gzip.decode(gz)));

  static WaterPack decode(Uint8List b) {
    if (b.length < 5 ||
        b[0] != 0x4D ||
        b[1] != 0x4E ||
        b[2] != 0x57 ||
        b[3] != 0x50) {
      throw const FormatException('Не водный пакет (нет заголовка MNWP)');
    }
    if (b[4] != 2) {
      throw FormatException('Неизвестная версия водного пакета: ${b[4]}');
    }
    final r = _Reader(b, 5);
    final n = r.uv();
    final nl = Int32List(n), nt = Int32List(n);
    var x = 0, y = 0;
    for (var i = 0; i < n; i++) {
      x += r.zz();
      y += r.zz();
      nl[i] = x;
      nt[i] = y;
    }
    final ne = r.uv();
    final edges = <RiverEdge>[];
    for (var i = 0; i < ne; i++) {
      final a = r.uv(),
          c = r.uv(),
          len = r.uv(),
          ni = r.uv(),
          cur = r.uv(),
          pc = r.uv();
      if (a >= n || c >= n) {
        throw const FormatException('Ребро ссылается на несуществующий узел');
      }
      final lo = Int32List(pc + 2), la = Int32List(pc + 2);
      var px = nl[a], py = nt[a];
      lo[0] = px;
      la[0] = py;
      for (var k = 1; k <= pc; k++) {
        px += r.zz();
        py += r.zz();
        lo[k] = px;
        la[k] = py;
      }
      lo[pc + 1] = nl[c];
      la[pc + 1] = nt[c];
      edges.add(
        RiverEdge(
          from: a,
          to: c,
          lengthM: len,
          nameIdx: ni,
          currentKmh: cur / 10,
          lons: lo,
          lats: la,
        ),
      );
    }
    final nf = r.uv();
    final raw = <(int, int, int, Int32List, Int32List)>[];
    for (var i = 0; i < nf; i++) {
      final ni = r.uv(), dur = r.uv(), len = r.uv(), pc = r.uv();
      final lo = Int32List(pc), la = Int32List(pc);
      var px = 0, py = 0;
      for (var k = 0; k < pc; k++) {
        px += r.zz();
        py += r.zz();
        lo[k] = px;
        la[k] = py;
      }
      raw.add((ni, dur, len, lo, la));
    }
    final nn = r.uv();
    final names = <String>[];
    for (var i = 0; i < nn; i++) {
      names.add(r.str());
    }
    if (r.pos != b.length) {
      throw const FormatException('Лишние байты в конце водного пакета');
    }
    final ferries = [
      for (final f in raw)
        FerryLine(
          name: f.$1 == 0 ? '' : names[f.$1 - 1],
          durationS: f.$2 == 0 ? null : f.$2,
          lengthM: f.$3,
          lons: f.$4,
          lats: f.$5,
        ),
    ];
    return WaterPack(
      nodeLons: nl,
      nodeLats: nt,
      edges: edges,
      ferries: ferries,
      names: names,
    );
  }
}

class _Reader {
  _Reader(this.b, this.pos);
  final Uint8List b;
  int pos;

  int uv() {
    var n = 0, s = 0;
    while (true) {
      if (pos >= b.length) throw const FormatException('Водный пакет обрезан');
      final c = b[pos++];
      n |= (c & 0x7f) << s;
      s += 7;
      if (c < 0x80) return n;
    }
  }

  int zz() {
    final n = uv();
    return (n >> 1) ^ -(n & 1);
  }

  String str() {
    final len = uv();
    if (pos + len > b.length) {
      throw const FormatException('Водный пакет обрезан');
    }
    final s = utf8.decode(b.sublist(pos, pos + len));
    pos += len;
    return s;
  }
}

/// Сборка пакета в байты (для тестов и проверки формата). Координаты в градусах.
class WaterPackWriter {
  final List<(double, double)> _nodes = [];
  final List<(int, int, int, String, double, List<(double, double)>)> _edges =
      [];
  final List<(String, int, int, List<(double, double)>)> _ferries = [];

  int node(double lon, double lat) {
    _nodes.add((lon, lat));
    return _nodes.length - 1;
  }

  /// Ребро from -> to вниз по течению; [mid] — промежуточные точки.
  void edge(
    int from,
    int to, {
    required int lengthM,
    String name = '',
    double currentKmh = 0,
    List<(double, double)> mid = const [],
  }) => _edges.add((from, to, lengthM, name, currentKmh, mid));

  void ferry(
    String name,
    List<(double, double)> pts, {
    int durationS = 0,
    int lengthM = 0,
  }) => _ferries.add((name, durationS, lengthM, pts));

  Uint8List bytes() {
    final b = BytesBuilder();
    final names = <String>[];
    int ni(String s) {
      if (s.isEmpty) return 0;
      var i = names.indexOf(s);
      if (i < 0) {
        names.add(s);
        i = names.length - 1;
      }
      return i + 1;
    }

    void uv(int n) {
      while (true) {
        final c = n & 0x7f;
        n >>= 7;
        if (n != 0) {
          b.addByte(c | 0x80);
        } else {
          b.addByte(c);
          return;
        }
      }
    }

    void zz(int n) => uv((n << 1) ^ (n >> 63));
    int q(double v) => (v * 1e5).round();

    b.add([0x4D, 0x4E, 0x57, 0x50, 2]);
    uv(_nodes.length);
    var px = 0, py = 0;
    for (final (lon, lat) in _nodes) {
      zz(q(lon) - px);
      zz(q(lat) - py);
      px = q(lon);
      py = q(lat);
    }
    uv(_edges.length);
    for (final (a, c, len, name, cur, mid) in _edges) {
      uv(a);
      uv(c);
      uv(len);
      uv(ni(name));
      uv((cur * 10).round());
      uv(mid.length);
      px = q(_nodes[a].$1);
      py = q(_nodes[a].$2);
      for (final (lon, lat) in mid) {
        zz(q(lon) - px);
        zz(q(lat) - py);
        px = q(lon);
        py = q(lat);
      }
    }
    uv(_ferries.length);
    for (final (name, dur, len, pts) in _ferries) {
      uv(ni(name));
      uv(dur);
      uv(len);
      uv(pts.length);
      px = 0;
      py = 0;
      for (final (lon, lat) in pts) {
        zz(q(lon) - px);
        zz(q(lat) - py);
        px = q(lon);
        py = q(lat);
      }
    }
    uv(names.length);
    for (final s in names) {
      final e = utf8.encode(s);
      uv(e.length);
      b.add(e);
    }
    return b.toBytes();
  }
}
