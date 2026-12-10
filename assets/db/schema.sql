-- Схема локальной БД «Мой Навигатор» (SQLite).
-- Нужны модули R-tree и FTS5. Проверено на SQLite 3.x хоста; работает ли FTS5 в системном SQLite
-- Android через sqflite, нужно проверить на эмуляторе (требует проверки). Запасной вариант: пакет sqlite3_flutter_libs.
-- Разделитель команд для загрузчика: отдельная строка из двух дефисов, пробела и двух «@» (в триггерах есть «;»).

PRAGMA foreign_keys = ON;
-- @@

-- Служебные метки: версия схемы, даты обновления наборов данных (для показа «данные от ...»)
CREATE TABLE IF NOT EXISTS data_meta (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
-- @@
INSERT OR IGNORE INTO data_meta(key, value) VALUES ('schema_version', '1');
-- @@

-- Регионы: коды совпадают с приложением (lib/app/regions.dart)
CREATE TABLE IF NOT EXISTS regions (
  code          TEXT PRIMARY KEY,           -- altai | krasnoyarsk | khakassia
  name_ru       TEXT NOT NULL,
  osm_relation  INTEGER NOT NULL
);
-- @@

-- Границы охотхозяйств / охотничьих угодий (полигоны). Любой полигон хранит откуда он и от какой даты.
CREATE TABLE IF NOT EXISTS hunting_grounds (
  id            INTEGER PRIMARY KEY,
  region_code   TEXT REFERENCES regions(code),
  name          TEXT NOT NULL,              -- подпись на карте
  kind          TEXT NOT NULL DEFAULT 'hunting_ground',  -- hunting_ground | public_land | reserve | other
  user          TEXT,                       -- пользователь/организация, закрепившая угодье (по документу)
  legal_ref     TEXT,                       -- реквизиты акта, например «Постановление ... № ... от ...»
  source_url    TEXT,                       -- ссылка на официальный источник
  source_date   TEXT,                       -- дата акта/схемы (ISO 8601)
  imported_at   TEXT,                       -- когда загрузили в приложение
  verified      INTEGER NOT NULL DEFAULT 0, -- 1 = границы сверены с официальным текстом
  user_added    INTEGER NOT NULL DEFAULT 0, -- 1 = нарисовано пользователем (не официальные границы)
  geometry      TEXT NOT NULL               -- GeoJSON Polygon / MultiPolygon (WGS84, lon/lat)
);
-- @@
-- Индекс по bbox: быстрый запрос «что на экране»
CREATE VIRTUAL TABLE IF NOT EXISTS hunting_grounds_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);
-- @@
CREATE TABLE IF NOT EXISTS salt_licks (
  id                INTEGER PRIMARY KEY,
  name              TEXT,
  lat               REAL NOT NULL,
  lon               REAL NOT NULL,
  hunting_ground_id INTEGER REFERENCES hunting_grounds(id) ON DELETE SET NULL,
  note              TEXT,
  user_added        INTEGER NOT NULL DEFAULT 1,
  created_at        TEXT NOT NULL,
  updated_at        TEXT
);
-- @@
CREATE VIRTUAL TABLE IF NOT EXISTS salt_licks_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);
-- @@
CREATE TABLE IF NOT EXISTS fishing_spots (
  id            INTEGER PRIMARY KEY,
  name          TEXT,
  lat           REAL NOT NULL,
  lon           REAL NOT NULL,
  water_body    TEXT,
  season_months TEXT,                       -- например '5,6,7,8,9' (месяцы, когда рыбалка разрешена/уместна)
  species       TEXT,
  rules_note    TEXT,                       -- ограничения (нерест, запрет и т.д.), со ссылкой на источник
  source_url    TEXT,
  source_date   TEXT,
  user_added    INTEGER NOT NULL DEFAULT 0,
  created_at    TEXT NOT NULL
);
-- @@
CREATE VIRTUAL TABLE IF NOT EXISTS fishing_spots_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);
-- @@

-- Контакты охотхозяйств. Контакты частных лиц: нужно согласие (152-ФЗ).
CREATE TABLE IF NOT EXISTS contacts (
  id            INTEGER PRIMARY KEY,
  owner_type    TEXT NOT NULL CHECK (owner_type IN ('hunting_ground','salt_lick','object')),
  owner_id      INTEGER NOT NULL,
  org_name      TEXT,
  person_name   TEXT,                       -- только при наличии согласия лица
  role          TEXT,
  phone         TEXT,
  email         TEXT,
  note          TEXT,
  source_url    TEXT,
  source_date   TEXT,
  is_private_person INTEGER NOT NULL DEFAULT 0,
  consent_at    TEXT,                       -- дата согласия на хранение/показ (для частных лиц)
  created_at    TEXT NOT NULL
);
-- @@
CREATE INDEX IF NOT EXISTS idx_contacts_owner ON contacts(owner_type, owner_id);
-- @@

-- Водоёмы и наблюдения лёд/уровень воды
CREATE TABLE IF NOT EXISTS water_bodies (
  id          INTEGER PRIMARY KEY,
  name        TEXT NOT NULL,
  kind        TEXT NOT NULL DEFAULT 'lake', -- lake | river | reservoir
  region_code TEXT REFERENCES regions(code),
  lat         REAL,
  lon         REAL
);
-- @@
CREATE TABLE IF NOT EXISTS ice_water_observations (
  id            INTEGER PRIMARY KEY,
  water_body_id INTEGER REFERENCES water_bodies(id) ON DELETE SET NULL,
  water_name    TEXT,                       -- если водоём не из справочника
  kind          TEXT NOT NULL CHECK (kind IN ('ice_thickness_cm','water_level_cm')),
  value         REAL NOT NULL,
  lat           REAL,
  lon           REAL,
  observed_at   TEXT NOT NULL,              -- когда измерено (ISO 8601)
  source        TEXT NOT NULL DEFAULT 'user', -- user | official
  source_url    TEXT,
  note          TEXT,
  created_at    TEXT NOT NULL
);
-- @@
CREATE INDEX IF NOT EXISTS idx_iwo_water ON ice_water_observations(water_body_id, observed_at);
-- @@

-- Зоны сотовой связи (оператор, технология, источник; краудсорсинг помечается флагом)
CREATE TABLE IF NOT EXISTS coverage_zones (
  id          INTEGER PRIMARY KEY,
  operator    TEXT NOT NULL,                -- mts | megafon | beeline | tele2
  tech        TEXT,                         -- 2g | 3g | 4g | 5g
  crowd       INTEGER NOT NULL DEFAULT 0,
  source_url  TEXT,
  source_date TEXT,
  geometry    TEXT NOT NULL                 -- GeoJSON Polygon / MultiPolygon
);
-- @@
CREATE VIRTUAL TABLE IF NOT EXISTS coverage_zones_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);
-- @@

-- Напоминания: сезоны и квоты (даты берутся из официальных актов, источник обязателен)
CREATE TABLE IF NOT EXISTS reminders (
  id          INTEGER PRIMARY KEY,
  title       TEXT NOT NULL,
  region_code TEXT REFERENCES regions(code),
  starts_on   TEXT,
  ends_on     TEXT,
  remind_at   TEXT,
  source_url  TEXT,
  source_date TEXT,
  done        INTEGER NOT NULL DEFAULT 0
);
-- @@

-- Треки (запись только во время активного маршрута)
CREATE TABLE IF NOT EXISTS tracks (
  id         INTEGER PRIMARY KEY,
  name       TEXT,
  started_at TEXT NOT NULL,
  ended_at   TEXT
);
-- @@
CREATE TABLE IF NOT EXISTS track_points (
  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
  seq      INTEGER NOT NULL,
  lat      REAL NOT NULL,
  lon      REAL NOT NULL,
  ts       TEXT NOT NULL,
  accuracy REAL,
  PRIMARY KEY (track_id, seq)
);
-- @@

-- Полнотекстовый поиск по названиям (FTS5). ref_type: hunting_ground | salt_lick | fishing_spot | water_body
CREATE VIRTUAL TABLE IF NOT EXISTS names_fts USING fts5(
  name,
  ref_type UNINDEXED,
  ref_id   UNINDEXED,
  tokenize = 'unicode61'
);
-- @@

-- Триггеры: держим R-tree и FTS в согласованном виде
CREATE TRIGGER IF NOT EXISTS trg_hg_ai AFTER INSERT ON hunting_grounds BEGIN
  INSERT INTO names_fts(name, ref_type, ref_id) VALUES (new.name, 'hunting_ground', new.id);
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_hg_ad AFTER DELETE ON hunting_grounds BEGIN
  DELETE FROM hunting_grounds_rtree WHERE id = old.id;
  DELETE FROM names_fts WHERE ref_type = 'hunting_ground' AND ref_id = old.id;
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_sl_ai AFTER INSERT ON salt_licks BEGIN
  INSERT INTO salt_licks_rtree(id, min_lon, max_lon, min_lat, max_lat) VALUES (new.id, new.lon, new.lon, new.lat, new.lat);
  INSERT INTO names_fts(name, ref_type, ref_id) VALUES (COALESCE(new.name, ''), 'salt_lick', new.id);
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_sl_ad AFTER DELETE ON salt_licks BEGIN
  DELETE FROM salt_licks_rtree WHERE id = old.id;
  DELETE FROM names_fts WHERE ref_type = 'salt_lick' AND ref_id = old.id;
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_fs_ai AFTER INSERT ON fishing_spots BEGIN
  INSERT INTO fishing_spots_rtree(id, min_lon, max_lon, min_lat, max_lat) VALUES (new.id, new.lon, new.lon, new.lat, new.lat);
  INSERT INTO names_fts(name, ref_type, ref_id) VALUES (COALESCE(new.name, ''), 'fishing_spot', new.id);
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_fs_ad AFTER DELETE ON fishing_spots BEGIN
  DELETE FROM fishing_spots_rtree WHERE id = old.id;
  DELETE FROM names_fts WHERE ref_type = 'fishing_spot' AND ref_id = old.id;
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_wb_ai AFTER INSERT ON water_bodies BEGIN
  INSERT INTO names_fts(name, ref_type, ref_id) VALUES (new.name, 'water_body', new.id);
END;
-- @@
CREATE TRIGGER IF NOT EXISTS trg_wb_ad AFTER DELETE ON water_bodies BEGIN
  DELETE FROM names_fts WHERE ref_type = 'water_body' AND ref_id = old.id;
END;
-- @@
-- Для hunting_grounds и coverage_zones bbox вычисляется в коде при импорте
-- (в SQL по GeoJSON считать неудобно): запись в *_rtree делает репозиторий.
