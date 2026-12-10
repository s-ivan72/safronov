import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class FishingScreen extends StatelessWidget {
  const FishingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Рыбалка по сезонам',
      todo: [
        'Места из официальных перечней Росрыболовства (в OSM их почти нет)',
        'Фильтр по месяцам (season_months) и правилам',
        'Отметки пользователя с пометкой user_added',
      ],
    );
  }
}
