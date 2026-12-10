import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class SaltLicksScreen extends StatelessWidget {
  const SaltLicksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Солонцы',
      todo: [
        'Добавление солонца пользователем (таблица salt_licks)',
        'Привязка к охотхозяйству и его контактам',
        'Показ на карте и поиск по названию (FTS5)',
      ],
    );
  }
}
