import 'dart:convert';
import 'dart:math' show Point;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../../core/diag/diag.dart';
import '../hunting_grounds/hunting_ground_repository.dart';
import '../hunting_grounds/hunting_grounds_layer.dart';
import '../ice_water/ice_water_layer.dart';
import '../ice_water/ice_water_repository.dart';
import '../routing/route_result.dart';
import '../routing/valhalla_service.dart';
import 'offline_style.dart';

/// Карта региона: офлайн-подложка (PMTiles), границы охотугодий, точки льда и воды, маршрут Valhalla.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.region});

  final Region region;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  MapLibreMapController? _controller;
  OfflineStyle? _style;
  AppDatabase? _db;
  final _valhalla = ValhallaService();
  String _status = '';
  LatLng? _destination;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      Diag.stage('карта: загрузка стиля и БД');
      final style = await loadOfflineStyle();
      final db = await AppDatabase.open();
      if (!mounted) return;
      Diag.stage('карта: создание виджета MapLibre');
      setState(() {
        _style = style;
        _db = db;
        _status = style.hasBasemap ? '' : 'Офлайн-карта (packs/basemap.pmtiles) не найдена: показан пустой фон';
      });
    } catch (e, st) {
      Diag.record('Карта (init)', e, st);
      if (mounted) setState(() => _status = 'Ошибка карты: $e');
    }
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

  /// Долгое нажатие ставит точку назначения; старт пока центр региона (TODO: текущее местоположение
  /// из ActiveRouteLocationService после кнопки «Поехали»).
  Future<void> _onLongClick(Point<double> _, LatLng point) async {
    _destination = point;
    await _buildRoute();
  }

  Future<void> _buildRoute() async {
    final dest = _destination;
    final c = _controller;
    if (dest == null || c == null) return;
    try {
      if (!_valhalla.isReady) {
        final tar = await valhallaTilesFile();
        if (!await tar.exists()) {
          setState(
            () => _status = 'Нет тайлов маршрутов: packs/valhalla_tiles.tar',
          );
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

  @override
  void dispose() {
    _valhalla.close().catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.region.nameRu),
        actions: [
          if (kDebugMode)
            TextButton(onPressed: _importDemo, child: const Text('Демо')),
        ],
      ),
      body: style == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                MapLibreMap(
                  styleString: style.json,
                  initialCameraPosition: CameraPosition(
                    target: LatLng(
                      widget.region.centerLat,
                      widget.region.centerLon,
                    ),
                    zoom: widget.region.zoom,
                  ),
                  onMapCreated: (c) => _controller = c,
                  onStyleLoadedCallback: _onStyleLoaded,
                  onMapLongClick: _onLongClick,
                ),
                if (_status.isNotEmpty)
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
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
