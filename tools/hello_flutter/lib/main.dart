import 'package:material_ui/material_ui.dart';

/// Минимальная проверка: запускается ли Flutter вообще на этом устройстве (BlueStacks).
void main() => runApp(const HelloApp());

class HelloApp extends StatefulWidget {
  const HelloApp({super.key});

  @override
  State<HelloApp> createState() => _HelloAppState();
}

class _HelloAppState extends State<HelloApp> {
  int _n = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(title: const Text('Тест Flutter')),
        body: Center(
          child: Text(
            'Flutter работает!\nНажатий: $_n',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24),
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => setState(() => _n++),
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}
