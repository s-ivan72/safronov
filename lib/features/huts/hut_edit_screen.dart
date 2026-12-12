import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/ui/common.dart';
import 'hut_catalog.dart' show userHutKey;
import 'hut_catalog_section.dart';
import 'user_hut.dart';

/// «Добавить избушку»: название, заметка, координаты (точка на карте или GPS).
/// Хранится только в телефоне со статусом «ждёт отправки» (сервер будет в v0.3.0).
class HutEditScreen extends StatefulWidget {
  const HutEditScreen({super.key, this.existing, required this.lat, required this.lon});
  final UserHut? existing;
  final double lat;
  final double lon;

  @override
  State<HutEditScreen> createState() => _HutEditScreenState();
}

class _HutEditScreenState extends State<HutEditScreen> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late final _lat = TextEditingController(text: fmtCoord(widget.existing?.lat ?? widget.lat));
  late final _lon = TextEditingController(text: fmtCoord(widget.existing?.lon ?? widget.lon));
  String? _error;

  Future<void> _gps() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 20)),
      );
      setState(() {
        _lat.text = fmtCoord(pos.latitude);
        _lon.text = fmtCoord(pos.longitude);
      });
    } catch (e) {
      setState(() => _error = 'GPS: $e');
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final lat = parseCoord(_lat.text), lon = parseCoord(_lon.text);
    if (name.isEmpty) return setState(() => _error = 'Введите название');
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      return setState(() => _error = 'Проверьте координаты');
    }
    final repo = UserHutRepository(await AppDatabase.open());
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final h = UserHut(id: widget.existing?.id, name: name, note: note, lat: lat, lon: lon);
    if (h.id == null) {
      await repo.add(h);
    } else {
      await repo.update(h);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (ex?.id == null) return;
    if (!await confirmDelete(context, ex!.name)) return;
    await UserHutRepository(await AppDatabase.open()).delete(ex.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? 'Добавить избушку' : 'Моя избушка')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('hut-name'),
            controller: _name,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(labelText: 'Название', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: 'Заметка (печка, нары, вода рядом…)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: _lat, decoration: const InputDecoration(labelText: 'Широта', border: OutlineInputBorder()))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _lon, decoration: const InputDecoration(labelText: 'Долгота', border: OutlineInputBorder()))),
          ]),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _gps, icon: const Icon(Icons.my_location), label: const Text('Взять мои координаты (GPS)')),
          const SizedBox(height: 8),
          Text(
            widget.existing == null
                ? 'Хранится только в телефоне. Статус: ждёт отправки (обмен с сервером появится в версии 0.3).'
                : 'Статус: ${widget.existing!.syncStatus == 'pending' ? 'ждёт отправки' : widget.existing!.syncStatus}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_error != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 16)),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Сохранить', style: TextStyle(fontSize: 18))),
          if (widget.existing != null) TextButton(onPressed: _delete, child: const Text('Удалить')),
          if (widget.existing?.id != null) HutCatalogSection(hutKey: userHutKey(widget.existing!.id!)),
        ],
      ),
    );
  }
}
