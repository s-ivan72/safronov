import 'package:material_ui/material_ui.dart';

import 'home_screen.dart';
import 'ru_localizations.dart';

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
      // Русский: календари и диалоги (свои строки, см. ru_localizations.dart).
      locale: const Locale('ru'),
      supportedLocales: RuMaterialLocalizations.supportedLocales,
      localizationsDelegates: const [
        RuMaterialLocalizations.delegate,
        RuMaterialLocalizations.cupertinoDelegate,
      ],
      home: const HomeScreen(),
    );
  }
}
