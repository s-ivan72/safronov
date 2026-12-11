import 'package:material_ui/material_ui.dart';

/// Крупная кнопка на всю ширину (удобно пальцем и в перчатках).
class BigButton extends StatelessWidget {
  const BigButton({super.key, required this.icon, required this.label, required this.onPressed, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      textStyle: const TextStyle(fontSize: 18),
      backgroundColor: danger ? Theme.of(context).colorScheme.error : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: FilledButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label), style: style),
    );
  }
}

/// Поля широты и долготы. Возвращает null, если число не разобрано.
double? parseCoord(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

String fmtCoord(double v) => v.toStringAsFixed(5);

Future<bool> confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Удалить?'),
      content: Text('Удалить «$what»? Отменить будет нельзя.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Удалить')),
      ],
    ),
  );
  return ok ?? false;
}

void toast(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
}
