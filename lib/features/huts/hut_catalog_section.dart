import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/db/app_database.dart';
import 'hut_catalog.dart';

/// Блок каталога на карточке избушки: последний отчёт, счётчики, фото, кнопки «Состояние», «Отзыв», «Фото».
/// Всё хранится в телефоне; на сервер уйдёт через HutSyncQueue, когда подключим Supabase.
class HutCatalogSection extends StatefulWidget {
  const HutCatalogSection({super.key, required this.hutKey});
  final String hutKey;

  @override
  State<HutCatalogSection> createState() => _HutCatalogSectionState();
}

class _HutCatalogSectionState extends State<HutCatalogSection> {
  HutCatalogRepository? _repo;
  HutSummary? _s;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = _repo ??= HutCatalogRepository((await AppDatabase.open()).db);
    final s = await repo.summary(widget.hutKey);
    if (mounted) setState(() => _s = s);
  }

  Future<void> _report() async {
    var cond = HutCondition.ok;
    var day = DateTime.now();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Состояние избушки'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final c in HutCondition.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(c == cond ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: _color(c)),
                    title: Text(c.labelRu),
                    onTap: () => setLocal(() => cond = c),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text('Когда видели: ${dmy(day)}'),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: day,
                      firstDate: DateTime(DateTime.now().year - 3),
                      lastDate: DateTime.now(),
                      helpText: 'Когда видели избушку',
                    );
                    if (d != null) setLocal(() => day = d);
                  },
                ),
                TextField(controller: note, maxLines: 2, decoration: const InputDecoration(labelText: 'Подробности (необязательно)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _repo!.addReport(HutReport(
      hutKey: widget.hutKey,
      condition: cond,
      observedOn: day,
      createdAt: DateTime.now(),
      note: note.text.trim().isEmpty ? null : note.text.trim(),
    ));
    await _load();
  }

  Future<void> _review() async {
    final t = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Отзыв'),
        content: TextField(controller: t, maxLines: 5, autofocus: true, decoration: const InputDecoration(hintText: 'Печка, нары, дрова, вода, подъезд…')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
        ],
      ),
    );
    if (ok != true || t.text.trim().isEmpty) return;
    await _repo!.addReview(HutReview(hutKey: widget.hutKey, text: t.text.trim(), createdAt: DateTime.now()));
    await _load();
  }

  Future<void> _photo() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Снять камерой'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library), title: const Text('Выбрать из галереи'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        ]),
      ),
    );
    if (src == null) return;
    try {
      // Сжатие на стороне image_picker: до 1600 px по большей стороне, JPEG качество 70.
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, maxHeight: 1600, imageQuality: 70);
      if (x == null) return;
      final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'hut_photos'));
      await dir.create(recursive: true);
      final dst = p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}.jpg');
      await File(x.path).copy(dst);
      final bytes = await File(dst).length();
      await _repo!.addPhoto(HutPhoto(hutKey: widget.hutKey, path: dst, bytes: bytes, takenAt: DateTime.now()));
      setState(() => _error = null);
      await _load();
    } catch (e) {
      setState(() => _error = 'Фото: $e');
    }
  }

  static Color _color(HutCondition c) => switch (c) {
        HutCondition.ok => const Color(0xFF2E7D32),
        HutCondition.damaged => const Color(0xFFEF6C00),
        HutCondition.looted => const Color(0xFFC62828),
      };

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
    final last = s.latest;
    final pending = 'хранится в телефоне, ждёт отправки на сервер';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Row(children: [
          Icon(Icons.fact_check, color: last == null ? Colors.grey : _color(last.condition)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              last == null ? 'Отчётов о состоянии нет' : 'Состояние: ${last.summaryRu}${last.fromOthers ? ', другой пользователь' : ''}',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: last == null ? null : _color(last.condition)),
            ),
          ),
        ]),
        if (last?.note != null) Text(last!.note!),
        Text('Отчётов: ${s.reports} · отзывов: ${s.reviews} · фото: ${s.photos}', style: Theme.of(context).textTheme.bodySmall),
        if (s.latestReview != null) Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('«${s.latestReview!.text}»', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontStyle: FontStyle.italic)),
        ),
        if (s.photoList.isNotEmpty)
          SizedBox(
            height: 84,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final ph in s.photoList)
                Padding(
                  padding: const EdgeInsets.only(right: 6, top: 6),
                  child: GestureDetector(
                    onTap: () => showDialog<void>(context: context, builder: (_) => Dialog(child: Image.file(File(ph.path)))),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(File(ph.path), width: 78, height: 78, fit: BoxFit.cover, cacheWidth: 160,
                          errorBuilder: (_, _, _) => const SizedBox(width: 78, height: 78, child: Icon(Icons.broken_image))),
                    ),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          OutlinedButton.icon(onPressed: _report, icon: const Icon(Icons.fact_check), label: const Text('Состояние')),
          OutlinedButton.icon(onPressed: _review, icon: const Icon(Icons.rate_review), label: const Text('Отзыв')),
          OutlinedButton.icon(onPressed: _photo, icon: const Icon(Icons.add_a_photo), label: const Text('Фото')),
        ]),
        Text('Записи: $pending', style: Theme.of(context).textTheme.bodySmall),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
      ],
    );
  }
}
