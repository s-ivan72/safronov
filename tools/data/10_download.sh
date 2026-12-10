#!/usr/bin/env bash
# Шаг 1. Скачать дамп Geofabrik (докачка включена).
source "$(dirname "$0")/config.sh"
echo "Скачиваю $PBF_URL -> $PBF_FILE"
curl -L --fail --retry 5 -C - -o "$PBF_FILE" "$PBF_URL"
osmium fileinfo "$PBF_FILE" | head -20
