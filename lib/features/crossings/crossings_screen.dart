import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../routing/water/water_pack.dart';
import '../routing/water/water_packs.dart';
import 'crossing_catalog.dart';
import 'crossing_marks.dart';
import 'crossing_status.dart';

/// Переправы региона: ледовые (из собранного набора с источниками) и паромы из OSM (водный пакет).
/// По каждой можно отметить «открыта/закрыта с даты»; отметка хранится в телефоне и ждёт отправки на сервер.
class CrossingsScreen extends StatefulWidget {
  const CrossingsScreen({super.key, required this.region});

  final Region region;

  @override
  State<CrossingsScreen> createState() => _CrossingsScreenState();
}

class _CrossingsScreenState extends State<CrossingsScreen> {
  CrossingCatalog? _cat;
  CrossingMarkRepository? _repo;
  /// Паромы OSM региона: ключ отметок → название.
  List<(String, String)> _ferries = const [];
  bool _waterMissing = false;
  final Map<String, CrossingMark?> _marks = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cat = CrossingCatalog.parse(await rootBundle.loadString('assets/data/ice_crossings.json'));
    final db = await AppDatabase.open();
    final repo = CrossingMarkRepository(db.db);
    final pack = await WaterPacks.load(widget.region.code);
    final names = <(String, String)>[
      for (final f in pack?.ferries ?? const <FerryLine>[]) (ferryKey(widget.region.code, f), ferryTitle(f)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final keys = [for (final c in cat.crossingsIn(widget.region.code)) c.key, for (final n in names) n.$1];
    for (final k in keys) {
      _marks[k] = await repo.latestFor(k);
    }
    if (!mounted) return;
    setState(() {
      _cat = cat;
      _repo = repo;
      _ferries = names;
      _waterMissing = pack == null;
    });
  }

  Future<void> _open({required String key, required String title, IceCrossing? ice}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CrossingCard(
        crossingKey: key,
        title: title,
        ice: ice,
        authorities: _cat!.authoritiesIn(widget.region.code),
        repo: _repo!,
      ),
    );
    _marks[key] = await _repo!.latestFor(key);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cat = _cat;
    return Scaffold(
      appBar: AppBar(title: Text('Переправы: ${widget.region.nameRu}')),
      body: cat == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                if (!widget.region.hasGuides &&
                    cat.crossingsIn(widget.region.code).isEmpty &&
                    _ferries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          'Для региона «${widget.region.nameRu}» справочник переправ и водных маршрутов ещё не наполнен. '
                          'Офлайн-карта, компас, запись треков и ваши личные точки («Мои места», «Солонцы», «Рыбалка») работают в полном объёме.',
                        ),
                      ),
                    ),
                  ),
                const ListTile(title: Text('Ледовые переправы (официальные сообщения)', style: TextStyle(fontWeight: FontWeight.bold))),
                if (cat.crossingsIn(widget.region.code).isEmpty)
                  const ListTile(title: Text('В собранных источниках нет')),
                for (final c in cat.crossingsIn(widget.region.code))
                  ListTile(
                    leading: const Icon(Icons.ac_unit),
                    title: Text('${c.name} (${c.river})'),
                    subtitle: Text(_subtitle(c.latest, _marks[c.key], historical: c.historical)),
                    onTap: () => _open(key: c.key, title: '${c.name} (${c.river})', ice: c),
                  ),
                const Divider(),
                const ListTile(title: Text('Паромы из OSM', style: TextStyle(fontWeight: FontWeight.bold))),
                if (_waterMissing)
                  const ListTile(title: Text('Скачайте пакет «Реки и паромы» в «Регионы и пакеты»')),
                for (final n in _ferries)
                  ListTile(
                    leading: const Icon(Icons.directions_ferry),
                    title: Text(n.$2),
                    subtitle: Text('${_subtitle(null, _marks[n.$1])}\n${n.$1.split(':').last}'),
                    onTap: () => _open(key: n.$1, title: n.$2),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('Набор источников собран ${cat.compiledOn}. Статус верен только на дату сообщения.'),
                ),
              ],
            ),
    );
  }

  static String _subtitle(CrossingEvent? e, CrossingMark? m, {bool historical = false}) {
    final parts = <String>[
      if (historical) 'сейчас не действует (по источнику)',
      if (e != null) 'Официально: ${e.statusRu}, ${e.dateText}',
      if (m != null) 'Отметка: ${m.summaryRu.toLowerCase()}${m.fromOthers ? ' (другой пользователь)' : ''}',
      if (e == null && m == null && !historical) 'Нет данных о состоянии',
    ];
    return parts.join('\n');
  }
}

/// Карточка переправы: состояние, отметка пользователя, «Кто отвечает / источник».
class CrossingCard extends StatefulWidget {
  const CrossingCard({super.key, required this.crossingKey, required this.title, required this.authorities, required this.repo, this.ice});

  final String crossingKey;
  final String title;
  final IceCrossing? ice;
  final List<CrossingAuthority> authorities;
  final CrossingMarkRepository repo;

  @override
  State<CrossingCard> createState() => _CrossingCardState();
}

class _CrossingCardState extends State<CrossingCard> {
  List<CrossingMark> _marks = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final m = await widget.repo.allFor(widget.crossingKey);
    if (mounted) setState(() => _marks = m);
  }

  Future<void> _mark(bool open) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: now.add(const Duration(days: 30)),
      helpText: open ? 'Открыта с какого дня' : 'Закрыта с какого дня',
    );
    if (d == null) return;
    await widget.repo.add(CrossingMark(crossingKey: widget.crossingKey, open: open, since: d, createdAt: DateTime.now()));
    await _reload();
  }

  Widget _link(String label, String url) => InkWell(
        onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(label, style: const TextStyle(color: Color(0xFF1565C0), decoration: TextDecoration.underline)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ice = widget.ice;
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (ice != null) Text([ice.district, if (ice.road != null) ice.road!].join(', ')),
            if (ice != null)
              Text(ice.lat == null ? 'Координат нет: на карте не показана' : 'Точка на карте: ${ice.lat}, ${ice.lon} — ${ice.coordMethod ?? ''}', style: const TextStyle(fontSize: 12, color: Color(0xFFB71C1C))),
            if (ice?.note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(ice!.note!)),
            const SizedBox(height: 12),
            const Text('Отметки пользователей', style: bold),
            if (_marks.isEmpty) const Text('Пока нет'),
            for (final m in _marks.take(5))
              Text('${m.summaryRu}${m.fromOthers ? ' (другой пользователь)' : ''}${m.syncStatus == 'pending' ? ' · ждёт отправки на сервер' : ''}'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: FilledButton.icon(onPressed: () => _mark(true), icon: const Icon(Icons.check_circle), label: const Text('Открыта с…'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton.icon(onPressed: () => _mark(false), icon: const Icon(Icons.block), label: const Text('Закрыта с…'))),
              ],
            ),
            const Text('Отметка сохраняется в телефоне; сервер для обмена отметками будет позже.', style: TextStyle(fontSize: 12)),
            if (ice != null) ...[
              const SizedBox(height: 12),
              const Text('Официальные сообщения', style: bold),
              if (ice.events.isEmpty) const Text('Нет'),
              for (final e in ice.events) ...[
                Text('${e.statusRu[0].toUpperCase()}${e.statusRu.substring(1)}: ${e.dateText}${e.loadT != null ? ', до ${e.loadT} т' : ''}${e.verified ? '' : ' (требует проверки)'}'),
                _link(e.source, e.url),
              ],
              const SizedBox(height: 8),
              Text('Отвечает: ${ice.responsible}'),
            ],
            const SizedBox(height: 12),
            const Text('Кто отвечает / источник (по региону)', style: bold),
            if (widget.authorities.isEmpty) const Text('Не найдено'),
            for (final a in widget.authorities) ...[
              const SizedBox(height: 6),
              Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(a.role),
              if (!a.verified) Text(a.note ?? 'требует проверки', style: const TextStyle(color: Color(0xFFB71C1C))),
              _link('источник (проверено ${a.checkedOn})', a.url),
            ],
          ],
        ),
      ),
    );
  }
}
