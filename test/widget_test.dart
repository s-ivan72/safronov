import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moj_navigator/core/geo/seasons.dart';
import 'package:moj_navigator/features/fishing/fishing_edit_screen.dart';
import 'package:moj_navigator/features/salt_licks/salt_lick_edit_screen.dart';

void main() {
  testWidgets('Солонец: без названия не сохраняется, подсказка на экране', (t) async {
    await t.pumpWidget(const MaterialApp(home: SaltLickEditScreen(lat: 53.4, lon: 90.1)));
    expect(find.text('Новый солонец'), findsOneWidget);
    expect(find.text('53.40000'), findsOneWidget);
    await t.tap(find.text('Сохранить'));
    await t.pump();
    expect(find.text('Введите название'), findsOneWidget);
    expect(find.text('Удалить'), findsNothing);
  });

  testWidgets('Рыбалка: список рыб и сезонов, выбор сезона', (t) async {
    await t.pumpWidget(const MaterialApp(home: FishingEditScreen(lat: 53.4, lon: 90.1)));
    for (final f in ['хариус', 'таймень', 'сорога']) {
      expect(find.text(f), findsOneWidget);
    }
    for (final s in Season.values) {
      expect(find.text(s.titleRu), findsOneWidget);
    }
    final chip = find.byKey(const Key('season-winter'));
    await t.ensureVisible(chip);
    await t.tap(chip);
    await t.pump();
    expect(t.widget<FilterChip>(chip).selected, isTrue);
  });
}
