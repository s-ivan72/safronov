import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Запись трека и сохранённые треки живут на карте (кнопка «Трек» слева). Здесь остаётся только подсказка
/// и заглушка определителя звонков.
class TrackScreen extends StatelessWidget {
  const TrackScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Трек и определитель звонков',
      todo: [
        'Запись трека: откройте карту и нажмите кнопку «Трек» слева. Там же сохранённые треки, возврат по треку и выгрузка в GPX',
        'Определитель звонков: способ реализации не выбран (требует проверки)',
      ],
    );
  }
}
