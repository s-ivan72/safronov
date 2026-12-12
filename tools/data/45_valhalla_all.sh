#!/usr/bin/env bash
# Шаг 4б. Общий пакет маршрутов «Дороги, 5 регионов»: один tar Valhalla на все 5 регионов,
# чтобы маршрут строился через границы регионов. Результат: work/valhalla/valhalla_all5.tar (~157 МБ).
# Из выписок регионов (шаг 2) берём только дороги, тропы и паромы, сливаем osmium merge и строим тайлы.
# Нужны osmium-tool и Docker (образ Valhalla из config.sh, как в 40_valhalla_tiles.sh).
# Загрузка: gh release upload packs-YYYYMMDD work/valhalla/valhalla_all5.tar, затем make_manifest.py --upload.
source "$(dirname "$0")/config.sh"
cd "$WORK_DIR"
mkdir -p valhalla/all5
hw=()
for entry in "${REGIONS[@]}"; do
  code="${entry%%:*}"
  osmium tags-filter -O -o "valhalla/all5/$code.hw.osm.pbf" "$code.osm.pbf" \
    w/highway w/route=ferry n/barrier n/highway r/type=restriction
  hw+=("valhalla/all5/$code.hw.osm.pbf")
done
osmium merge -O -o valhalla/all5/all.hw.osm.pbf "${hw[@]}"
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK_DIR:/data" "$VALHALLA_IMAGE" bash -euxc "
  cd /data/valhalla/all5
  valhalla_build_config \
    --mjolnir-tile-dir /data/valhalla/all5/tiles \
    --mjolnir-tile-extract /data/valhalla/valhalla_all5.tar \
    --mjolnir-admin '' --mjolnir-timezone '' > valhalla.json
  valhalla_build_tiles -c valhalla.json /data/valhalla/all5/all.hw.osm.pbf
  valhalla_build_extract -c valhalla.json -O -v
"
rm -rf valhalla/all5/tiles
ls -la valhalla/valhalla_all5.tar
