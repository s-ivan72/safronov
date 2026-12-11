import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../map/map_screen.dart';
import 'fishing_edit_screen.dart';
import 'fishing_repository.dart';
import 'fishing_spot.dart';

/// «Мои места»: избранные места рыбалки. Личные, никуда не отправляются.
/// Резервная копия: JSON-файл в папке приложения на карте памяти (Android/data/.../files).
class MyPlacesScreen extends StatefulWidget {
  const MyPlacesScreen({super.key, required this.region});

  final Region region;

  @override
  State<MyPlacesScreen> createState() => _MyPlacesScreenState();
}

enum _Sort { river, fish, name }

class _MyPlacesScreenState extends State<MyPlacesScreen> {
  List<FishingSpot> _all = [];
  _Sort _sort = _Sort.river;
  bool _onlyFav = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await FishingRepository(await AppDatabase.open()).all();
    if (mounted) setState(() => _all = all);
  }

  List<FishingSpot> get _items {
    final l = _all.where((s) => !_onlyFav || s.favorite).toList();
    String key(FishingSpot s) => switch (_sort) {
      _Sort.river => '${s.waterBody ?? '\uffff'}|${s.name}',
      _Sort.fish => '${s.species.isEmpty ? '\uffff' : s.species.first}|${s.name}',
      _Sort.name => s.name,
    };
    l.sort((a, b) => key(a).toLowerCase().compareTo(key(b).toLowerCase()));
    return l;
  }

  Future<Directory> _backupDir() async =>
      (await getExternalStorageDirectory()) ?? await getApplicationDocumentsDirectory();

  Future<void> _export() async {
    final dir = await _backupDir();
    final d = DateTime.now();
    final name =
        'moi_mesta_${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}.json';
    final f = File(p.join(dir.path, name));
    await f.writeAsString(const JsonEncoder.withIndent(' ').convert({
      'app': 'moj_navigator',
      'kind': 'fishing_spots',
      'version': 1,
      'spots': [for (final s in _all) s.toJson()],
    }));
    _snack('Сохранено ${_all.length} мест: ${f.path}');
  }

  Future<void> _import() async {
    final dir = await _backupDir();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('moi_mesta_') && f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    if (files.isEmpty) {
      _snack('Нет файлов moi_mesta_*.json в ${dir.path}');
      return;
    }
    if (!mounted) return;
    final f = await showDialog<File>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Загрузить из копии'),
        children: [
          for (final f in files)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: Text(p.basename(f.path), style: const TextStyle(fontSize: 17)),
            ),
        ],
      ),
    );
    if (f == null) return;
    final n = await importSpots(await f.readAsString(), FishingRepository(await AppDatabase.open()));
    await _load();
    _snack('Добавлено мест: $n (повторы пропущены)');
  }

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои места'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => v == 'export' ? _export() : _import(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'export', child: Text('Сохранить копию (JSON)')),
              PopupMenuItem(value: 'import', child: Text('Загрузить из копии')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(spacing: 8, children: [
              FilterChip(
                label: const Text('★ только избранные'),
                selected: _onlyFav,
                onSelected: (v) => setState(() => _onlyFav = v),
              ),
              for (final s in _Sort.values)
                ChoiceChip(
                  label: Text(switch (s) {
                    _Sort.river => 'по реке',
                    _Sort.fish => 'по рыбе',
                    _Sort.name => 'по названию',
                  }),
                  selected: _sort == s,
                  onSelected: (_) => setState(() => _sort = s),
                ),
            ]),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Пока пусто. Откройте место рыбалки и нажмите ☆ вверху.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 17)),
                    ),
                  )
                : ListView(
                    children: [
                      for (final s in items)
                        ListTile(
                          leading: Icon(s.favorite ? Icons.star : Icons.star_border,
                              color: s.favorite ? const Color(0xFFFFA000) : null),
                          title: Text(s.name, style: const TextStyle(fontSize: 18)),
                          subtitle: Text([
                            if (s.waterBody != null) s.waterBody!,
                            if (s.species.isNotEmpty) s.species.join(', '),
                            s.seasonsText,
                          ].join(' · ')),
                          onTap: () async {
                            await Navigator.of(context).push(MaterialPageRoute<bool>(
                              builder: (_) => FishingEditScreen(existing: s, lat: s.lat, lon: s.lon),
                            ));
                            await _load();
                          },
                          trailing: IconButton(
                            tooltip: 'Маршрут сюда',
                            icon: const Icon(Icons.alt_route, color: Color(0xFFD32F2F)),
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => MapScreen(
                                region: widget.region,
                                focusLat: s.lat,
                                focusLon: s.lon,
                                routeToFocus: true,
                              ),
                            )),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Загрузить места из JSON-копии. Повторы (то же название и координаты) пропускаются.
Future<int> importSpots(String text, FishingRepository repo) async {
  final j = jsonDecode(text) as Map<String, dynamic>;
  final existing = await repo.all();
  String k(FishingSpot s) => '${s.name}|${s.lat.toStringAsFixed(5)}|${s.lon.toStringAsFixed(5)}';
  final have = existing.map(k).toSet();
  var n = 0;
  for (final e in (j['spots'] as List? ?? const [])) {
    final s = FishingSpot.fromJson(Map<String, dynamic>.from(e as Map));
    if (have.add(k(s))) {
      await repo.add(s);
      n++;
    }
  }
  return n;
}
