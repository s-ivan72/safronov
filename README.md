# Мой Навигатор

Офлайн-навигация по охотхозяйствам для Android (Flutter): Республика Алтай, Красноярский край, Республика Хакасия.

Что уже заложено:

- карта на MapLibre с офлайн-подложкой (PMTiles, пока заглушка);
- маршруты на устройстве через Valhalla (`io.github.rallista:valhalla-mobile:0.6.6`, MIT);
- локальная база SQLite (R-tree для границ, FTS5 для поиска по названиям);
- границы охотугодий (слой на карте), лёд и уровень воды (ввод и слой);
- остальные фишки из списка десяти пока заглушки с TODO.

Местоположение запрашивается только во время активного маршрута. Разрешения SEND_SMS нет: «Я в порядке» открывает приложение SMS.

## Структура

```
lib/
  main.dart
  app/                 приложение, главный экран, список регионов
  core/                база данных и геоутилиты
  features/
    map/               карта, офлайн-стиль            (рабочий минимум)
    routing/           Valhalla, служба местоположения (рабочий минимум)
    hunting_grounds/   границы охотугодий              (рабочий минимум)
    ice_water/         лёд и уровень воды              (рабочий минимум)
    coverage/ salt_licks/ fishing/ contacts/ im_ok/ reminders/ wind/ track/   заглушки
assets/db/schema.sql   схема SQLite
assets/map/            стили карты
assets/data/           демо-данные (не настоящие границы)
android/               Android-проект, Kotlin-плагин ValhallaPlugin
tools/data/            подготовка данных OSM и тайлов Valhalla
.github/workflows/     сборка APK и сборка тайлов
```

## Как собрать у себя

Нужны Flutter 3.50.2, JDK 21 и Android SDK.

```
flutter pub get
flutter analyze
flutter test
flutter run                      # на эмуляторе или телефоне
flutter build apk --release --split-per-abi
```

APK лежат в `build/app/outputs/flutter-apk/`. Релизная подпись пока отладочным ключом (для магазинов нужен свой keystore).

## Данные

Пакеты данных на телефон кладутся в `packs/` внутри папки документов приложения:

- `valhalla_tiles.tar` — тайлы маршрутов;
- `basemap.pmtiles` — векторная подложка (способ сборки ещё не выбран).

Подготовка: `tools/data/run_all.sh` (нужны `osmium-tool` и Docker). Шаги по отдельности лежат в `tools/data/10_...40_*.sh`.

## Как работает CI

- `build-apk.yml`: при каждом push и вручную запускает `flutter analyze`, `flutter test` и собирает APK по ABI. Файлы лежат в артефактах запуска (Actions → запуск → Artifacts).
- `build-tiles.yml`: только вручную. Качает дамп Geofabrik, режет три региона, строит тайлы Valhalla и выкладывает их в релиз.

## Что нужно сделать владельцу репозитория

1. Открыть вкладку Actions и включить workflow, если GitHub попросит.
2. Запустить `build-apk` и скачать APK из артефактов.
3. Когда понадобятся тайлы: Actions → `build-tiles` → Run workflow, указать тег релиза (например `tiles-2026-12`).
4. Данные карты © участники OpenStreetMap (ODbL): добавить указание авторства в приложение (TODO).
