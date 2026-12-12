import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// Одна избушка на карте: свой (добавлена пользователем) или из OSM.
class HutMarker {
  const HutMarker({required this.lat, required this.lon, required this.name, required this.mine, required this.key});
  final double lat;
  final double lon;
  final String name;
  final bool mine;

  /// Индекс в списке OSM-избушек или id своей избушки.
  final int key;
}

/// Значки избушек поверх карты обычными виджетами Flutter (PNG из assets/icons).
///
/// Почему не слой символов MapLibre: на эмуляторе (SwiftShader), а по сообщению Ивана и на планшете
/// Huawei, шейдер символов MapLibre 13.7.1 (OpenGL) рисует любую картинку белым силуэтом.
/// Слои кружков, линий и растра при этом работают, а значки в виджетах не зависят от видеодрайвера.
class HutMarkersOverlay extends StatelessWidget {
  const HutMarkersOverlay({
    super.key,
    required this.controller,
    required this.initialTarget,
    required this.initialZoom,
    required this.markers,
    required this.onTap,
    this.visible = true,
  });

  final MapLibreMapController? controller;
  final LatLng initialTarget;
  final double initialZoom;
  final List<HutMarker> markers;
  final void Function(HutMarker) onTap;
  final bool visible;

  /// Положение точки на экране (логические пиксели) для камеры [target]/[zoom]/[bearing]
  /// в размере карты [w]x[h]. Проекция Web Mercator, мир = 512 * 2^zoom (как в MapLibre).
  static Offset project(double lat, double lon, LatLng target, double zoom, double bearing, double w, double h) {
    final world = 512.0 * math.pow(2, zoom);
    double mx(double lo) => (lo + 180) / 360 * world;
    double my(double la) {
      final s = math.sin(la.clamp(-85.0511, 85.0511) * math.pi / 180);
      return (0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * world;
    }

    final dx = mx(lon) - mx(target.longitude);
    final dy = my(lat) - my(target.latitude);
    final b = bearing * math.pi / 180;
    final x = dx * math.cos(b) + dy * math.sin(b);
    final y = -dx * math.sin(b) + dy * math.cos(b);
    return Offset(w / 2 + x, h / 2 + y);
  }

  @override
  Widget build(BuildContext context) {
    if (!visible || markers.isEmpty) return const SizedBox.shrink();
    final c = controller;
    return LayoutBuilder(
      builder: (context, box) {
        Widget build(BuildContext context, Widget? _) {
          final cam = c?.cameraPosition;
          final target = cam?.target ?? initialTarget;
          final zoom = cam?.zoom ?? initialZoom;
          final bearing = cam?.bearing ?? 0;
          final size = zoom >= 10 ? 30.0 : (zoom >= 8 ? 24.0 : 18.0);
          const hit = 44.0;
          final children = <Widget>[];
          final ordered = [...markers.where((m) => !m.mine), ...markers.where((m) => m.mine)];
          for (final m in ordered) {
            final p = project(m.lat, m.lon, target, zoom, bearing, box.maxWidth, box.maxHeight);
            if (p.dx < -hit || p.dy < -hit || p.dx > box.maxWidth + hit || p.dy > box.maxHeight + hit) continue;
            children.add(Positioned(
              left: p.dx - hit / 2,
              top: p.dy - hit / 2,
              width: hit,
              height: hit,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(m),
                child: Center(
                  child: Image.asset(
                    m.mine ? 'assets/icons/hut_my.png' : 'assets/icons/hut_osm.png',
                    width: size,
                    height: size,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
            ));
            if (zoom >= 12 && m.name.isNotEmpty) {
              children.add(Positioned(
                left: p.dx - 70,
                width: 140,
                top: p.dy + size / 2,
                child: IgnorePointer(
                  child: Text(
                    m.name,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      shadows: [Shadow(blurRadius: 3, color: Colors.black), Shadow(blurRadius: 1, color: Colors.black)],
                    ),
                  ),
                ),
              ));
            }
          }
          return Stack(clipBehavior: Clip.hardEdge, children: children);
        }

        return c == null
            ? build(context, null)
            : AnimatedBuilder(animation: c, builder: build);
      },
    );
  }
}
