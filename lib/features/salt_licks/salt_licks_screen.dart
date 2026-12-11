import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../../core/diag/diag.dart';
import '../../core/ui/common.dart';
import '../map/map_screen.dart';
import 'salt_lick.dart';
import 'salt_lick_edit_screen.dart';
import 'salt_lick_repository.dart';

/// Список солонцов: добавить, открыть, изменить, удалить, показать на карте.
class SaltLicksScreen extends StatefulWidget {
  const SaltLicksScreen({super.key, required this.region});

  final Region region;

  @override
  State<SaltLicksScreen> createState() => _SaltLicksScreenState();
}

class _SaltLicksScreenState extends State<SaltLicksScreen> {
  List<SaltLick>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await SaltLickRepository(await AppDatabase.open()).all();
    if (mounted) setState(() => _items = items);
  }

  Future<void> _edit({SaltLick? s}) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SaltLickEditScreen(existing: s, lat: widget.region.centerLat, lon: widget.region.centerLon),
    ));
    if (changed == true) _load();
  }

  void _showOnMap(SaltLick s) {
    if (Diag.safeMode) {
      toast(context, 'Безопасный режим: карта выключена');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MapScreen(region: widget.region, focusLat: s.lat, focusLon: s.lon),
    )).then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Солонцы')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Добавить', style: TextStyle(fontSize: 18)),
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Солонцов пока нет.\nНажмите «Добавить» или на карте долго нажмите на место.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final s = items[i];
                    return ListTile(
                      minVerticalPadding: 12,
                      leading: const Icon(Icons.place, color: Color(0xFF8D6E63), size: 32),
                      title: Text(s.name, style: const TextStyle(fontSize: 18)),
                      subtitle: Text([
                        if (s.note != null) s.note!,
                        '${fmtCoord(s.lat)}, ${fmtCoord(s.lon)}',
                      ].join('\n')),
                      onTap: () => _edit(s: s),
                      trailing: IconButton(
                        tooltip: 'На карте',
                        iconSize: 32,
                        icon: const Icon(Icons.map),
                        onPressed: () => _showOnMap(s),
                      ),
                    );
                  },
                ),
    );
  }
}
