#!/usr/bin/env bash
# Шаг 2. Вырезать пять регионов по их границам.
# Границы лежат в tools/data/boundaries/<код>.geojson (из relation OSM 145194, 190090, 190911).
# Почему не из самого дампа: в дампе Geofabrik relation Красноярского края неполная (часть пограничных
# путей лежит вне Сибирского округа), osmium не может собрать из неё полигон. Проверено 2026-12-10.
# Нужен osmium-tool (apt install osmium-tool).
source "$(dirname "$0")/config.sh"
BOUNDARIES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/boundaries"
cd "$WORK_DIR"

for entry in "${REGIONS[@]}"; do
  code="${entry%%:*}"; rel="${entry##*:}"
  echo "== $code (relation $rel)"
  osmium extract -p "$BOUNDARIES/$code.geojson" -s smart -S types=any -O -o "$code.osm.pbf" "$PBF_FILE"
  ls -la "$code.osm.pbf"
done
