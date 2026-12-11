#!/usr/bin/env bash
# Шаг 4. Тайлы Valhalla: отдельный tar-экстракт на каждый регион (пакет региона на телефоне).
# Нужен Docker. Образ: ghcr.io/valhalla/valhalla (тег в config.sh).
# Результат: work/valhalla/valhalla_<код>.tar (его читает valhalla-mobile как tile extract).
# Админ-БД и таймзоны не строим: для пешего офлайн-маршрута без расписаний они не нужны.
source "$(dirname "$0")/config.sh"
cd "$WORK_DIR"
mkdir -p valhalla

for entry in "${REGIONS[@]}"; do
  code="${entry%%:*}"
  echo "== Valhalla: $code"
  rm -rf "valhalla/$code"
  mkdir -p "valhalla/$code"
  docker run --rm -u "$(id -u):$(id -g)" -v "$WORK_DIR:/data" "$VALHALLA_IMAGE" bash -euxc "
    cd /data/valhalla/$code
    valhalla_build_config \
      --mjolnir-tile-dir /data/valhalla/$code/tiles \
      --mjolnir-tile-extract /data/valhalla/valhalla_$code.tar \
      --mjolnir-admin '' --mjolnir-timezone '' > valhalla.json
    valhalla_build_tiles -c valhalla.json /data/$code.osm.pbf
    valhalla_build_extract -c valhalla.json -O -v
  "
  rm -rf "valhalla/$code/tiles"
  ls -la "valhalla/valhalla_$code.tar"
done
