import 'package:material_ui/material_ui.dart';

/// Заглушка для функций, которые ещё не сделаны. Показывает, что именно должно быть.
class StubScreen extends StatelessWidget {
  const StubScreen({super.key, required this.title, required this.todo});

  final String title;
  final List<String> todo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Пока заглушка. Нужно сделать:'),
          const SizedBox(height: 8),
          for (final t in todo)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text('• $t'),
            ),
        ],
      ),
    );
  }
}
