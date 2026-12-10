import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class CoverageScreen extends StatelessWidget {
  const CoverageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Сотовая связь',
      todo: [
        'Слой зон покрытия МТС, МегаФон, Билайн, Tele2 (таблица coverage_zones)',
        'Маршрут до ближайшей зоны через Valhalla',
        'Дата актуальности данных рядом с каждым оператором',
        'Краудсорсинг: отметки пользователей с флагом crowd',
      ],
    );
  }
}
