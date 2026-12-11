# Офлайн-карты регионов («подложки»)

Карта берётся из Protomaps (данные OpenStreetMap, лицензия ODbL), вырезается по границе каждого региона
и лежит в APK как `assets/packs/<файл>.pmtiles`. Приложение при первом открытии региона копирует файл
в память телефона (`<documents>/packs/`) и читает оттуда: MapLibre не умеет читать PMTiles прямо из APK.

| Регион | OSM relation | Файл | Макс. масштаб | Размер |
|---|---|---|---|---|
| Республика Хакасия | 190911 | khakassia.pmtiles | 14 | 22,8 МБ |
| Республика Алтай | 145194 | altai_rep.pmtiles | 13 | 49,9 МБ |
| Алтайский край | 144764 | altai_krai.pmtiles | 12 | 54,5 МБ |
| Республика Тыва | 145195 | tyva.pmtiles | 13 | 12,4 МБ |
| Красноярский край, юг (до 60,6° с. ш.) | 190090 | krasnoyarsk_south.pmtiles | 13 | 67,6 МБ |

В git файлы НЕ лежат (около 220 МБ). Они выложены как файлы отдельного релиза `maps-20261211`
(это данные, не приложение). CI (`build-apk.yml`) скачивает их в `assets/packs/` перед сборкой.
Локально: `gh release download maps-20261211 --repo s-ivan72/safronov --dir assets/packs --pattern '*.pmtiles'`.

## Как пересобрать

1. Утилита `pmtiles` (go-pmtiles) и свежая сборка планеты: `https://build.protomaps.com/<ГГГГММДД>.pmtiles`.
2. Границы региона: `https://polygons.openstreetmap.fr/get_geojson.py?id=<relation>&params=0.020000-0.005000-0.005000`.
   Для Красноярского края границу обрезать по широте 60,6° (shapely: `intersection(box(70,40,120,60.6))`).
3. Вырезка: `pmtiles extract <планета>.pmtiles <файл>.pmtiles --region=<граница>.geojson --maxzoom=<N>`.
4. Выложить новые файлы в новый релиз `maps-<дата>`, поменять тег в `.github/workflows/build-apk.yml`
   и `kPacksVersion` в `lib/features/map/offline_style.dart` (иначе телефон не перекопирует файлы).

## Стиль и шрифты

- `assets/map/style_offline.json` строится из `@protomaps/basemaps` (скрипты `tools/data/maps/genstyle.mjs`, `fix.mjs`):
  без значков (sprite), подписи по-русски (`name:ru`), шрифты Noto Sans.
- `assets/glyphs/<шрифт>/<диапазон>.pbf`: шрифты подписей лежат в APK (все 256 диапазонов, около 13 МБ).
  Источник: github.com/protomaps/basemaps-assets.
- Никаких адресов в интернете в стиле нет (проверяет тест `test/features_test.dart`).
