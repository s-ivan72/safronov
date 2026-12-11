import 'package:material_ui/material_ui.dart';

import '../../core/geo/seasons.dart';
import 'fishing_spot.dart';

/// Окно фильтра мест рыбалки: «только текущий сезон» и выбор рыб.
Future<FishingFilter?> showFishingFilter(BuildContext context, FishingFilter current) {
  var f = current;
  return showModalBottomSheet<FishingFilter>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Только текущий сезон (${Season.ofDate(DateTime.now()).titleRu.toLowerCase()})',
                  style: const TextStyle(fontSize: 18),
                ),
                value: f.onlyCurrentSeason,
                onChanged: (v) => setLocal(() => f = f.copyWith(onlyCurrentSeason: v)),
              ),
              const Text('Рыба (ничего не выбрано: любая)', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final fish in kFishSpecies)
                  FilterChip(
                    label: Text(fish, style: const TextStyle(fontSize: 16)),
                    selected: f.fish.contains(fish),
                    onSelected: (v) => setLocal(() {
                      final s = {...f.fish};
                      v ? s.add(fish) : s.remove(fish);
                      f = f.copyWith(fish: s);
                    }),
                  ),
              ]),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => Navigator.pop(ctx, f),
                child: const Text('Применить', style: TextStyle(fontSize: 18)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
