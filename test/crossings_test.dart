import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:moj_navigator/features/crossings/crossing_catalog.dart';
import 'package:moj_navigator/features/crossings/crossing_marks.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeBackend implements CrossingSyncBackend {
  final List<CrossingMark> pushed = [];
  List<CrossingMark> remote = [];
  bool fail = false;

  @override
  Future<List<String>> push(List<CrossingMark> marks) async {
    if (fail) throw const SocketException('нет сети');
    pushed.addAll(marks);
    return [for (final m in marks) 'r${m.id}'];
  }

  @override
  Future<List<CrossingMark>> pull({DateTime? since}) async => remote;
}

void main() {
  group('набор ледовых переправ', () {
    final cat = CrossingCatalog.parse(File('assets/data/ice_crossings.json').readAsStringSync());
    const regions = ['khakassia', 'altai', 'altai_krai', 'tyva', 'krasnoyarsk'];

    test('у каждой записи есть источник и дата, id уникальны', () {
      expect(cat.crossings.length, 13);
      expect(cat.crossings.map((c) => c.id).toSet().length, cat.crossings.length);
      for (final c in cat.crossings) {
        expect(regions, contains(c.region));
        if (!c.historical) expect(c.events, isNotEmpty, reason: c.id);
        for (final e in c.events) {
          expect(e.url, startsWith('https://'));
          expect(e.dateText, isNotEmpty);
          // Без точной даты запись обязана быть помечена «требует проверки».
          if (e.dateIso == null) expect(e.verified, isFalse, reason: c.id);
        }
      }
    });

    test('ответственные есть по всем 5 регионам', () {
      for (final r in regions) {
        expect(cat.authoritiesIn(r), isNotEmpty, reason: r);
      }
      for (final a in cat.authorities) {
        expect(a.url, startsWith('https://'));
      }
    });

    test('последнее сообщение: по точной дате', () {
      final k = cat.crossings.firstWhere((c) => c.id == 'ra-krasnoyarka');
      expect(k.latest!.open, isFalse);
      final b = cat.crossings.firstWhere((c) => c.id == 'ty-belbey');
      expect(b.latest!.open, isFalse); // открытие без года не перебивает закрытие с датой
    });
  });

  group('отметки и очередь синхронизации', () {
    late AppDatabase db;
    late CrossingMarkRepository repo;

    setUp(() async {
      sqfliteFfiInit();
      db = await AppDatabase.openWith(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        loadSchema: () async => File('assets/db/schema.sql').readAsStringSync(),
      );
      repo = CrossingMarkRepository(db.db);
    });
    tearDown(() => db.db.close());

    test('последняя отметка по дате «с какого дня»', () async {
      await repo.add(CrossingMark(crossingKey: 'ice:x', open: true, since: DateTime(2026, 12, 10), createdAt: DateTime(2026, 12, 10)));
      await repo.add(CrossingMark(crossingKey: 'ice:x', open: false, since: DateTime(2026, 12, 1), createdAt: DateTime(2026, 12, 11)));
      final m = await repo.latestFor('ice:x');
      expect(m!.open, isTrue);
      expect(m.summaryRu, 'Открыта с 10.12.2026');
      expect(await repo.latestFor('ice:y'), isNull);
    });

    test('офлайн копится, при связи уходит; ошибка сети не теряет отметки', () async {
      final be = _FakeBackend()..fail = true;
      final q = CrossingSyncQueue(repo, be);
      await repo.add(CrossingMark(crossingKey: 'osm:tyva:Паром', open: false, since: DateTime(2026, 12, 12), createdAt: DateTime.now()));
      await expectLater(q.flush(), throwsA(isA<SocketException>()));
      expect((await repo.pending()).length, 1);
      be.fail = false;
      expect(await q.flush(), 1);
      expect(await repo.pending(), isEmpty);
      expect(await q.flush(), 0);
      expect(be.pushed.single.crossingKey, 'osm:tyva:Паром');
    });

    test('чужие отметки: без повторов и не уходят обратно', () async {
      final be = _FakeBackend()
        ..remote = [CrossingMark(crossingKey: 'ice:x', open: true, since: DateTime(2026, 12, 5), createdAt: DateTime.now(), remoteId: 'srv1')];
      final q = CrossingSyncQueue(repo, be);
      expect(await q.pull(), 1);
      expect(await q.pull(), 0);
      expect(await repo.pending(), isEmpty);
      expect((await repo.latestFor('ice:x'))!.fromOthers, isTrue);
    });
  });
}
