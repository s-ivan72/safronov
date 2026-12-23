import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../map/offline_style.dart' show installedRegionPack;
import 'pack_manifest.dart';
import 'pack_store.dart';
import 'region_data.dart';

/// Менеджер регионов России: поиск, группировка по федеральным округам,
/// скачивание с докачкой, проверка места, удаление.
class RegionManagerScreen extends StatefulWidget {
  const RegionManagerScreen({
    super.key,
    this.store,
    this.initialRegion,
    this.autoDownloadBasemap = false,
  });

  final PackStore? store;
  final Region? initialRegion;
  final bool autoDownloadBasemap;

  @override
  State<RegionManagerScreen> createState() => _RegionManagerScreenState();
}

class _RegionManagerScreenState extends State<RegionManagerScreen> {
  late final PackStore _store = widget.store ?? PackStore();
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _onlyInstalled = false;
  bool _autoStarted = false;

  PackManifest? _manifest;
  String? _error;
  int? _free;
  final Map<String, PackState> _states = {};
  final Set<String> _localBasemaps = {};
  final Map<String, double> _progress = {};
  final Map<String, CancelToken> _running = {};

  String _key(PackItem it) => '${it.region}/${it.layer.code}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final m = await _store.fetchManifest();
      final free = await _store.freeBytes();
      for (final it in m.items) {
        _states[_key(it)] = await _store.state(it);
        if (_states[_key(it)] == PackState.partial) {
          _progress[_key(it)] = (await _store.partialBytes(it)) / it.size;
        }
      }
      _localBasemaps.clear();
      for (final r in kRegions) {
        if (await installedRegionPack(r) != null) {
          _localBasemaps.add(r.code);
        }
      }
      if (!mounted) return;
      setState(() {
        _manifest = m;
        _free = free;
      });
      if (widget.autoDownloadBasemap && !_autoStarted && widget.initialRegion != null) {
        _autoStarted = true;
        final item = m.find(widget.initialRegion!.code, PackLayer.basemap);
        if (item == null) {
          _snack(
            'Подробная карта для региона «${widget.initialRegion!.nameRu}» ещё готовится к выгрузке. '
            'Пока доступна обзорная офлайн-карта.',
          );
        } else if (_states[_key(item)] != PackState.installed) {
          await _download(item);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось получить список пакетов: нужна сеть. ($e)');
    }
  }

  Future<void> _download(PackItem it) async {
    final k = _key(it);
    final token = CancelToken();
    setState(() {
      _running[k] = token;
      _progress[k] ??= 0;
    });
    try {
      await _store.download(
        it,
        cancel: token,
        onProgress: (d, t) {
          if (mounted) setState(() => _progress[k] = d / t);
        },
      );
      _states[k] = PackState.installed;
      if (it.layer == PackLayer.basemap) _localBasemaps.add(it.region);
      RegionData.invalidate();
      _snack('Готово: ${it.file}');
    } catch (e) {
      _states[k] = await _store.state(it);
      _snack('$e');
    } finally {
      _running.remove(k);
      _free = await _store.freeBytes();
      if (mounted) setState(() {});
    }
  }

  Future<void> _delete(PackItem it) async {
    await _store.delete(it);
    RegionData.invalidate();
    final k = _key(it);
    _states[k] = PackState.absent;
    if (it.layer == PackLayer.basemap) _localBasemaps.remove(it.region);
    _progress.remove(k);
    _free = await _store.freeBytes();
    if (mounted) setState(() {});
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  bool _regionHasInstalled(Region r, PackManifest m) {
    if (_localBasemaps.contains(r.code)) return true;
    for (final l in PackLayer.values) {
      final it = m.find(r.code, l);
      if (it != null && _states[_key(it)] == PackState.installed) return true;
    }
    return false;
  }

  Widget _row(PackItem it) {
    final k = _key(it);
    final st = _states[k] ?? PackState.absent;
    final running = _running.containsKey(k);
    final prog = _progress[k];
    final String status;
    switch (st) {
      case PackState.installed:
        status = 'скачано';
      case PackState.outdated:
        status = 'есть обновление';
      case PackState.partial:
        status = 'докачать (${((prog ?? 0) * 100).toStringAsFixed(0)}%)';
      case PackState.absent:
        status = 'не скачано';
    }
    return ListTile(
      dense: true,
      title: Text(it.layer.titleRu),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${formatBytes(it.size)} · $status'),
          if (running) LinearProgressIndicator(value: prog),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (running)
            IconButton(
              tooltip: 'Остановить',
              icon: const Icon(Icons.pause),
              onPressed: () => _running[k]?.cancel(),
            )
          else if (st != PackState.installed)
            IconButton(
              tooltip: st == PackState.outdated ? 'Обновить' : 'Скачать',
              icon: Icon(st == PackState.outdated ? Icons.update : Icons.download),
              onPressed: () => _download(it),
            ),
          if (!running && st != PackState.absent)
            IconButton(
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(it),
            ),
        ],
      ),
    );
  }

  Widget _regionSection(Region r, PackManifest m, {bool highlight = false}) {
    final items = <PackItem>[
      for (final l in PackLayer.values)
        if (m.find(r.code, l) != null) m.find(r.code, l)!,
    ];
    final hasLocal = _localBasemaps.contains(r.code);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          tileColor: highlight ? Theme.of(context).colorScheme.primaryContainer.withAlpha(80) : null,
          title: Text(
            highlight ? 'Ваш регион: ${r.nameRu}' : r.nameRu,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            items.isEmpty
                ? (hasLocal
                    ? '${r.district.nameRu} · офлайн-подложка установлена на телефоне'
                    : '${r.district.nameRu} · пакет карты готовится к выгрузке (доступна обзорная карта)')
                : r.district.nameRu,
          ),
        ),
        for (final it in items) _row(it),
        const Divider(height: 1),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _manifest;
    final trimmed = _query.trim();
    final filtered = m == null
        ? const <Region>[]
        : searchRegions(trimmed).where((r) => !_onlyInstalled || _regionHasInstalled(r, m)).toList();
    final grouped = regionsByDistrict(filtered);
    final pinned = widget.initialRegion;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Регионы и пакеты'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _error != null
          ? Padding(padding: const EdgeInsets.all(16), child: Text(_error!))
          : m == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Text(
                        'Без пакетов карта показывает обзорную карту (мелкий масштаб). '
                        'Свободно: ${_free == null ? '?' : formatBytes(_free!)} · список ${m.version}',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        controller: _search,
                        decoration: InputDecoration(
                          hintText: 'Поиск региона России...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: trimmed.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Очистить',
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _query = '');
                                  },
                                ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          FilterChip(
                            label: const Text('Только скачанные'),
                            selected: _onlyInstalled,
                            onSelected: (v) => setState(() => _onlyInstalled = v),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    if (pinned != null && trimmed.isEmpty && !_onlyInstalled)
                      _regionSection(pinned, m, highlight: true),
                    if (m.find(kAllRegionsCode, PackLayer.roadsAll) != null &&
                        trimmed.isEmpty &&
                        !_onlyInstalled) ...[
                      const ListTile(
                        title: Text('Общий пакет дорог (Сибирь, 5 регионов)',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          'Один пакет дорог на 5 сибирских регионов: маршрут строится через границы регионов.',
                        ),
                      ),
                      _row(m.find(kAllRegionsCode, PackLayer.roadsAll)!),
                      const Divider(height: 1),
                    ],
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Ничего не найдено. Сбросьте поиск или фильтр.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else if (trimmed.isNotEmpty || _onlyInstalled)
                      for (final r in filtered) _regionSection(r, m)
                    else
                      for (final entry in grouped.entries)
                        ExpansionTile(
                          initiallyExpanded: entry.key == (pinned?.district ?? FederalDistrict.siberian),
                          title: Text(
                            '${entry.key.nameRu} (${entry.value.length})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          children: [
                            for (final r in entry.value) _regionSection(r, m),
                          ],
                        ),
                  ],
                ),
    );
  }
}
