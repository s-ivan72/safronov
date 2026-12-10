#!/usr/bin/env bash
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
"$D/10_download.sh"
"$D/20_extract_regions.sh"
"$D/30_tourism_layer.sh"
"$D/40_valhalla_tiles.sh"
