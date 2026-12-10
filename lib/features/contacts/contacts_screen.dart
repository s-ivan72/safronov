import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class ContactsScreen extends StatelessWidget {
  const ContactsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: 'Контакты охотхозяйств',
      todo: [
        'Показ контактов у охотхозяйства и у солонца (таблица contacts)',
        'Для частных лиц хранить согласие (152-ФЗ): consent_at',
        'Звонок через намерение tel:',
      ],
    );
  }
}
