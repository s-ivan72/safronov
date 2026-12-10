#!/usr/bin/env bash
# Шаг 3. Туристический слой OSM для каждого региона (тропы, приюты, источники, рыбалка и т.д.).
# Результат: work/<регион>-tourism.geojsonseq. Дальше его импортирует скрипт загрузки в SQLite (TODO).
# ВАЖНО: охотугодий и мест рыбалки в OSM практически нет. Их слой берётся из официальных схем
# (см. docs в README), а не отсюда.
source "$(dirname "$0")/config.sh"
cd "$WORK_DIR"

for entry in "${REGIONS[@]}"; do
  code="${entry%%:*}"
  echo "== $code"
  osmium tags-filter -O -o "$code-tourism.osm.pbf" "$code.osm.pbf" \
    nwr/tourism=alpine_hut,wilderness_hut,camp_site,camp_pitch,picnic_site,viewpoint,information,attraction \
    nwr/amenity=shelter,drinking_water,spring \
    nwr/natural=spring,hot_spring,peak,saddle,cave_entrance,waterfall \
    nwr/leisure=fishing,slipway,nature_reserve \
    nwr/fishing \
    nwr/highway=path,track \
    nwr/boundary=protected_area,national_park \
    nwr/protect_class
  osmium export -O -f geojsonseq --add-unique-id=type_id -o "$code-tourism.geojsonseq" "$code-tourism.osm.pbf"
  wc -l "$code-tourism.geojsonseq"
done
