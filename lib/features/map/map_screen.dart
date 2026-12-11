import 'dart:convert';
import 'dart:io';
import 'dart:math' show Point;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../../core/geo/bearing.dart';
import '../../core/diag/diag.dart';
import '../fishing/fishing_edit_screen.dart';
import '../fishing/fishing_filter_sheet.dart';
import '../fishing/fishing_repository.dart';
import '../fishing/fishing_spot.dart';
import '../hunting_grounds/hunting_ground_repository.dart';
import '../hunting_grounds/hunting_grounds_layer.dart';
import '../ice_water/ice_water_layer.dart';
import '../ice_water/ice_water_repository.dart';
import '../huts/hut_edit_screen.dart';
import '../huts/user_hut.dart';
import '../packs/region_data.dart';
import '../packs/region_manager_screen.dart';
import '../search/search_screen.dart';
import 'sat_area.dart';
import '../routing/route_result.dart';
import '../routing/valhalla_service.dart';
import '../salt_licks/salt_lick_edit_screen.dart';
import '../salt_licks/salt_lick_repository.dart';
import 'offline_style.dart';
import 'points_layer.dart';

/// Карта региона: офлайн-подложка (скачанный пакет или обзор из APK), границы охотугодий, лёд и вода,
/// солонцы, места рыбалки, маршрут Valhalla.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.region,
    this.focusLat,
    this.focusLon,
    this.routeToFocus = false,
  });

  /// Сразу построить маршрут от «Где я» до точки focusLat/focusLon («Маршрут сюда» из «Моих мест»).
  final bool routeToFocus;

  final Region region;

  /// Если задано: карта открывается на этой точке (из списка «На карте»).
  final double? focusLat;
  final double? focusLon;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

/// Что показывать на карте (живёт, пока открыто приложение).
class MapLayersState {
  static bool saltLicks = true;
  static bool fishing = true;
  static FishingFilter fishingFilter = const FishingFilter();
  static bool huts = true;
  static MapMode mode = MapMode.hybrid;
}

class _MapScreenState extends State<MapScreen> {
  static const _salt = PointsLayer(prefix: 'salt', color: '#8D6E63');
  static const _fish = PointsLayer(prefix: 'fish', color: '#1565C0');
  static const _huts = PointsLayer(prefix: 'huts', color: '#5D4037');
  static const _myHuts = PointsLayer(prefix: 'myhuts', color: '#E65100');
  List<Hut> _osmHuts = const [];

  MapLibreMapController? _controller;
  OfflineStyle? _style;
  AppDatabase? _db;
  final _valhalla = ValhallaService();
  String _status = '';
  bool _layersReady = false;

  /// Где я (последняя точка GPS), начало маршрута «отсюда», метка «Вернуться».
  LatLng? _me;
  LatLng? _routeFrom;
  LatLng? _mark;

  /// Движение указателя: если палец/мышь сдвинулись, удержание не считается «долгим нажатием»
  /// (в BlueStacks зажатая кнопка мыши при перетаскивании приходит как долгое нажатие).
  Offset? _downPos;
  bool _pointerMoved = false;

  @override
  void initState() {
    super.initState();
    _init();
    _loadMark();
  }

  static const _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

  Map<String, dynamic> _pointFc(LatLng? ll) => ll == null
      ? _empty
      : {
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'properties': <String, Object?>{},
              'geometry': {
                'type': 'Point',
                'coordinates': [ll.longitude, ll.latitude],
              },
            },
          ],
        };

  Future<File> _markFile() async =>
      File(p.join((await getApplicationDocumentsDirectory()).path, 'mark.json'));

  Future<void> _loadMark() async {
    try {
      final f = await _markFile();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _mark = LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
      if (_layersReady) await _controller?.setGeoJsonSource('mark-src', _pointFc(_mark));
    } catch (_) {}
  }

  /// Текущее местоположение (GPS). null — нет разрешения или выключена геолокация.
  Future<LatLng?> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _setStatus('Геолокация выключена: включите GPS');
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _setStatus('Нет разрешения на геолокацию');
        return null;
      }
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 20),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) {
        _setStatus('GPS пока не определил место. Подождите на открытом месте.');
        return null;
      }
      final ll = LatLng(pos.latitude, pos.longitude);
      _me = ll;
      if (_layersReady) await _controller?.setGeoJsonSource('me-src', _pointFc(ll));
      return ll;
    } catch (e) {
      _setStatus('Ошибка GPS: $e');
      return null;
    }
  }

  void _setStatus(String s) {
    if (mounted) setState(() => _status = s);
  }

  Future<void> _whereAmI() async {
    final ll = await _locate();
    if (ll == null) return;
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(ll, 14));
    _setStatus('Вы здесь: ${ll.latitude.toStringAsFixed(5)}, ${ll.longitude.toStringAsFixed(5)}');
  }

  /// Показать весь маршрут на экране.
  Future<void> _fitRoute(List<LatLng> pts) async {
    if (pts.length < 2) return;
    var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
    for (final p in pts) {
      s = p.latitude < s ? p.latitude : s;
      n = p.latitude > n ? p.latitude : n;
      w = p.longitude < w ? p.longitude : w;
      e = p.longitude > e ? p.longitude : e;
    }
    try {
      await _controller?.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e)),
        left: 60, right: 60, top: 160, bottom: 200,
      ));
    } catch (_) {}
  }

  Future<void> _setMark() async {
    final ll = await _locate();
    if (ll == null) return;
    _mark = ll;
    await (await _markFile()).writeAsString(jsonEncode({'lat': ll.latitude, 'lon': ll.longitude}));
    if (_layersReady) await _controller?.setGeoJsonSource('mark-src', _pointFc(ll));
    _setStatus('Метка поставлена. «Вернуться» покажет путь к ней.');
  }

  Future<void> _returnToMark() async {
    final mark = _mark;
    if (mark == null) {
      _setStatus('Метки нет: сначала нажмите «Метка» там, куда надо вернуться.');
      return;
    }
    final me = await _locate();
    if (me == null) return;
    await _buildRoute(mark, from: me);
  }

  Future<void> _init() async {
    try {
      Diag.stage('карта: подложка ${widget.region.packFile}, стиль и БД');
      // БД отдельно: если она сломается, карта всё равно покажется.
      final dbFuture = AppDatabase.open()
          .then<AppDatabase?>((d) => d)
          .catchError((Object e, StackTrace st) {
            Diag.record('Карта (БД)', e, st);
            return null;
          });
      final style = await loadOfflineStyle(widget.region, MapLayersState.mode);
      _osmHuts = (await RegionData.load(widget.region))?.huts ?? const [];
      final db = await dbFuture;
      if (!mounted) return;
      Diag.stage('карта: создание виджета MapLibre');
      setState(() {
        _style = style;
        _db = db;
        _status = !style.hasBasemap
            ? 'Нет офлайн-карты для региона «${widget.region.nameRu}» (${widget.region.packFile}): показан пустой фон'
            : style.overviewOnly
            ? 'Подробная карта региона не скачана: показан обзор. Кнопка ⬇ вверху — «Регионы и пакеты».'
            : db == null
            ? 'База данных не открылась: точки не показаны (см. журнал ошибок)'
            : '';
      });
    } catch (e, st) {
      Diag.record('Карта (init)', e, st);
      if (mounted) setState(() => _status = 'Ошибка карты: $e');
    }
  }

  void _onMapCreated(MapLibreMapController c) {
    _controller = c;
    c.onFeatureTapped.add(_onFeatureTapped);
  }

  Future<void> _onStyleLoaded() async {
    try {
      Diag.stage('карта: стиль загружен, добавляю слои');
      await _addLayers();
      Diag.stage('карта: готова');
    } catch (e, st) {
      Diag.record('Карта (слои)', e, st);
      if (mounted) setState(() => _status = 'Ошибка слоёв карты: $e');
    }
  }

  Future<void> _addLayers() async {
    final c = _controller;
    final db = _db;
    if (c == null || db == null) return;
    final grounds = await HuntingGroundRepository(db)
        .byRegion(widget.region.code);
    await HuntingGroundsLayer.add(c, grounds);
    final obs = await IceWaterRepository(db).latest();
    await IceWaterLayer.add(c, obs);
    await c.addGeoJsonSource('route-src', const {
      'type': 'FeatureCollection',
      'features': [],
    });
    await c.addLineLayer(
      'route-src',
      'route-line',
      const LineLayerProperties(lineColor: '#D32F2F', lineWidth: 4),
    );
    await c.addGeoJsonSource('mark-src', _pointFc(_mark));
    await c.addCircleLayer(
      'mark-src',
      'mark-circle',
      const CircleLayerProperties(
        circleRadius: 9,
        circleColor: '#FF6F00',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );
    await c.addGeoJsonSource('me-src', _pointFc(_me));
    await c.addCircleLayer(
      'me-src',
      'me-circle',
      const CircleLayerProperties(
        circleRadius: 9,
        circleColor: '#1E88E5',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );
    await _salt.add(c, await _saltFeatures());
    await _fish.add(c, await _fishFeatures());
    await _salt.setVisible(c, MapLayersState.saltLicks);
    await _fish.setVisible(c, MapLayersState.fishing);
    await _addHutIcons(c);
    await _huts.add(c, _hutFeatures(), icon: 'hut-osm');
    await _myHuts.add(c, await _myHutFeatures(), icon: 'hut-my');
    await _huts.setVisible(c, MapLayersState.huts);
    await _myHuts.setVisible(c, MapLayersState.huts);
    await c.addGeoJsonSource('search-src', _pointFc(null));
    await c.addCircleLayer(
      'search-src',
      'search-circle',
      const CircleLayerProperties(
        circleRadius: 12,
        circleColor: '#00000000',
        circleStrokeColor: '#E91E63',
        circleStrokeWidth: 4,
      ),
    );
    _layersReady = true;
    if (widget.routeToFocus && widget.focusLat != null && !_routedToFocus) {
      _routedToFocus = true;
      await _buildRoute(LatLng(widget.focusLat!, widget.focusLon!));
    }
  }

  bool _routedToFocus = false;

  /// Значок избушки (домик) для карты: рисуем PNG из Material-иконки.
  static Future<Uint8List> _iconPng(IconData icon, Color bg) async {
    const size = 56.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2 - 4, Paint()..color = bg);
    final tp = TextPainter(textDirection: TextDirection.ltr)
      ..text = TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontSize: 34, fontFamily: icon.fontFamily, package: icon.fontPackage,
            color: const Color(0xFFFFFFFF)),
      )
      ..layout();
    tp.paint(canvas, Offset((size - tp.width) / 2, (size - tp.height) / 2));
    final img = await rec.endRecording().toImage(size.toInt(), size.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  Future<void> _addHutIcons(MapLibreMapController c) async {
    try {
      await c.addImage('hut-osm', await _iconPng(Icons.cabin, const Color(0xFF5D4037)));
      await c.addImage('hut-my', await _iconPng(Icons.cabin, const Color(0xFFE65100)));
    } catch (e, st) {
      Diag.record('Карта (значки избушек)', e, st);
    }
  }

  List<Map<String, Object?>> _hutFeatures() => [
    for (var i = 0; i < _osmHuts.length; i++)
      {
        'type': 'Feature',
        'id': i,
        'properties': {'id': i, 'label': _osmHuts[i].name},
        'geometry': {
          'type': 'Point',
          'coordinates': [_osmHuts[i].lon, _osmHuts[i].lat],
        },
      },
  ];

  Future<List<Map<String, Object?>>> _myHutFeatures() async => [
    for (final h in await UserHutRepository(_db!).all())
      {
        'type': 'Feature',
        'id': h.id,
        'properties': {'id': h.id, 'label': h.name},
        'geometry': {
          'type': 'Point',
          'coordinates': [h.lon, h.lat],
        },
      },
  ];

  Future<void> _showHut(Hut h) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(h.name.isEmpty ? 'Избушка без названия' : h.name,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(h.kindRu, style: const TextStyle(fontSize: 17)),
              Text(
                h.nearRiver
                    ? 'У реки${h.riverDistM != null ? ' (~${h.riverDistM} м до воды)' : ''}'
                    : 'Реки рядом нет',
                style: const TextStyle(fontSize: 17),
              ),
              Text('${h.lat.toStringAsFixed(5)}, ${h.lon.toStringAsFixed(5)} · данные OSM',
                  style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _buildRoute(LatLng(h.lat, h.lon));
                },
                icon: const Icon(Icons.flag, color: Color(0xFFD32F2F)),
                label: const Text('Маршрут сюда', style: TextStyle(fontSize: 17)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _search() async {
    final n = await Navigator.of(context).push<NamedPlace>(
      MaterialPageRoute(builder: (_) => SearchScreen(region: widget.region)),
    );
    if (n == null) return;
    final ll = LatLng(n.lat, n.lon);
    if (_layersReady) await _controller?.setGeoJsonSource('search-src', _pointFc(ll));
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(ll, 12));
    _setStatus('${n.name} (${n.kindRu})');
  }

  Future<void> _setMode(MapMode m) async {
    MapLayersState.mode = m;
    final st = await loadOfflineStyle(widget.region, m);
    if (!mounted) return;
    _layersReady = false;
    setState(() {
      _style = st;
      if (m != MapMode.scheme && st.mode == MapMode.scheme) {
        _status = 'Спутник для региона не скачан: показана схема. Скачайте «Спутник z≤12» в «Регионы и пакеты».';
      }
    });
  }

  Future<void> _downloadSatArea() async {
    final c = _controller;
    if (c == null) return;
    try {
      final b = await c.getVisibleRegion();
      _setStatus('Качаю спутник для этой области…');
      final got = await downloadSatArea(
        b.southwest.latitude, b.southwest.longitude, b.northeast.latitude, b.northeast.longitude,
        onProgress: (d, t) {
          if (d % 20 == 0 || d == t) _setStatus('Спутник для области: $d из $t');
        },
      );
      _setStatus('Спутник для области скачан ($got новых снимков). Приблизьте карту.');
      await _setMode(MapLayersState.mode);
    } catch (e) {
      _setStatus(e is StateError ? e.message : 'Не удалось скачать спутник: $e');
    }
  }

  Future<List<Map<String, Object?>>> _saltFeatures() async =>
      (await SaltLickRepository(_db!).all()).map((s) => s.toFeature()).toList();

  Future<List<Map<String, Object?>>> _fishFeatures() async {
    final all = await FishingRepository(_db!).all();
    return MapLayersState.fishingFilter
        .apply(all, DateTime.now())
        .map((s) => s.toFeature())
        .toList();
  }

  Future<void> _refreshPoints() async {
    final c = _controller;
    if (c == null || !_layersReady) return;
    try {
      await _salt.update(c, await _saltFeatures());
      await _fish.update(c, await _fishFeatures());
      await _salt.setVisible(c, MapLayersState.saltLicks);
      await _fish.setVisible(c, MapLayersState.fishing);
      await _myHuts.update(c, await _myHutFeatures());
      await _huts.setVisible(c, MapLayersState.huts);
      await _myHuts.setVisible(c, MapLayersState.huts);
    } catch (e, st) {
      Diag.record('Карта (точки)', e, st);
    }
  }

  void _onFeatureTapped(
    Point<double> _,
    LatLng ll,
    String id,
    String layerId,
    Annotation? _,
  ) async {
    final n = int.tryParse(id) ?? num.tryParse(id)?.toInt();
    final db = _db;
    if (n == null || db == null) return;
    if (_salt.ownsLayer(layerId)) {
      final s = await SaltLickRepository(db).byId(n);
      if (s != null) {
        await _open(SaltLickEditScreen(existing: s, lat: s.lat, lon: s.lon));
      }
    } else if (_huts.ownsLayer(layerId)) {
      if (n >= 0 && n < _osmHuts.length) await _showHut(_osmHuts[n]);
    } else if (_myHuts.ownsLayer(layerId)) {
      final h = await UserHutRepository(db).byId(n);
      if (h != null) await _open(HutEditScreen(existing: h, lat: h.lat, lon: h.lon));
    } else if (_fish.ownsLayer(layerId)) {
      final s = await FishingRepository(db).byId(n);
      if (s != null) {
        await _open(FishingEditScreen(existing: s, lat: s.lat, lon: s.lon));
      }
    }
  }

  Future<void> _open(Widget screen) async {
    if (!mounted) return;
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (changed == true) await _refreshPoints();
  }

  Future<void> _zoom(bool zoomIn) async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.animateCamera(
        zoomIn ? CameraUpdate.zoomIn() : CameraUpdate.zoomOut(),
        duration: const Duration(milliseconds: 250),
      );
    } catch (e, st) {
      Diag.record('Карта (масштаб)', e, st);
    }
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      // Колесо мыши: вверх (dy < 0) = приблизить.
      if (e.scrollDelta.dy.abs() < 0.5) return;
      _zoom(e.scrollDelta.dy < 0);
    }
  }

  LatLng _center() {
    final pos = _controller?.cameraPosition?.target;
    return pos ?? LatLng(widget.region.centerLat, widget.region.centerLon);
  }

  /// Меню «что поставить в этой точке»: долгое нажатие на карту или кнопка «Точка» (центр карты).
  /// Компактное: одна строка кнопок внизу, закрывается тапом мимо или свайпом вниз.
  Future<void> _pointMenu(LatLng p, {required bool withRoute}) async {
    Widget btn(
      BuildContext ctx,
      IconData icon,
      Color color,
      String text,
      String value,
    ) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: () => Navigator.pop(ctx, value),
          icon: Icon(icon, color: color, size: 26),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              style: const TextStyle(fontSize: 15),
              textAlign: TextAlign.center,
              softWrap: text.contains(' '),
            ),
          ),
        ),
      ),
    );
    final choice = await showModalBottomSheet<String>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      barrierColor: const Color(0x22000000),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  btn(
                    ctx,
                    Icons.place,
                    const Color(0xFF8D6E63),
                    'Солонец',
                    'salt',
                  ),
                  btn(
                    ctx,
                    Icons.set_meal,
                    const Color(0xFF1565C0),
                    'Рыбалка',
                    'fish',
                  ),
                  btn(ctx, Icons.cabin, const Color(0xFFE65100), 'Избушка', 'hut'),
                  IconButton(
                    tooltip: 'Закрыть',
                    iconSize: 30,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              if (withRoute) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    btn(ctx, Icons.flag, const Color(0xFFD32F2F), 'Маршрут сюда', 'to'),
                    btn(ctx, Icons.trip_origin, const Color(0xFF2E7D32), 'Маршрут отсюда', 'from'),
                    const SizedBox(width: 48),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    switch (choice) {
      case 'salt':
        await _open(SaltLickEditScreen(lat: p.latitude, lon: p.longitude));
      case 'fish':
        await _open(FishingEditScreen(lat: p.latitude, lon: p.longitude));
      case 'hut':
        await _open(HutEditScreen(lat: p.latitude, lon: p.longitude));
      case 'to':
        await _buildRoute(p);
      case 'from':
        _routeFrom = p;
        _setStatus('Начало маршрута задано. Теперь выберите «Маршрут сюда» в нужной точке.');
    }
  }

  Future<void> _onLongClick(Point<double> _, LatLng point) async {
    if (_pointerMoved) return; // это было перетаскивание, а не долгое нажатие
    await _pointMenu(point, withRoute: true);
  }

  Future<void> _layersMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: SegmentedButton<MapMode>(
                  segments: [
                    for (final m in MapMode.values)
                      ButtonSegment(value: m, label: Text(m.titleRu, style: const TextStyle(fontSize: 16))),
                  ],
                  selected: {MapLayersState.mode},
                  onSelectionChanged: (v) {
                    Navigator.pop(ctx);
                    _setMode(v.first);
                  },
                ),
              ),
              if (MapLayersState.mode != MapMode.scheme)
                ListTile(
                  leading: const Icon(Icons.satellite_alt),
                  title: const Text('Скачать спутник для этой области', style: TextStyle(fontSize: 17)),
                  subtitle: const Text('Подробнее (z13–14), нужен интернет'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _downloadSatArea();
                  },
                ),
              SwitchListTile(
                title: const Text('Избушки', style: TextStyle(fontSize: 18)),
                value: MapLayersState.huts,
                onChanged: (v) => setLocal(() => MapLayersState.huts = v),
              ),
              SwitchListTile(
                title: const Text('Солонцы', style: TextStyle(fontSize: 18)),
                value: MapLayersState.saltLicks,
                onChanged: (v) => setLocal(() => MapLayersState.saltLicks = v),
              ),
              SwitchListTile(
                title: const Text(
                  'Места рыбалки',
                  style: TextStyle(fontSize: 18),
                ),
                value: MapLayersState.fishing,
                onChanged: (v) => setLocal(() => MapLayersState.fishing = v),
              ),
              ListTile(
                leading: const Icon(Icons.filter_alt),
                title: const Text(
                  'Фильтр рыбалки (сезон, рыба)',
                  style: TextStyle(fontSize: 18),
                ),
                subtitle: Text(
                  MapLayersState.fishingFilter.onlyCurrentSeason
                      ? 'Только текущий сезон'
                      : 'Все сезоны',
                ),
                onTap: () async {
                  final f = await showFishingFilter(
                    ctx,
                    MapLayersState.fishingFilter,
                  );
                  if (f != null) {
                    setLocal(() => MapLayersState.fishingFilter = f);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
    await _refreshPoints();
  }

  /// Только для debug-сборки: загрузить ДЕМО-полигон, чтобы увидеть слой.
  Future<void> _importDemo() async {
    final db = _db;
    final c = _controller;
    if (db == null || c == null) return;
    final fc = jsonDecode(
      await rootBundle.loadString('assets/data/hunting_grounds_demo.geojson'),
    ) as Map<String, dynamic>;
    final repo = HuntingGroundRepository(db);
    await repo.importFeatureCollection(widget.region.code, fc);
    await HuntingGroundsLayer.update(
      c,
      await repo.byRegion(widget.region.code),
    );
  }

  /// Маршрут пешком (Valhalla, офлайн) в точку [dest]. Старт: [from], иначе точка «отсюда»,
  /// иначе текущее местоположение (GPS). Нет пакета маршрутов или дорог рядом — прямая линия
  /// с расстоянием и азимутом.
  Future<void> _buildRoute(LatLng dest, {LatLng? from}) async {
    final c = _controller;
    if (c == null) return;
    final start = from ?? _routeFrom ?? await _locate();
    if (start == null) return;
    _routeFrom = null;
    final straight = straightLineText(start.latitude, start.longitude, dest.latitude, dest.longitude);
    String? why;
    try {
      if (!_valhalla.isReady) {
        final tar = await valhallaTilesFile(widget.region);
        if (!await tar.exists()) {
          why = 'пакет маршрутов не скачан';
        } else {
          await _valhalla.init(tar.path);
        }
      }
      if (_valhalla.isReady) {
        final RouteResult r = await _valhalla.route(
          fromLat: start.latitude,
          fromLon: start.longitude,
          toLat: dest.latitude,
          toLon: dest.longitude,
          costing: 'pedestrian',
        );
        await c.setGeoJsonSource('route-src', r.toGeoJson());
        await _fitRoute([for (final pt in r.shape) LatLng(pt[1], pt[0])]);
        _setStatus(
          'Пешком: ${r.lengthKm.toStringAsFixed(1).replaceAll('.', ',')} км, ~${durationRu(r.timeSeconds)}\n$straight',
        );
        return;
      }
    } catch (e) {
      why = 'нет дорог и троп рядом';
      Diag.record('Маршрут', e, StackTrace.current);
    }
    await c.setGeoJsonSource('route-src', {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': <String, Object?>{},
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [start.longitude, start.latitude],
              [dest.longitude, dest.latitude],
            ],
          },
        },
      ],
    });
    await _fitRoute([start, dest]);
    _setStatus('$straight\n(маршрут по дорогам не построен: $why)');
  }

  void _switchRegion(Region r) {
    if (r.code == widget.region.code) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => MapScreen(region: r)),
    );
  }

  @override
  void dispose() {
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    _valhalla.close().catchError((_) {});
    super.dispose();
  }

  Widget _sideButton(IconData icon, String label, VoidCallback onTap) => FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          elevation: 3,
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 24),
        label: Text(label, style: const TextStyle(fontSize: 16)),
      );

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final focus = widget.focusLat != null && widget.focusLon != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.region.nameRu, style: const TextStyle(fontSize: 16)),
        actions: [
          if (kDebugMode)
            TextButton(onPressed: _importDemo, child: const Text('Демо')),
          IconButton(
            tooltip: 'Поиск',
            icon: const Icon(Icons.search),
            onPressed: _search,
          ),
          IconButton(
            tooltip: 'Регионы и пакеты',
            icon: const Icon(Icons.download_for_offline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RegionManagerScreen()),
            ),
          ),
          PopupMenuButton<Region>(
            tooltip: 'Регион',
            icon: const Icon(Icons.public),
            onSelected: _switchRegion,
            itemBuilder: (_) => [
              for (final r in kRegions)
                PopupMenuItem(value: r, child: Text(r.nameRu)),
            ],
          ),
          IconButton(
            tooltip: 'Слои',
            icon: const Icon(Icons.layers),
            onPressed: _layersMenu,
          ),
        ],
      ),
      floatingActionButton: style == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'add-point',
              tooltip: 'Поставить точку в центре карты (под перекрестием)',
              onPressed: () => _pointMenu(_center(), withRoute: true),
              icon: const Icon(Icons.add_location_alt, size: 28),
              label: const Text('Точка', style: TextStyle(fontSize: 18)),
            ),
      body: style == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    _status.isEmpty
                        ? 'Готовлю офлайн-карту…\n(первый раз дольше: файл копируется)'
                        : _status,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          : Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerSignal: _onPointerSignal,
                    onPointerDown: (e) {
                      _downPos = e.position;
                      _pointerMoved = false;
                    },
                    onPointerMove: (e) {
                      final d = _downPos;
                      if (d != null && (e.position - d).distance > 12) {
                        _pointerMoved = true;
                      }
                    },
                    onPointerPanZoomStart: (_) => _pointerMoved = true,
                    child: MapLibreMap(
                      styleString: style.json,
                      initialCameraPosition: CameraPosition(
                        target: focus
                            ? LatLng(widget.focusLat!, widget.focusLon!)
                            : LatLng(
                                widget.region.centerLat,
                                widget.region.centerLon,
                              ),
                        zoom: focus ? 13 : widget.region.zoom,
                      ),
                      minMaxZoomPreference: const MinMaxZoomPreference(3, 17),
                      // Без этого cameraPosition всегда null и «Точка» ставилась в центр региона.
                      trackCameraPosition: true,
                      onMapCreated: _onMapCreated,
                      onStyleLoadedCallback: _onStyleLoaded,
                      onMapLongClick: _onLongClick,
                    ),
                  ),
                ),
                // Кнопки масштаба в правом верхнем углу карты.
                Positioned(
                  top: 12,
                  right: 12,
                  child: Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(12),
                    color: Theme.of(context).colorScheme.surface,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Приблизить',
                          iconSize: 36,
                          padding: const EdgeInsets.all(12),
                          icon: const Icon(Icons.add),
                          onPressed: () => _zoom(true),
                        ),
                        const SizedBox(width: 48, child: Divider(height: 1)),
                        IconButton(
                          tooltip: 'Отдалить',
                          iconSize: 36,
                          padding: const EdgeInsets.all(12),
                          icon: const Icon(Icons.remove),
                          onPressed: () => _zoom(false),
                        ),
                      ],
                    ),
                  ),
                ),
                // Где я / Метка / Вернуться — слева сверху.
                Positioned(
                  top: 12,
                  left: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sideButton(Icons.my_location, 'Где я', _whereAmI),
                      const SizedBox(height: 8),
                      _sideButton(Icons.push_pin, 'Метка', _setMark),
                      const SizedBox(height: 8),
                      _sideButton(Icons.u_turn_left, 'Вернуться', _returnToMark),
                    ],
                  ),
                ),
                // Перекрестие: куда встанет точка по кнопке «Точка».
                const IgnorePointer(
                  child: Center(
                    child: Icon(Icons.add, size: 28, color: Color(0xAA000000)),
                  ),
                ),
                if (style.mode != MapMode.scheme)
                  const Positioned(
                    left: 40,
                    bottom: 2,
                    child: IgnorePointer(
                      child: Text(
                        '© EOxCloudless 2016 (Copernicus Sentinel), CC BY 4.0',
                        style: TextStyle(fontSize: 10, color: Colors.white,
                            shadows: [Shadow(blurRadius: 2, color: Colors.black)]),
                      ),
                    ),
                  ),
                if (_status.isNotEmpty)
                  Positioned(
                    // Над кнопкой «Точка», чтобы не перекрывать её.
                    left: 8,
                    right: 8,
                    bottom: 84,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(_status),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
