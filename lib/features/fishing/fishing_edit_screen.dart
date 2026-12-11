import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/geo/seasons.dart';
import '../../core/ui/common.dart';
import 'fishing_repository.dart';
import 'fishing_spot.dart';

/// Добавление или правка места рыбалки. Возвращает true, если сохранили или удалили.
class FishingEditScreen extends StatefulWidget {
  const FishingEditScreen({super.key, this.existing, required this.lat, required this.lon});

  final FishingSpot? existing;
  final double lat;
  final double lon;

  @override
  State<FishingEditScreen> createState() => _FishingEditScreenState();
}

class _FishingEditScreenState extends State<FishingEditScreen> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late final _lat = TextEditingController(text: fmtCoord(widget.existing?.lat ?? widget.lat));
  late final _lon = TextEditingController(text: fmtCoord(widget.existing?.lon ?? widget.lon));
  late final Set<String> _fish = {...?widget.existing?.species};
  late final Set<Season> _seasons = {...?widget.existing?.seasons};
  late final _river = TextEditingController(text: widget.existing?.waterBody ?? '');
  late bool _favorite = widget.existing?.favorite ?? false;
  String? _error;

  Future<void> _save() async {
    final name = _name.text.trim();
    final lat = parseCoord(_lat.text);
    final lon = parseCoord(_lon.text);
    if (name.isEmpty) return setState(() => _error = 'Введите название');
    if (lat == null || lat < -90 || lat > 90 || lon == null || lon < -180 || lon > 180) {
      return setState(() => _error = 'Проверьте координаты');
    }
    final spot = FishingSpot(
      id: widget.existing?.id,
      name: name,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      lat: lat,
      lon: lon,
      species: kFishSpecies.where(_fish.contains).toList()
        ..addAll(_fish.where((f) => !kFishSpecies.contains(f))),
      seasons: _seasons,
      waterBody: _river.text.trim().isEmpty ? null : _river.text.trim(),
      favorite: _favorite,
    );
    final repo = FishingRepository(await AppDatabase.open());
    if (spot.id == null) {
      await repo.add(spot);
    } else {
      await repo.update(spot);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (ex?.id == null) return;
    if (!await confirmDelete(context, ex!.name)) return;
    await FishingRepository(await AppDatabase.open()).delete(ex.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    const h = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? 'Новое место рыбалки' : 'Место рыбалки'),
        actions: [
          IconButton(
            key: const Key('fs-fav'),
            tooltip: _favorite ? 'Убрать из «Моих мест»' : 'В «Мои места»',
            iconSize: 32,
            icon: Icon(_favorite ? Icons.star : Icons.star_border,
                color: _favorite ? const Color(0xFFFFA000) : null),
            onPressed: () => setState(() => _favorite = !_favorite),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('fs-name'),
            controller: _name,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(labelText: 'Название (подпись на карте)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('fs-river'),
            controller: _river,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(labelText: 'Река / водоём', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          const Text('Рыба', style: h),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final f in kFishSpecies)
              FilterChip(
                label: Text(f, style: const TextStyle(fontSize: 16)),
                selected: _fish.contains(f),
                onSelected: (v) => setState(() => v ? _fish.add(f) : _fish.remove(f)),
              ),
          ]),
          const SizedBox(height: 16),
          const Text('Время года (ничего не выбрано: круглый год)', style: h),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            for (final s in Season.values)
              FilterChip(
                key: Key('season-${s.code}'),
                label: Text(s.titleRu, style: const TextStyle(fontSize: 16)),
                selected: _seasons.contains(s),
                onSelected: (v) => setState(() => v ? _seasons.add(s) : _seasons.remove(s)),
              ),
          ]),
          const SizedBox(height: 16),
          TextField(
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
