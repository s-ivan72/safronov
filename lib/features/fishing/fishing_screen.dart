import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../../core/diag/diag.dart';
import '../../core/ui/common.dart';
import '../map/map_screen.dart';
import 'fishing_edit_screen.dart';
import 'fishing_filter_sheet.dart';
import 'fishing_repository.dart';
import 'fishing_spot.dart';

/// Места рыбалки по сезонам: список с фильтром, добавить, изменить, удалить, показать на карте.
class FishingScreen extends StatefulWidget {
  const FishingScreen({super.key, required this.region});

  final Region region;

  @override
  State<FishingScreen> createState() => _FishingScreenState();
}

class _FishingScreenState extends State<FishingScreen> {
  List<FishingSpot>? _all;
  FishingFilter _filter = const FishingFilter();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await FishingRepository(await AppDatabase.open()).all();
    if (mounted) setState(() => _all = items);
  }

  Future<void> _edit({FishingSpot? s}) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => FishingEditScreen(existing: s, lat: widget.region.centerLat, lon: widget.region.centerLon),
    ));
    if (changed == true) _load();
  }

  void _showOnMap(FishingSpot s) {
    if (Diag.safeMode) {
      toast(context, 'Безопасный режим: карта выключена');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MapScreen(region: widget.region, focusLat: s.lat, focusLon: s.lon),
    )).then((_) => _load());
  }

  Future<void> _pickFilter() async {
    final f = await showFishingFilter(context, _filter);
    if (f != null) setState(() => _filter = f);
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final items = all == null ? null : _filter.apply(all, DateTime.now());
    final hidden = (all?.length ?? 0) - (items?.length ?? 0);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Рыбалка по сезонам'),
        actions: [
          IconButton(tooltip: 'Фильтр', iconSize: 30, icon: const Icon(Icons.filter_alt), onPressed: _pickFilter),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Добавить', style: TextStyle(fontSize: 18)),
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                ListTile(
                  tileColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                  leading: const Icon(Icons.filter_alt),
                  title: Text(
                    [
                      _filter.onlyCurrentSeason ? 'Только текущий сезон' : 'Все сезоны',
                      if (_filter.fish.isNotEmpty) 'рыба: ${_filter.fish.join(', ')}',
                    ].join('; '),
                  ),
                  subtitle: hidden > 0 ? Text('Скрыто фильтром: $hidden') : null,
                  onTap: _pickFilter,
                ),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      all!.isEmpty
                          ? 'Мест пока нет.\nНажмите «Добавить» или на карте долго нажмите на место.'
                          : 'Под фильтр ничего не подходит. Нажмите на строку фильтра выше.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                for (final s in items) ...[
                  ListTile(
                    minVerticalPadding: 12,
                    leading: const Icon(Icons.set_meal, color: Color(0xFF1565C0), size: 32),
                    title: Text(s.name, style: const TextStyle(fontSize: 18)),
                    subtitle: Text([
                      if (s.species.isNotEmpty) s.species.join(', '),
                      s.seasonsText,
                      if (s.note != null) s.note!,
                    ].join('\n')),
                    onTap: () => _edit(s: s),
                    trailing: IconButton(
                      tooltip: 'На карте',
                      iconSize: 32,
                      icon: const Icon(Icons.map),
                      onPressed: () => _showOnMap(s),
                    ),
                  ),
                  const Divider(height: 1),
                ],
              ],
            ),
    );
  }
}
