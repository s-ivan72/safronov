/// Времена года для рыбалки. Зима: декабрь-февраль, весна: март-май, лето: июнь-август, осень: сентябрь-ноябрь.
enum Season {
  winter('winter', 'Зима', [12, 1, 2]),
  spring('spring', 'Весна', [3, 4, 5]),
  summer('summer', 'Лето', [6, 7, 8]),
  autumn('autumn', 'Осень', [9, 10, 11]);

  const Season(this.code, this.titleRu, this.months);

  final String code;
  final String titleRu;
  final List<int> months;

  static Season ofDate(DateTime d) =>
      Season.values.firstWhere((s) => s.months.contains(d.month));

  static Season? byCode(String code) {
    for (final s in Season.values) {
      if (s.code == code) return s;
    }
    return null;
  }
}

/// Распространённые рыбы Хакасии и Енисея (список для выбора).
const List<String> kFishSpecies = [
  'хариус', 'ленок', 'таймень', 'щука', 'окунь', 'налим', 'сиг',
  'пелядь', 'карась', 'лещ', 'судак', 'плотва', 'елец', 'сорога',
];
