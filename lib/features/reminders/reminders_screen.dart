import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Сезоны и квоты',
      todo: [
        'Даты сезонов и квот из официальных актов с источником (таблица reminders)',
        'Локальные уведомления без сети',
      ],
    );
  }
}
