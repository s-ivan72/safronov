import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../crossings/crossing_status.dart';
import 'hut_markers.dart';

/// Переправы на карте значками-виджетами (как избушки): снежинка — ледовая переправа из набора,
/// паром — линия OSM. Цвет: зелёный — открыта, красный — закрыта, серый — неизвестно.
class CrossingMarkersOverlay extends StatelessWidget {
  const CrossingMarkersOverlay({super.key, required this.controller, required this.initialTarget, required this.initialZoom, required this.crossings, required this.onTap});

  final MapLibreMapController? controller;
  final LatLng initialTarget;
  final double initialZoom;
  final List<KnownCrossing> crossings;
  final void Function(KnownCrossing) onTap;

  static Color colorOf(CrossingStatus? s) => s == null ? const Color(0xFF616161) : (s.open ? const Color(0xFF2E7D32) : const Color(0xFFC62828));

  @override
  Widget build(BuildContext context) {
    if (crossings.isEmpty) return const SizedBox.shrink();
    final c = controller;
    return LayoutBuilder(builder: (context, box) {
      Widget build(BuildContext context, Widget? _) {
        final cam = c?.cameraPosition;
        final target = cam?.target ?? initialTarget;
        final zoom = cam?.zoom ?? initialZoom;
        if (zoom < 6.5) return const SizedBox.shrink();
        final bearing = cam?.bearing ?? 0;
        const hit = 40.0;
        final children = <Widget>[];
        for (final k in crossings) {
          final p0 = k.center;
          final p = HutMarkersOverlay.project(p0[1], p0[0], target, zoom, bearing, box.maxWidth, box.maxHeight);
          if (p.dx < -hit || p.dy < -hit || p.dx > box.maxWidth + hit || p.dy > box.maxHeight + hit) continue;
          children.add(Positioned(
            left: p.dx - hit / 2,
            top: p.dy - hit / 2,
            width: hit,
            height: hit,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(k),
              child: Center(
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(color: colorOf(k.status), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                  child: Icon(k.ice != null ? Icons.ac_unit : Icons.directions_ferry, size: 16, color: Colors.white),
                ),
              ),
            ),
          ));
          if (zoom >= 10) {
            children.add(Positioned(
              left: p.dx - 80,
              width: 160,
              top: p.dy + 14,
              child: IgnorePointer(
                child: Text(
                  k.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white, shadows: [Shadow(blurRadius: 3, color: Colors.black)]),
                ),
              ),
            ));
          }
        }
        return Stack(clipBehavior: Clip.hardEdge, children: children);
      }

      return c == null ? build(context, null) : AnimatedBuilder(animation: c, builder: build);
    });
  }
}
