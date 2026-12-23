import 'package:material_ui/material_ui.dart';

import '../core/db/app_database.dart';
import '../core/diag/diag.dart';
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
import 'region_picker_screen.dart';
import 'region_prefs.dart';
import 'regions.dart';

/// Главный экран: выбор региона России (с поиском и автоопределением по GPS) и список функций.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.autoDetectOnFirstLaunch = true,
    this.gpsDetector,
  });

  final bool autoDetectOnFirstLaunch;
  final Future<GpsRegionResult> Function()? gpsDetector;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Region _region = kRegions.first;
  Region? _homeRegion;
  bool _detecting = false;
  Region? _detectedPromptRegion;

  @override
  void initState() {
    super.initState();
    _initRegion();
  }

  Future<void> _initRegion() async {
    try {
      final db = await AppDatabase.open();
      final selected = await RegionPrefs.loadSelected(db.db);
      final home = await RegionPrefs.loadHome(db.db);
      final onboarded = await RegionPrefs.isOnboarded(db.db);
      if (!mounted) return;
      setState(() {
        _region = selected;
        _homeRegion = home;
      });
      if (!onboarded && widget.autoDetectOnFirstLaunch) {
        await _runFirstLaunchDetection();
      }
    } catch (e, st) {
      Diag.record('Главный экран (регион)', e, st);
    }
  }

  Future<void> _runFirstLaunchDetection() async {
    setState(() => _detecting = true);
    final res = await (widget.gpsDetector?.call() ?? detectRegionFromGps());
    if (!mounted) return;
    setState(() => _detecting = false);
    if (res.region != null) {
      await _selectRegion(res.region!, markOnboarded: true);
      if (!mounted) return;
      setState(() => _detectedPromptRegion = res.region);
    } else {
      // Геолокация недоступна или отказано — просто запоминаем и предлагаем выбрать вручную.
      try {
        final db = await AppDatabase.open();
        await RegionPrefs.markOnboarded(db.db);
      } catch (_) {}
      if (!mounted) return;
      if (res.permissionDenied) {
        await _pickRegion();
      }
    }
  }

  Future<void> _selectRegion(Region r, {bool markOnboarded = true}) async {
    setState(() {
      _region = r;
      _homeRegion ??= r;
    });
    try {
      final db = await AppDatabase.open();
      await RegionPrefs.saveSelected(db.db, r);
      if (markOnboarded) await RegionPrefs.markOnboarded(db.db);
      final home = await RegionPrefs.loadHome(db.db);
      if (mounted) setState(() => _homeRegion = home);
    } catch (e, st) {
      Diag.record('Главный экран (сохранение региона)', e, st);
    }
  }

  Future<void> _pickRegion() async {
    final chosen = await Navigator.of(context).push<Region>(
      MaterialPageRoute<Region>(
        builder: (_) => RegionPickerScreen(
          current: _region,
          homeRegion: _homeRegion,
          gpsDetector: widget.gpsDetector,
        ),
      ),
    );
    if (chosen != null && mounted) {
      await _selectRegion(chosen);
      setState(() => _detectedPromptRegion = null);
    }
  }

  Future<void> _detectNow() async {
    setState(() => _detecting = true);
    final res = await (widget.gpsDetector?.call() ?? detectRegionFromGps());
    if (!mounted) return;
    setState(() => _detecting = false);
    if (res.region != null) {
      await _selectRegion(res.region!);
      if (!mounted) return;
      setState(() => _detectedPromptRegion = res.region);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.errorRu ?? 'Не удалось определить регион по GPS')),
      );
      await _pickRegion();
    }
  }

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
        'Скачать подробную офлайн-карту и маршруты для любого региона РФ',
        () => _open(RegionManagerScreen(initialRegion: _region)),
      ),
      _Item(
        'Лёд и уровень воды',
        'Фишка 10 (наблюдения пользователя)',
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
        'Избранные точки, солонцы, рыбалка и избушки',
        () => _open(MyPlacesScreen(region: _region)),
      ),
      _Item(
        'Контакты охотхозяйств',
        'Справочник контактов (работает офлайн)',
        () => _open(const ContactsScreen()),
      ),
      _Item(
        'Я в порядке (SOS)',
        'Отправка координат близким по SMS',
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

    final detected = _detectedPromptRegion;
    return Scaffold(
      appBar: AppBar(title: const Text('Мой Навигатор')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.public, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _region.nameRu,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                _homeRegion?.code == _region.code
                                    ? '${_region.district.nameRu} · домашний регион'
                                    : _region.district.nameRu,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _pickRegion,
                          icon: const Icon(Icons.search, size: 18),
                          label: const Text('Выбрать регион'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _detecting ? null : _detectNow,
                          icon: _detecting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.my_location, size: 18),
                          label: const Text('Определить мой регион'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (detected != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Вы в регионе «${detected.nameRu}» — скачать офлайн-карту?',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () {
                              setState(() => _detectedPromptRegion = null);
                              _open(
                                RegionManagerScreen(
                                  initialRegion: detected,
                                  autoDownloadBasemap: true,
                                ),
                              );
                            },
                            icon: const Icon(Icons.download, size: 18),
                            label: const Text('Скачать карту'),
                          ),
                          TextButton(
                            onPressed: _pickRegion,
                            child: const Text('Другой регион'),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _detectedPromptRegion = null),
                            child: const Text('Позже'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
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
