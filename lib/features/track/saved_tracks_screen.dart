import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/diag/diag.dart';
import '../../core/geo/track_math.dart';
import 'track_repository.dart';

/// Что выбрал пользователь на экране «Сохранённые треки».
enum TrackAction { show, goBack }

class TrackChoice {
  const TrackChoice(this.action, this.track);
  final TrackAction action;
  final TrackInfo track;
}

String _dateRu(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
}

/// Экспорт трека в файл GPX и меню «Поделиться». Возвращает текст ошибки или null.
Future<String?> exportTrackGpx(TrackRepository repo, TrackInfo t) async {
  try {
    final pts = await repo.points(t.id);
    final gpx = gpxFromTrack(t.name, [for (final p in pts) GpxPoint(p.lat, p.lon, ele: p.ele, time: p.time)]);
    final dir = await getTemporaryDirectory();
    final safe = t.name.replaceAll(RegExp(r'[^0-9A-Za-zА-Яа-яЁё._-]+'), '_');
    final f = File('${dir.path}/$safe.gpx');
    await f.writeAsString(gpx);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: 'application/gpx+xml', name: '$safe.gpx')],
      subject: t.name,
    ));
    return null;
  } catch (e, st) {
    Diag.record('Экспорт трека GPX', e, st);
    return '$e';
  }
}

/// Список сохранённых треков: показать на карте, вернуться по треку, выгрузить GPX, удалить.
class SavedTracksScreen extends StatefulWidget {
  const SavedTracksScreen({super.key, required this.repo});
  final TrackRepository repo;

  @override
  State<SavedTracksScreen> createState() => _SavedTracksScreenState();
}

class _SavedTracksScreenState extends State<SavedTracksScreen> {
  List<TrackInfo>? _tracks;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final t = await widget.repo.all();
      if (mounted) setState(() => _tracks = t);
    } catch (e, st) {
      Diag.record('Список треков', e, st);
      if (mounted) setState(() => _tracks = const []);
    }
  }

  Future<void> _open(TrackInfo t) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18)),
              subtitle: Text('${distanceTextRu(t.distanceM)}, точек: ${t.pointsCount}${t.interrupted ? ', запись прервана' : ''}'),
            ),
            ListTile(
              leading: const Icon(Icons.timeline),
              title: const Text('Показать на карте'),
              onTap: () => Navigator.pop(ctx, 'show'),
            ),
            ListTile(
              leading: const Icon(Icons.u_turn_left),
              title: const Text('Вернуться по треку'),
              subtitle: const Text('Линия в обратную сторону и сколько осталось'),
              onTap: () => Navigator.pop(ctx, 'back'),
            ),
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('Выгрузить в GPX'),
              onTap: () => Navigator.pop(ctx, 'gpx'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Color(0xFFC62828)),
              title: const Text('Удалить'),
              onTap: () => Navigator.pop(ctx, 'del'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'show':
        Navigator.pop(context, TrackChoice(TrackAction.show, t));
      case 'back':
        Navigator.pop(context, TrackChoice(TrackAction.goBack, t));
      case 'gpx':
        final err = await exportTrackGpx(widget.repo, t);
        if (err != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось выгрузить GPX: $err')));
        }
      case 'del':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Удалить трек?'),
            content: Text(t.name),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Удалить')),
            ],
          ),
        );
        if (ok == true) {
          try {
            await widget.repo.delete(t.id);
          } catch (e, st) {
            Diag.record('Удаление трека', e, st);
          }
          await _load();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracks = _tracks;
    return Scaffold(
      appBar: AppBar(title: const Text('Сохранённые треки')),
      body: tracks == null
          ? const Center(child: CircularProgressIndicator())
          : tracks.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Треков пока нет. Нажмите «Трек» на карте и «Начать запись».',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 17)),
                  ),
                )
              : ListView.separated(
                  itemCount: tracks.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final t = tracks[i];
                    return ListTile(
                      leading: Icon(t.interrupted ? Icons.warning_amber : Icons.timeline),
                      title: Text(t.name, style: const TextStyle(fontSize: 17)),
                      subtitle: Text('${_dateRu(t.startedAt)} · ${distanceTextRu(t.distanceM)} · точек ${t.pointsCount}'
                          '${t.interrupted ? ' · запись прервана' : ''}'),
                      onTap: () => _open(t),
                    );
                  },
                ),
    );
  }
}
