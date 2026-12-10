import 'package:url_launcher/url_launcher.dart';

/// «Я в порядке»: открывает приложение SMS с готовым текстом.
/// Разрешение SEND_SMS НЕ используется: Google Play ограничивает его. Пользователь сам нажимает «Отправить».
class ImOkService {
  Future<bool> compose({required String phone, required String text}) {
    final uri = Uri(
      scheme: 'sms',
      path: phone,
      queryParameters: {'body': text},
    );
    return launchUrl(uri);
  }
}
