import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class WindScreen extends StatelessWidget {
  const WindScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Ветер по маршруту',
      todo: [
        'Офлайн-прогноз ветра вдоль маршрута: источник данных не выбран (Open-Meteo бесплатен только для некоммерческого использования)',
        'Кэш прогноза и отметка времени загрузки',
      ],
    );
  }
}
