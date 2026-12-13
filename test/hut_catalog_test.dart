import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:moj_navigator/features/huts/hut_catalog.dart';
import 'package:moj_navigator/features/packs/region_data.dart' show Hut;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Backend implements HutSyncBackend {
  bool fail = false;
  final photos = <int>[];
  List<HutReport> remote = [];
  var n = 0;
  @override
  Future<List<String>> pushReports(List<HutReport> items) async {
    if (fail) throw const SocketException('нет сети');
    return [for (final _ in items) 'rep${n++}'];
  }

  @override
  Future<List<String>> pushReviews(List<HutReview> items) async => [
    for (final _ in items) 'rev${n++}',
  ];
  @override
  Future<String> pushPhoto(HutPhoto photo, List<int> jpegBytes) async {
    photos.add(jpegBytes.length);
    return 'ph${n++}';
  }

  @override
  Future<List<HutReport>> pullReports({DateTime? since}) async => remote;
  @override
  Future<List<HutReview>> pullReviews({DateTime? since}) async => const [];
}

Future<String> _schema() async =>
    File('assets/db/schema.sql').readAsStringSync();

void main() {
  sqfliteFfiInit();
  late AppDatabase db;
  late HutCatalogRepository repo;
  setUp(() async {
    db = await AppDatabase.openWith(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      loadSchema: _schema,
    );
    repo = HutCatalogRepository(db.db);
  });
  tearDown(() => db.db.close());

  test('ключи избушек', () {
    expect(
      osmHutKey(
        const Hut(name: 'x', kind: 'wilderness_hut', lat: 52.123456, lon: 91.5),
      ),
      'osm:52.12346,91.50000',
    );
    expect(userHutKey(7), 'user:7');
  });

  test('счётчики и последний отчёт по дате осмотра', () async {
    const k = 'osm:1,2';
    await repo.addReport(
      HutReport(
        hutKey: k,
        condition: HutCondition.ok,
        observedOn: DateTime(2026, 10, 1),
        createdAt: DateTime(2026, 12, 12),
      ),
    );
    await repo.addReport(
      HutReport(
        hutKey: k,
        condition: HutCondition.looted,
        observedOn: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 2),
        note: 'печку унесли',
      ),
    );
    await repo.addReview(
      HutReview(hutKey: k, text: 'Нары на 4', createdAt: DateTime.now()),
    );
    await repo.addPhoto(
      HutPhoto(hutKey: k, path: '/x.jpg', bytes: 1000, takenAt: DateTime.now()),
    );
    await repo.addReport(
      HutReport(
        hutKey: 'other',
        condition: HutCondition.damaged,
        observedOn: DateTime(2026, 12, 11),
        createdAt: DateTime.now(),
      ),
    );
    final s = await repo.summary(k);
    expect([s.reports, s.reviews, s.photos], [2, 1, 1]);
    expect(s.latest!.condition, HutCondition.looted);
    expect(s.latest!.summaryRu, 'Разграблена (01.12.2026)');
    expect(s.latestReview!.text, 'Нары на 4');
  });

  test(
    'очередь: ошибка сети ничего не теряет, потом всё уходит, фото с байтами',
    () async {
      final be = _Backend()..fail = true;
      final q = HutSyncQueue(
        repo,
        be,
        readBytes: (_) async => List.filled(123, 0),
      );
      await repo.addReport(
        HutReport(
          hutKey: 'k',
          condition: HutCondition.damaged,
          observedOn: DateTime(2026, 12, 12),
          createdAt: DateTime.now(),
        ),
      );
      await repo.addReview(
        HutReview(hutKey: 'k', text: 't', createdAt: DateTime.now()),
      );
      await repo.addPhoto(
        HutPhoto(
          hutKey: 'k',
          path: '/p.jpg',
          bytes: 123,
          takenAt: DateTime.now(),
        ),
      );
      await expectLater(q.flush(), throwsA(isA<SocketException>()));
      expect((await repo.pendingReports()).length, 1);
      be.fail = false;
      final r = await q.flush();
      expect([r.reports, r.reviews, r.photos], [1, 1, 1]);
      expect(be.photos, [123]);
      expect(await repo.pendingPhotos(), isEmpty);
      final again = await q.flush();
      expect([again.reports, again.reviews, again.photos], [0, 0, 0]);
    },
  );

  test('чужие отчёты: без повторов, обратно не уходят', () async {
    final be = _Backend()
      ..remote = [
        HutReport(
          hutKey: 'k',
          condition: HutCondition.ok,
          observedOn: DateTime(2026, 12, 1),
          createdAt: DateTime.now(),
          remoteId: 'srv1',
        ),
      ];
    final q = HutSyncQueue(repo, be, readBytes: (_) async => const []);
    expect(await q.pull(), 1);
    expect(await q.pull(), 0);
    expect(await repo.pendingReports(), isEmpty);
    expect((await repo.summary('k')).latest!.fromOthers, isTrue);
  });

  test(
    'миграция 3 -> 13: старая база получает таблицы переправ и каталога',
    () async {
      final path = '${Directory.systemTemp.createTempSync('mn').path}/m.db';
      final v3 = await AppDatabase.openWith(
        factory: databaseFactoryFfi,
        path: path,
        loadSchema: _schema,
        version: 3,
      );
      await v3.db.close();
      final v12 = await AppDatabase.openWith(
        factory: databaseFactoryFfi,
        path: path,
        loadSchema: _schema,
      );
      for (final t in [
        'crossing_marks',
        'hut_reports',
        'hut_reviews',
        'hut_photos',
        'user_huts',
      ]) {
        expect(await AppDatabase.tableExists(v12.db, t), isTrue, reason: t);
      }
      expect(await v12.db.getVersion(), AppDatabase.schemaVersion);
      expect(AppDatabase.schemaVersion, 13);
      await v12.db.close();
    },
  );
}
