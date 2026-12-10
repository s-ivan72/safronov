import 'package:material_ui/material_ui.dart';

import 'home_screen.dart';

class MojNavigatorApp extends StatelessWidget {
  const MojNavigatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Мой Навигатор',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B3F)),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
