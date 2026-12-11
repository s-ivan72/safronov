#!/usr/bin/env bash
# Общие настройки скриптов подготовки данных. Подключается через `source`.
set -euo pipefail

# Рабочая папка (большие файлы, не коммитить; см. .gitignore)
WORK_DIR="${WORK_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/work}"
mkdir -p "$WORK_DIR"

# Дамп Сибирского федерального округа (Geofabrik, около 600 МБ)
PBF_URL="${PBF_URL:-https://download.geofabrik.de/russia/siberian-fed-district/siberian-fed-district-latest.osm.pbf}"
PBF_FILE="${PBF_FILE:-$WORK_DIR/siberian-fed-district-latest.osm.pbf}"

# Регионы: код:номер relation в OSM
REGIONS=(
  "khakassia:190911"    # Республика Хакасия (по умолчанию)
  "altai:145194"        # Республика Алтай
  "altai_krai:144764"   # Алтайский край
  "tyva:145195"         # Республика Тыва
  "krasnoyarsk:190090"  # Красноярский край, только юг: граница обрезана по 60.6° с. ш. (до Северо-Енисейска)
)

# Docker-образ Valhalla. Тег 3.9.3 существует в ghcr.io (проверено по списку тегов); latest не используем, чтобы сборки были повторяемыми
VALHALLA_IMAGE="${VALHALLA_IMAGE:-ghcr.io/valhalla/valhalla:3.9.3}"
