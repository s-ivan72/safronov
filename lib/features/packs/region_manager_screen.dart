import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import 'pack_manifest.dart';
import 'pack_store.dart';
import 'region_data.dart';

/// Менеджер регионов: для каждого региона и слоя — размер, скачать/докачать, обновить, удалить.
class RegionManagerScreen extends StatefulWidget {
  const RegionManagerScreen({super.key, this.store});

  final PackStore? store;

  @override
  State<RegionManagerScreen> createState() => _RegionManagerScreenState();
}

class _RegionManagerScreenState extends State<RegionManagerScreen> {
  late final PackStore _store = widget.store ?? PackStore();
  PackManifest? _manifest;
  String? _error;
  int? _free;
  final Map<String, PackState> _states = {};
  final Map<String, double> _progress = {};
  final Map<String, CancelToken> _running = {};

  String _key(PackItem it) => '${it.region}/${it.layer.code}';

  @override
  void initState() {
    super.initState();
    _load();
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
      if (!mounted) return;
      setState(() {
        _manifest = m;
        _free = free;
      });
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
    _progress.remove(k);
    _free = await _store.freeBytes();
    if (mounted) setState(() {});
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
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

  @override
  Widget build(BuildContext context) {
    final m = _manifest;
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
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Без пакетов карта показывает только обзор (мелкий масштаб). '
                        'Свободно: ${_free == null ? '?' : formatBytes(_free!)} · список ${m.version}\n'
                        'Регионы, где уже что-то скачано, на карте обведены зелёной рамкой '
                        '(слой «Скачанные области» в «Слоях»). Рамка примерная, по прямоугольнику региона.',
                      ),
                    ),
                    if (m.find(kAllRegionsCode, PackLayer.roadsAll) != null) ...[
                      const ListTile(
                        title: Text('Все 5 регионов', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          'Один пакет дорог на все регионы: маршрут строится и через границы регионов. '
                          'Если он скачан, отдельные «Маршруты (пешком)» по регионам не нужны.',
                        ),
                      ),
                      _row(m.find(kAllRegionsCode, PackLayer.roadsAll)!),
                      const Divider(),
                    ],
                    for (final r in kRegions) ...[
                      ListTile(
                        title: Text(r.nameRu, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      for (final l in PackLayer.values)
                        if (m.find(r.code, l) != null) _row(m.find(r.code, l)!),
                      const Divider(),
                    ],
                  ],
                ),
    );
  }
}
