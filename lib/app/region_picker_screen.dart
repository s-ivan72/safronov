import 'package:material_ui/material_ui.dart';

import 'region_prefs.dart';
import 'regions.dart';

/// Экран выбора региона России: поиск по названию/округу, группировка по федеральным округам
/// и кнопка «Определить мой регион по GPS».
class RegionPickerScreen extends StatefulWidget {
  const RegionPickerScreen({
    super.key,
    required this.current,
    this.homeRegion,
    this.gpsDetector,
  });

  final Region current;
  final Region? homeRegion;
  final Future<GpsRegionResult> Function()? gpsDetector;

  @override
  State<RegionPickerScreen> createState() => _RegionPickerScreenState();
}

class _RegionPickerScreenState extends State<RegionPickerScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _detecting = false;
  String? _gpsMessage;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _detectByGps() async {
    setState(() {
      _detecting = true;
      _gpsMessage = null;
    });
    final res = await (widget.gpsDetector?.call() ?? detectRegionFromGps());
    if (!mounted) return;
    setState(() => _detecting = false);
    if (res.region != null) {
      Navigator.of(context).pop(res.region);
    } else {
      setState(() => _gpsMessage = res.errorRu ?? 'Не удалось определить регион.');
    }
  }

  Widget _regionTile(Region r) {
    final isSelected = r.code == widget.current.code;
    final isHome = widget.homeRegion?.code == r.code;
    final tags = <String>[
      if (isHome) 'домашний',
      if (r.hasGuides) 'есть справочники',
    ];
    return ListTile(
      title: Text(
        r.nameRu,
        style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.normal),
      ),
      subtitle: Text(
        tags.isEmpty ? r.district.nameRu : '${r.district.nameRu} · ${tags.join(' · ')}',
      ),
      trailing: isSelected
          ? Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary)
          : const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).pop(r),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = _query.trim();
    final filtered = searchRegions(trimmed);
    final grouped = regionsByDistrict(filtered);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Выбор региона России')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Поиск региона или округа (например, Оренбург)',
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
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _detecting ? null : _detectByGps,
                icon: _detecting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
                label: Text(_detecting ? 'Определяем регион по GPS...' : 'Определить мой регион по GPS'),
              ),
            ),
          ),
          if (_gpsMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _gpsMessage!,
                style: TextStyle(color: theme.colorScheme.error, fontSize: 13),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Регион не найден. Попробуйте другое название.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : trimmed.isNotEmpty
                    ? ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => _regionTile(filtered[i]),
                      )
                    : ListView(
                        children: [
                          for (final entry in grouped.entries)
                            ExpansionTile(
                              initiallyExpanded: entry.key == widget.current.district,
                              title: Text(
                                '${entry.key.nameRu} (${entry.value.length})',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              children: [
                                for (final r in entry.value) _regionTile(r),
                              ],
                            ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}
