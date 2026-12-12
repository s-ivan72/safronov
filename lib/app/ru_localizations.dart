import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart';

/// Русские строки для виджетов material_ui (календарь выбора даты, кнопки диалогов, подсказки).
///
/// Почему не flutter_localizations: приложение собрано на пакете material_ui, у него свой тип
/// MaterialLocalizations, а GlobalMaterialLocalizations из flutter_localizations реализует тип из
/// flutter/material.dart и сюда не подходит. Поэтому переводим сами то, что видит пользователь.
class RuMaterialLocalizations extends DefaultMaterialLocalizations {
  const RuMaterialLocalizations();

  static const LocalizationsDelegate<MaterialLocalizations> delegate = _RuDelegate();
  static const LocalizationsDelegate<cu.CupertinoLocalizations> cupertinoDelegate = _RuCupertinoDelegate();
  static const List<Locale> supportedLocales = [Locale('ru'), Locale('en')];

  static const _months = ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'];
  static const _monthsNom = ['январь', 'февраль', 'март', 'апрель', 'май', 'июнь', 'июль', 'август', 'сентябрь', 'октябрь', 'ноябрь', 'декабрь'];
  static const _monthsShort = ['янв.', 'февр.', 'мар.', 'апр.', 'мая', 'июн.', 'июл.', 'авг.', 'сент.', 'окт.', 'нояб.', 'дек.'];
  static const _weekdays = ['понедельник', 'вторник', 'среда', 'четверг', 'пятница', 'суббота', 'воскресенье'];
  static const _weekdaysShort = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'];

  static String _pad(int n) => n.toString().padLeft(2, '0');

  @override
  String formatCompactDate(DateTime date) => '${_pad(date.day)}.${_pad(date.month)}.${date.year}';
  @override
  String formatShortDate(DateTime date) => '${date.day} ${_monthsShort[date.month - 1]} ${date.year} г.';
  @override
  String formatMediumDate(DateTime date) => '${_weekdaysShort[date.weekday - 1]}, ${date.day} ${_monthsShort[date.month - 1]}';
  @override
  String formatFullDate(DateTime date) => '${_weekdays[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]} ${date.year} г.';
  @override
  String formatMonthYear(DateTime date) => '${_monthsNom[date.month - 1]} ${date.year}';
  @override
  String formatShortMonthDay(DateTime date) => '${date.day} ${_monthsShort[date.month - 1]}';

  @override
  DateTime? parseCompactDate(String? inputString) {
    final m = RegExp(r'^\s*(\d{1,2})\.(\d{1,2})\.(\d{4})\s*$').firstMatch(inputString ?? '');
    if (m == null) return null;
    final day = int.parse(m[1]!), month = int.parse(m[2]!), year = int.parse(m[3]!);
    if (month < 1 || month > 12 || day < 1) return null;
    final d = DateTime(year, month, day);
    return d.month == month ? d : null;
  }

  @override
  List<String> get narrowWeekdays => const ['В', 'П', 'В', 'С', 'Ч', 'П', 'С'];
  @override
  int get firstDayOfWeekIndex => 1;
  @override
  String get dateSeparator => '.';
  @override
  String get dateHelpText => 'дд.мм.гггг';
  @override
  String get selectYearSemanticsLabel => 'Выбрать год';
  @override
  String get unspecifiedDate => 'Дата';
  @override
  String get dateInputLabel => 'Введите дату';
  @override
  String get invalidDateFormatLabel => 'Неверный формат.';
  @override
  String get dateOutOfRangeLabel => 'Вне допустимого диапазона.';
  @override
  String get saveButtonLabel => 'Сохранить';
  @override
  String get datePickerHelpText => 'Выберите дату';
  @override
  String get calendarModeButtonLabel => 'Календарь';
  @override
  String get inputDateModeButtonLabel => 'Ввести вручную';
  @override
  String get cancelButtonLabel => 'Отмена';
  @override
  String get okButtonLabel => 'ОК';
  @override
  String get closeButtonLabel => 'Закрыть';
  @override
  String get continueButtonLabel => 'Продолжить';
  @override
  String get backButtonTooltip => 'Назад';
  @override
  String get closeButtonTooltip => 'Закрыть';
  @override
  String get deleteButtonTooltip => 'Удалить';
  @override
  String get nextMonthTooltip => 'Следующий месяц';
  @override
  String get previousMonthTooltip => 'Предыдущий месяц';
  @override
  String get currentDateLabel => 'Сегодня';
  @override
  String get selectedDateLabel => 'Выбрано';
  @override
  String get copyButtonLabel => 'Копировать';
  @override
  String get cutButtonLabel => 'Вырезать';
  @override
  String get pasteButtonLabel => 'Вставить';
  @override
  String get selectAllButtonLabel => 'Выбрать все';
  @override
  String get shareButtonLabel => 'Поделиться';
  @override
  String get searchFieldLabel => 'Поиск';
  @override
  String get modalBarrierDismissLabel => 'Закрыть';
  @override
  String get bottomSheetLabel => 'Нижняя панель';
  @override
  String get dialogLabel => 'Диалог';
  @override
  String get alertDialogLabel => 'Предупреждение';
  @override
  TimeOfDayFormat timeOfDayFormat({bool alwaysUse24HourFormat = false}) => TimeOfDayFormat.HH_colon_mm;
}

class _RuDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _RuDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ru';
  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture<MaterialLocalizations>(const RuMaterialLocalizations());
  @override
  bool shouldReload(_RuDelegate old) => false;
}

/// Для кириллицы своих строк Cupertino нет: отдаём английские по умолчанию, чтобы виджеты не падали.
class _RuCupertinoDelegate extends LocalizationsDelegate<cu.CupertinoLocalizations> {
  const _RuCupertinoDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ru';
  @override
  Future<cu.CupertinoLocalizations> load(Locale locale) => cu.DefaultCupertinoLocalizations.load(locale);
  @override
  bool shouldReload(_RuCupertinoDelegate old) => false;
}
