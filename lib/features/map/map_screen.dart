import 'dart:convert';
import 'dart:math' show Point;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../../core/diag/diag.dart';
import '../fishing/fishing_edit_screen.dart';
import '../fishing/fishing_filter_sheet.dart';
import '../fishing/fishing_repository.dart';
import '../fishing/fishing_spot.dart';
import '../hunting_grounds/hunting_ground_repository.dart';
import '../hunting_grounds/hunting_grounds_layer.dart';
import '../ice_water/ice_water_layer.dart';
import '../ice_water/ice_water_repository.dart';
import '../routing/route_result.dart';
import '../routing/valhalla_service.dart';
import '../salt_licks/salt_lick_edit_screen.dart';
import '../salt_licks/salt_lick_repository.dart';
import 'offline_style.dart';
import 'points_layer.dart';

/// Карта региона: офлайн-подложка (PMTiles из APK), границы охотугодий, лёд и вода,
/// солонцы, места рыбалки, маршрут Valhalla.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.region, this.focusLat, this.focusLon});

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
}

class _MapScreenState extends State<MapScreen> {
  static const _salt = PointsLayer(prefix: 'salt', color: '#8D6E63');
  static const _fish = PointsLayer(prefix: 'fish', color: '#1565C0');

  MapLibreMapController? _controller;
  OfflineStyle? _style;
  AppDatabase? _db;
  final _valhalla = ValhallaService();
  String _status = '';
  bool _layersReady = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      Diag.stage('карта: подложка ${widget.region.packFile}, стиль и БД');
      // БД отдельно: если она сломается, карта всё равно покажется.
      final dbFuture = AppDatabase.open().then<AppDatabase?>((d) => d).catchError((Object e, StackTrace st) {
        Diag.record('Карта (БД)', e, st);
        return null;
      });
      final style = await loadOfflineStyle(widget.region);
      final db = await dbFuture;
      if (!mounted) return;
      Diag.stage('карта: создание виджета MapLibre');
      setState(() {
        _style = style;
        _db = db;
        _status = !style.hasBasemap
            ? 'Нет офлайн-карты для региона «${widget.region.nameRu}» (${widget.region.packFile}): показан пустой фон'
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
    final grounds = await HuntingGroundRepository(db).byRegion(widget.region.code);
    await HuntingGroundsLayer.add(c, grounds);
    final obs = await IceWaterRepository(db).latest();
    await IceWaterLayer.add(c, obs);
    await c.addGeoJsonSource('route-src', const {'type': 'FeatureCollection', 'features': []});
    await c.addLineLayer(
      'route-src',
      'route-line',
      const LineLayerProperties(lineColor: '#D32F2F', lineWidth: 4),
    );
    await _salt.add(c, await _saltFeatures());
    await _fish.add(c, await _fishFeatures());
    await _salt.setVisible(c, MapLayersState.saltLicks);
    await _fish.setVisible(c, MapLayersState.fishing);
    _layersReady = true;
  }

  Future<List<Map<String, Object?>>> _saltFeatures() async =>
      (await SaltLickRepository(_db!).all()).map((s) => s.toFeature()).toList();

  Future<List<Map<String, Object?>>> _fishFeatures() async {
    final all = await FishingRepository(_db!).all();
    return MapLayersState.fishingFilter.apply(all, DateTime.now()).map((s) => s.toFeature()).toList();
  }

  Future<void> _refreshPoints() async {
    final c = _controller;
    if (c == null || !_layersReady) return;
    try {
      await _salt.update(c, await _saltFeatures());
      await _fish.update(c, await _fishFeatures());
      await _salt.setVisible(c, MapLayersState.saltLicks);
      await _fish.setVisible(c, MapLayersState.fishing);
    } catch (e, st) {
      Diag.record('Карта (точки)', e, st);
    }
  }

  void _onFeatureTapped(Point<double> _, LatLng ll, String id, String layerId, Annotation? _) async {
    final n = int.tryParse(id) ?? num.tryParse(id)?.toInt();
    final db = _db;
    if (n == null || db == null) return;
    if (_salt.ownsLayer(layerId)) {
      final s = await SaltLickRepository(db).byId(n);
      if (s != null) await _open(SaltLickEditScreen(existing: s, lat: s.lat, lon: s.lon));
    } else if (_fish.ownsLayer(layerId)) {
      final s = await FishingRepository(db).byId(n);
      if (s != null) await _open(FishingEditScreen(existing: s, lat: s.lat, lon: s.lon));
    }
  }

  Future<void> _open(Widget screen) async {
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (changed == true) await _refreshPoints();
  }

  LatLng _center() {
    final pos = _controller?.cameraPosition?.target;
    return pos ?? LatLng(widget.region.centerLat, widget.region.centerLon);
  }

  /// Меню «что поставить в этой точке»: долгое нажатие на карту или кнопка «+» (центр карты).
  Future<void> _pointMenu(LatLng p, {required bool withRoute}) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text('Точка ${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}'),
          ),
          ListTile(
            minVerticalPadding: 16,
            leading: const Icon(Icons.place, color: Color(0xFF8D6E63), size: 32),
            title: const Text('Солонец здесь', style: TextStyle(fontSize: 18)),
            onTap: () => Navigator.pop(ctx, 'salt'),
          ),
          ListTile(
            minVerticalPadding: 16,
            leading: const Icon(Icons.set_meal, color: Color(0xFF1565C0), size: 32),
            title: const Text('Место рыбалки здесь', style: TextStyle(fontSize: 18)),
            onTap: () => Navigator.pop(ctx, 'fish'),
          ),
          if (withRoute)
            ListTile(
              minVerticalPadding: 16,
              leading: const Icon(Icons.alt_route, size: 32),
              title: const Text('Маршрут сюда', style: TextStyle(fontSize: 18)),
              onTap: () => Navigator.pop(ctx, 'route'),
            ),
        ]),
      ),
    );
    switch (choice) {
      case 'salt':
        await _open(SaltLickEditScreen(lat: p.latitude, lon: p.longitude));
      case 'fish':
        await _open(FishingEditScreen(lat: p.latitude, lon: p.longitude));
      case 'route':
        await _buildRoute(p);
    }
  }

  Future<void> _onLongClick(Point<double> _, LatLng point) => _pointMenu(point, withRoute: true);

  Future<void> _layersMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(
              title: const Text('Солонцы', style: TextStyle(fontSize: 18)),
              value: MapLayersState.saltLicks,
              onChanged: (v) => setLocal(() => MapLayersState.saltLicks = v),
            ),
            SwitchListTile(
              title: const Text('Места рыбалки', style: TextStyle(fontSize: 18)),
              value: MapLayersState.fishing,
              onChanged: (v) => setLocal(() => MapLayersState.fishing = v),
            ),
            ListTile(
              leading: const Icon(Icons.filter_alt),
              title: const Text('Фильтр рыбалки (сезон, рыба)', style: TextStyle(fontSize: 18)),
              subtitle: Text(MapLayersState.fishingFilter.onlyCurrentSeason ? 'Только текущий сезон' : 'Все сезоны'),
              onTap: () async {
                final f = await showFishingFilter(ctx, MapLayersState.fishingFilter);
                if (f != null) setLocal(() => MapLayersState.fishingFilter = f);
              },
            ),
          ]),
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
    await HuntingGroundsLayer.update(c, await repo.byRegion(widget.region.code));
  }

  /// Маршрут: старт пока центр региона (TODO: текущее местоположение после кнопки «Поехали»).
  Future<void> _buildRoute(LatLng dest) async {
    final c = _controller;
    if (c == null) return;
    try {
      if (!_valhalla.isReady) {
        final tar = await valhallaTilesFile();
        if (!await tar.exists()) {
          setState(() => _status = 'Нет тайлов маршрутов: packs/valhalla_tiles.tar');
          return;
        }
        await _valhalla.init(tar.path);
      }
      final RouteResult r = await _valhalla.route(
        fromLat: widget.region.centerLat,
        fromLon: widget.region.centerLon,
        toLat: dest.latitude,
        toLon: dest.longitude,
      );
      await c.setGeoJsonSource('route-src', r.toGeoJson());
      setState(() => _status = 'Маршрут: ${r.lengthKm.toStringAsFixed(1)} км');
    } catch (e) {
      setState(() => _status = 'Ошибка маршрута: $e');
    }
  }

  void _switchRegion(Region r) {
    if (r.code == widget.region.code) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => MapScreen(region: r)));
  }

  @override
  void dispose() {
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    _valhalla.close().catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final focus = widget.focusLat != null && widget.focusLon != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.region.nameRu, style: const TextStyle(fontSize: 16)),
        actions: [
          if (kDebugMode) TextButton(onPressed: _importDemo, child: const Text('Демо')),
          PopupMenuButton<Region>(
            tooltip: 'Регион',
            icon: const Icon(Icons.public),
            onSelected: _switchRegion,
            itemBuilder: (_) => [
              for (final r in kRegions) PopupMenuItem(value: r, child: Text(r.nameRu)),
            ],
          ),
          IconButton(tooltip: 'Слои', icon: const Icon(Icons.layers), onPressed: _layersMenu),
        ],
      ),
      floatingActionButton: style == null
          ? null
          : FloatingActionButton.large(
              tooltip: 'Поставить точку в центре карты',
              onPressed: () => _pointMenu(_center(), withRoute: false),
              child: const Icon(Icons.add, size: 40),
            ),
      body: style == null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(_status.isEmpty ? 'Готовлю офлайн-карту…\n(первый раз дольше: файл копируется)' : _status,
                    textAlign: TextAlign.center),
              ]),
            )
          : Stack(
              children: [
                MapLibreMap(
                  styleString: style.json,
                  initialCameraPosition: CameraPosition(
                    target: focus
                        ? LatLng(widget.focusLat!, widget.focusLon!)
                        : LatLng(widget.region.centerLat, widget.region.centerLon),
                    zoom: focus ? 13 : widget.region.zoom,
                  ),
                  minMaxZoomPreference: const MinMaxZoomPreference(3, 17),
                  onMapCreated: _onMapCreated,
                  onStyleLoadedCallback: _onStyleLoaded,
                  onMapLongClick: _onLongClick,
                ),
                // Перекрестие: куда встанет точка по кнопке «+».
                const IgnorePointer(child: Center(child: Icon(Icons.add, size: 28, color: Color(0xAA000000)))),
                if (_status.isNotEmpty)
                  Positioned(
                    left: 8,
                    right: 96,
                    bottom: 8,
                    child: Card(child: Padding(padding: const EdgeInsets.all(8), child: Text(_status))),
                  ),
              ],
            ),
    );
  }
}
