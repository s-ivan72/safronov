import 'package:material_ui/material_ui.dart';

import '../features/contacts/contacts_screen.dart';
import '../features/coverage/coverage_screen.dart';
import '../features/crossings/crossings_screen.dart';
import '../features/fishing/fishing_screen.dart';
import '../features/fishing/my_places_screen.dart';
import '../features/ice_water/ice_water_screen.dart';
import '../features/im_ok/im_ok_screen.dart';
import '../features/map/map_screen.dart';
import '../features/packs/region_manager_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/salt_licks/salt_licks_screen.dart';
import '../features/track/track_screen.dart';
import '../features/wind/wind_screen.dart';
import '../core/diag/diag.dart';
import 'regions.dart';

/// Главный экран: выбор региона и список функций (десять фишек из плана).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Region _region = kRegions.first;

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final items = <_Item>[
      _Item(
        'Карта и границы охотугодий',
        'Офлайн-карта региона, солонцы и рыбалка на карте',
        () {
          if (Diag.safeMode) {
            _open(_SafeModeStub(title: _region.nameRu));
          } else {
            Diag.stage('открытие карты (MapLibre)');
            _open(MapScreen(region: _region));
          }
        },
      ),
      _Item(
        'Регионы и пакеты',
        'Скачать подробную карту и маршруты региона (нужен интернет один раз)',
        () => _open(const RegionManagerScreen()),
      ),
      _Item(
        'Лёд и уровень воды',
        'Фишка 10 (рабочий минимум)',
        () => _open(IceWaterScreen(region: _region)),
      ),
      _Item(
        'Переправы',
        'Паромы и ледовые переправы: кто отвечает, источники, отметки «открыта/закрыта»',
        () => _open(CrossingsScreen(region: _region)),
      ),
      _Item(
        'Сотовая связь и путь к зоне',
        'Фишка 2 (заглушка)',
        () => _open(const CoverageScreen()),
      ),
      _Item(
        'Солонцы',
        'Точки на карте, подписи, список (работает офлайн)',
        () => _open(SaltLicksScreen(region: _region)),
      ),
      _Item(
        'Рыбалка по сезонам',
        'Места, рыба, фильтр по сезону (работает офлайн)',
        () => _open(FishingScreen(region: _region)),
      ),
      _Item(
        'Мои места',
        'Избранные места рыбалки ★, маршрут, резервная копия',
        () => _open(MyPlacesScreen(region: _region)),
      ),
      _Item(
        'Контакты охотхозяйств',
        'Фишка 5 (заглушка)',
        () => _open(const ContactsScreen()),
      ),
      _Item(
        '«Я в порядке»',
        'Фишка 6 (заглушка, SMS через намерение)',
        () => _open(const ImOkScreen()),
      ),
      _Item(
        'Сезоны и квоты',
        'Фишка 7 (заглушка)',
        () => _open(const RemindersScreen()),
      ),
      _Item(
        'Ветер по маршруту',
        'Фишка 8 (заглушка)',
        () => _open(const WindScreen()),
      ),
      _Item(
        'Трек и определитель звонков',
        'Фишка 9 (заглушка)',
        () => _open(const TrackScreen()),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Мой Навигатор')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: DropdownButton<Region>(
              value: _region,
              isExpanded: true,
              items: [
                for (final r in kRegions)
                  DropdownMenuItem(value: r, child: Text(r.nameRu)),
              ],
              onChanged: (r) => setState(() => _region = r ?? _region),
            ),
          ),
          SwitchListTile(
            title: const Text('Безопасный режим (без карты)'),
            subtitle: const Text(
              'Включите, если карта роняет приложение: пункт «Карта» не запустит MapLibre',
            ),
            value: Diag.safeMode,
            onChanged: (v) => setState(() => Diag.setSafeMode(v)),
          ),
          for (final i in items)
            ListTile(
              title: Text(i.title),
              subtitle: Text(i.subtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: i.onTap,
            ),
        ],
      ),
    );
  }
}

class _Item {
  _Item(this.title, this.subtitle, this.onTap);
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class _SafeModeStub extends StatelessWidget {
  const _SafeModeStub({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Безопасный режим: карта отключена.\nВыключите переключатель на главном экране, чтобы открыть карту.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
