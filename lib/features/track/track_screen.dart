import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class TrackScreen extends StatelessWidget {
  const TrackScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Трек и определитель звонков',
      todo: [
        'Запись трека только во время активного маршрута (tracks, track_points)',
        'Экспорт GPX',
        'Определитель звонков: способ реализации не выбран (требует проверки)',
      ],
    );
  }
}
