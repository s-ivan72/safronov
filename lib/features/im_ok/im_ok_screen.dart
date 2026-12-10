import 'package:material_ui/material_ui.dart';

import '../../app/stub_screen.dart';

/// Заглушка. См. TODO ниже и docs в README.
class ImOkScreen extends StatelessWidget {
  const ImOkScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const StubScreen(
      title: '«Я в порядке»',
      todo: [
        'Выбор получателей и текст сообщения',
        'Отправка через намерение sms: (разрешение SEND_SMS не используется, ограничение Google Play)',
        'Повтор отправки при появлении связи',
      ],
    );
  }
}
