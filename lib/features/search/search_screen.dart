import 'package:material_ui/material_ui.dart';

import '../../app/regions.dart';
import '../packs/region_data.dart';

/// Офлайн-поиск по названию (сёла, реки, ручьи, озёра, вершины, избушки) в скачанном пакете региона.
/// Возвращает выбранное место (Navigator.pop).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.region});
  final Region region;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  List<NamedPlace>? _all;
  List<NamedPlace> _found = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    RegionData.load(widget.region).then((d) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _all = d == null
            ? null
            : [
                ...d.names,
                for (final h in d.huts)
                  if (h.name.isNotEmpty) NamedPlace(h.name, h.kind, h.lat, h.lon),
              ];
      });
    });
  }

  void _search(String q) => setState(() => _found = searchNames(_all ?? const [], q));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('search-field'),
          controller: _q,
          autofocus: true,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: 'Река, село, озеро…', border: InputBorder.none),
          onChanged: _search,
        ),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _all == null
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Для поиска скачайте пакет «Подписи и данные» этого региона в «Регионы и пакеты».',
                    style: TextStyle(fontSize: 17),
                  ),
                )
              : ListView(
                  children: [
                    if (_q.text.isNotEmpty && _found.isEmpty)
                      const Padding(padding: EdgeInsets.all(24), child: Text('Ничего не найдено')),
                    for (final n in _found)
                      ListTile(
                        title: Text(n.name, style: const TextStyle(fontSize: 18)),
                        subtitle: Text('${n.kindRu} · ${widget.region.nameRu} · ${n.lat.toStringAsFixed(3)}, ${n.lon.toStringAsFixed(3)}'),
                        onTap: () => Navigator.pop(context, n),
                      ),
                  ],
                ),
    );
  }
}
