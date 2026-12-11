import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/ui/common.dart';
import 'salt_lick.dart';
import 'salt_lick_repository.dart';

/// Добавление или правка солонца. Возвращает true, если сохранили или удалили.
class SaltLickEditScreen extends StatefulWidget {
  const SaltLickEditScreen({super.key, this.existing, required this.lat, required this.lon});

  final SaltLick? existing;
  final double lat;
  final double lon;

  @override
  State<SaltLickEditScreen> createState() => _SaltLickEditScreenState();
}

class _SaltLickEditScreenState extends State<SaltLickEditScreen> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late final _lat = TextEditingController(text: fmtCoord(widget.existing?.lat ?? widget.lat));
  late final _lon = TextEditingController(text: fmtCoord(widget.existing?.lon ?? widget.lon));
  String? _error;

  Future<void> _save() async {
    final name = _name.text.trim();
    final lat = parseCoord(_lat.text);
    final lon = parseCoord(_lon.text);
    if (name.isEmpty) return setState(() => _error = 'Введите название');
    if (lat == null || lat < -90 || lat > 90 || lon == null || lon < -180 || lon > 180) {
      return setState(() => _error = 'Проверьте координаты');
    }
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final repo = SaltLickRepository(await AppDatabase.open());
    final ex = widget.existing;
    if (ex == null) {
      await repo.add(SaltLick(name: name, note: note, lat: lat, lon: lon));
    } else {
      await repo.update(SaltLick(id: ex.id, name: name, note: note, lat: lat, lon: lon));
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (ex?.id == null) return;
    if (!await confirmDelete(context, ex!.name)) return;
    await SaltLickRepository(await AppDatabase.open()).delete(ex.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'Новый солонец' : 'Солонец')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('sl-name'),
            controller: _name,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(labelText: 'Название (подпись на карте)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('sl-note'),
            controller: _note,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Заметка (необязательно)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: _lat, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Широта', border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _lon, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Долгота', border: OutlineInputBorder()))),
          ]),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16))),
          const SizedBox(height: 12),
          BigButton(icon: Icons.save, label: 'Сохранить', onPressed: _save),
          if (!isNew) BigButton(icon: Icons.delete, label: 'Удалить', onPressed: _delete, danger: true),
        ],
      ),
    );
  }
}
