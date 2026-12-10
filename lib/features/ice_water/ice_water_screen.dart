import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import 'ice_water_observation.dart';
import 'ice_water_repository.dart';

/// Список и ввод наблюдений за льдом и уровнем воды (офлайн, SQLite).
/// TODO: официальные данные (Росгидромет и т.п.): источник и лицензия не проверены (требует проверки).
class IceWaterScreen extends StatefulWidget {
  const IceWaterScreen({super.key, required this.region});

  final Region region;

  @override
  State<IceWaterScreen> createState() => _IceWaterScreenState();
}

class _IceWaterScreenState extends State<IceWaterScreen> {
  IceWaterRepository? _repo;
  List<IceWaterObservation> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.open();
    _repo = IceWaterRepository(db);
    final items = await _repo!.latest();
    if (mounted) setState(() => _items = items);
  }

  Future<void> _add() async {
    final nameCtl = TextEditingController();
    final valueCtl = TextEditingController();
    var kind = ObservationKind.iceThicknessCm;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Новое наблюдение'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<ObservationKind>(
                value: kind,
                isExpanded: true,
                items: [
                  for (final k in ObservationKind.values)
                    DropdownMenuItem(value: k, child: Text(k.titleRu)),
                ],
                onChanged: (k) => setLocal(() => kind = k ?? kind),
              ),
              TextField(
                controller: nameCtl,
                decoration: const InputDecoration(labelText: 'Водоём'),
              ),
              TextField(
                controller: valueCtl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Значение'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    final value = double.tryParse(valueCtl.text.replaceAll(',', '.'));
    if (ok == true && value != null) {
      // TODO: подставить текущие координаты, когда будет сервис местоположения (только во время маршрута).
      await _repo!.add(
        IceWaterObservation(
          kind: kind,
          value: value,
          observedAt: DateTime.now(),
          waterName: nameCtl.text.trim().isEmpty ? null : nameCtl.text.trim(),
        ),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Лёд и вода: ${widget.region.nameRu}')),
      floatingActionButton: FloatingActionButton(
        onPressed: _repo == null ? null : _add,
        child: const Icon(Icons.add),
      ),
      body: _items.isEmpty
          ? const Center(child: Text('Наблюдений пока нет'))
          : ListView(
              children: [
                for (final o in _items)
                  ListTile(
                    title: Text(
                      '${o.kind.titleRu}: ${o.value.toStringAsFixed(0)}',
                    ),
                    subtitle: Text(
                      '${o.waterName ?? 'без названия'} · ${o.observedAt.toLocal().toString().substring(0, 16)}'
                      ' · ${o.source == 'official' ? 'официальный источник' : 'добавлено пользователем'}',
                    ),
                  ),
              ],
            ),
    );
  }
}
