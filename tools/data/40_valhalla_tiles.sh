#!/usr/bin/env bash
# Шаг 4. Тайлы Valhalla и один tar-экстракт для телефона.
# Нужен Docker. Образ: ghcr.io/valhalla/valhalla
# Результат: work/valhalla/valhalla_tiles.tar (его читает valhalla-mobile, см. ValhallaConfigFactory.usingTileExtract).
source "$(dirname "$0")/config.sh"
cd "$WORK_DIR"
mkdir -p valhalla

# Три региона в один PBF (osmium merge)
osmium merge -O -o regions.osm.pbf altai.osm.pbf krasnoyarsk.osm.pbf khakassia.osm.pbf

docker run --rm -v "$WORK_DIR:/data" "$VALHALLA_IMAGE" bash -euxc '
  cd /data/valhalla
  # Конфиг. Админ-БД и таймзоны не строим: для офлайн-маршрута без времени они не нужны.
  # Чтобы включить границы стран и правостороннее движение, соберите valhalla_build_admins (требует проверки).
  valhalla_build_config \
    --mjolnir-tile-dir /data/valhalla/valhalla_tiles \
    --mjolnir-tile-extract /data/valhalla/valhalla_tiles.tar \
    --mjolnir-admin "" --mjolnir-timezone "" > valhalla.json
  valhalla_build_tiles -c valhalla.json /data/regions.osm.pbf
  valhalla_build_extract -c valhalla.json -O -v
'
ls -la valhalla/valhalla_tiles.tar
# GitHub Releases: лимит 2 ГиБ на файл. Если больше, разрежьте:
#   split -b 1900M valhalla/valhalla_tiles.tar valhalla/valhalla_tiles.tar.part-
# и на телефоне склейте обратно (cat part-* > valhalla_tiles.tar).
