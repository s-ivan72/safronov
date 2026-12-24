import 'dart:io';

import '../../app/regions.dart';
import '../../core/diag/diag.dart';
import 'offline_style.dart';

/// Регион, для которого на телефоне уже что-то скачано: карта, дороги или спутник.
class DownloadedArea {
  const DownloadedArea(this.region, this.kinds);
  final Region region;

  /// Что скачано, простыми словами: «карта», «дороги», «спутник».
  final Set<String> kinds;
}

/// Смотрит папку пакетов и находит регионы со скачанными данными. Ошибки пишет в журнал.
Future<List<DownloadedArea>> findDownloadedAreas() async {
  final out = <DownloadedArea>[];
  try {
    final allRoads = await (await valhallaAllTilesFile()).exists();
    for (final r in kRegions) {
      final kinds = <String>{};
      if (await installedRegionPack(r) != null) kinds.add('карта');
      // Общий пакет дорог покрывает только 5 исходных регионов Сибири.
      final roads = (allRoads && r.hasGuides) || await (await valhallaTilesFile(r)).exists();
      if (roads) kinds.add('дороги');
      if (await File((await satellitePackFile(r)).path).exists()) kinds.add('спутник');
      if (kinds.isNotEmpty) out.add(DownloadedArea(r, kinds));
    }
  } catch (e, st) {
    Diag.record('Скачанные области', e, st);
  }
  return out;
}

/// Прямоугольники скачанных регионов в GeoJSON (рамки примерные: по границам региона).
Map<String, dynamic> downloadedAreasGeoJson(List<DownloadedArea> areas) {
  final feats = <Map<String, Object?>>[];
  for (final a in areas) {
    final b = kRegionBoxes[a.region.code];
    if (b == null) continue;
    feats.add({
      'type': 'Feature',
      'properties': {'name': a.region.nameRu, 'kinds': a.kinds.join(', ')},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [b.west, b.south],
            [b.east, b.south],
            [b.east, b.north],
            [b.west, b.north],
            [b.west, b.south],
          ],
        ],
      },
    });
  }
  return {'type': 'FeatureCollection', 'features': feats};
}
