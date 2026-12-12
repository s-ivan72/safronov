/// Почему маршрут по дорогам не построился (подпись под прямой линией на карте).
///
/// Чистая логика без Flutter: разбирает текст ошибки движка Valhalla, чтобы её можно было
/// проверить тестами (test/route_failure_test.dart).
enum RouteFailure {
  /// Нет tar-файла маршрутов на устройстве.
  noPack('пакет маршрутов не скачан'),

  /// Valhalla: «Path distance exceeds the max distance limit» (коды 150–158).
  tooFar('слишком далеко для пешего маршрута'),

  /// Точка за пределами скачанного пакета (другой регион или вне всех пяти регионов).
  outsidePack('точка в другом регионе / вне пакета'),

  /// Точка внутри пакета, но дорог и троп рядом нет или они не связаны.
  noRoads('нет дорог и троп рядом'),

  /// Движок не запустился (нет нативной библиотеки, повреждён файл, мало памяти).
  engineFailed('движок маршрутов не запустился'),

  /// Любая другая ошибка движка: текст в журнале.
  other('ошибка движка маршрутов (подробности в журнале)');

  const RouteFailure(this.textRu);
  final String textRu;
}

/// Код ошибки Valhalla из текста вида «ValhallaError(code=171, No suitable edges near location)».
int? valhallaErrorCode(String error) {
  final m = RegExp(r'code=(\d+)').firstMatch(error) ?? RegExp(r'"error_code"\s*:\s*(\d+)').firstMatch(error);
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Причина неудачи по тексту ошибки.
///
/// [duringInit]: ошибка случилась при запуске движка (init), а не при построении маршрута.
/// [fromInPack]/[toInPack]: попадают ли старт и цель в область скачанного пакета маршрутов.
RouteFailure classifyRouteError(
  String error, {
  bool duringInit = false,
  bool fromInPack = true,
  bool toInPack = true,
}) {
  if (duringInit) return RouteFailure.engineFailed;
  final e = error.toLowerCase();
  if (e.contains('unsatisfiedlinkerror') ||
      e.contains('not initialised') ||
      e.contains('missingpluginexception') ||
      e.contains('outofmemoryerror')) {
    return RouteFailure.engineFailed;
  }
  final code = valhallaErrorCode(error);
  if ((code != null && code >= 150 && code <= 158) || e.contains('exceeds the max distance')) {
    return RouteFailure.tooFar;
  }
  final noPath = code == 170 ||
      code == 171 ||
      code == 442 ||
      code == 443 ||
      e.contains('no suitable edges') ||
      e.contains('no path could be found') ||
      e.contains('unconnected regions');
  if (noPath) return (fromInPack && toInPack) ? RouteFailure.noRoads : RouteFailure.outsidePack;
  if (!fromInPack || !toInPack) return RouteFailure.outsidePack;
  return RouteFailure.other;
}

/// Сообщение о закрытой переправе из текста ошибки маршрута, без обёртки движка.
/// Пример: «Exception: Объезда закрытой переправы нет (Паром: закрыта с 12.12.2026): {"error": "No path..."}»
/// -> «Объезда закрытой переправы нет (Паром: закрыта с 12.12.2026)». null, если закрытая переправа ни при чём.
String? closedCrossingReason(String error) {
  var best = -1;
  for (final marker in const ['Объезда закрытой переправы нет', 'Маршрут идёт только через закрытую переправу']) {
    final k = error.indexOf(marker);
    if (k >= 0 && (best < 0 || k < best)) best = k;
  }
  if (best < 0) return null;
  var s = error.substring(best).trim();
  // Хвост с ошибкой движка Valhalla («: Exception...», «: {"error"...») не показываем.
  for (final tail in const [': Exception', ': {"', ': ValhallaError']) {
    final t = s.indexOf(tail);
    if (t > 0) s = s.substring(0, t);
  }
  s = s.trim();
  if (s.endsWith('.')) s = s.substring(0, s.length - 1).trimRight();
  return s;
}
