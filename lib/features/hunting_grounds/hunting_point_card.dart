import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/regions.dart';
import 'hunting_pack_store.dart';

class RegionContacts {
  RegionContacts._(this._data);
  final Map<String, dynamic> _data;
  static RegionContacts? _cached;

  static Future<RegionContacts> load() async {
    if (_cached != null) return _cached!;
    final text = await rootBundle.loadString('assets/hunting/region_contacts.json');
    _cached = RegionContacts._(jsonDecode(text) as Map<String, dynamic>);
    return _cached!;
  }

  Map<String, dynamic>? of(String? code) =>
      code == null ? null : (_data[code] as Map?)?.cast<String, dynamic>();
}

String regionName(String? code) {
  if (code == null) return '';
  for (final r in kRegions) {
    if (r.code == code) return r.nameRu;
  }
  return code;
}

Map<String, List<double>> regionBoxes() => {
  for (final r in kRegions) r.code: [r.box.south, r.box.west, r.box.north, r.box.east],
};

/// Карточка по нажатию на точку карты: чьё охотугодье и контакты региона.
class HuntingPointCard extends StatelessWidget {
  const HuntingPointCard({
    super.key,
    required this.point,
    required this.grounds,
    required this.regionCode,
    required this.contacts,
    required this.hasBoundaries,
  });

  final LatLng point;
  final List<HuntingFeature> grounds;
  final String? regionCode;
  final RegionContacts contacts;

  /// Есть ли в приложении границы угодий региона точки.
  final bool hasBoundaries;

  static Future<void> show(BuildContext context, LatLng point, String currentRegion) async {
    final boxes = regionBoxes();
    final store = HuntingPackStore.instance;
    final hits = await store.at(point.longitude, point.latitude, boxes: boxes);
    var region = await store.regionAt(point.longitude, point.latitude, boxes: boxes);
    region ??= currentRegion;
    final c = await RegionContacts.load();
    final avail = await store.availableRegions();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => HuntingPointCard(
        point: point,
        grounds: hits,
        regionCode: region,
        contacts: c,
        hasBoundaries: avail.contains(region),
      ),
    );
  }

  static String _kindRu(String k) => switch (k) {
    'fixed' => 'закреплённое охотничье угодье',
    'public' => 'общедоступное охотничье угодье',
    _ => 'охотничье угодье',
  };

  Future<void> _call(String number) async {
    final digits = number.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: digits));
    } catch (_) {}
  }

  Widget _phone(String label, String number) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.phone, size: 22),
    title: Text(number, style: const TextStyle(fontSize: 17)),
    subtitle: label.isEmpty ? null : Text(label),
    onTap: () => _call(number),
  );

  Widget _head(String t) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 4),
    child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
  );

  @override
  Widget build(BuildContext context) {
    final rc = contacts.of(regionCode);
    final mchs = (rc?['mchs'] as Map?)?.cast<String, dynamic>();
    final sup = (rc?['supervision'] as Map?)?.cast<String, dynamic>();
    final children = <Widget>[
      Text(
        '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}'
        '${regionCode == null ? "" : " · ${regionName(regionCode)}"}',
        style: const TextStyle(fontSize: 13, color: Colors.black54),
      ),
    ];

    if (grounds.isEmpty) {
      children.add(_head('Охотхозяйство не определено'));
      children.add(Text(
        hasBoundaries
            ? 'Эта точка не попала ни в одно охотугодье из загруженных границ. Возможно, это угодья общего пользования, особо охраняемая территория или границы здесь неполные.'
            : 'Для региона «${regionName(regionCode)}» границ охотугодий в приложении нет.',
        style: const TextStyle(fontSize: 15),
      ));
    } else {
      for (var i = 0; i < grounds.length; i++) {
        final g = grounds[i];
        final p = g.props;
        children.add(_head(i == 0 ? 'Охотугодье' : 'Также попадает в'));
        children.add(Text(g.name.isEmpty ? 'Без названия' : g.name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)));
        children.add(Text(_kindRu(g.kind), style: const TextStyle(fontSize: 14, color: Colors.black54)));
        if (g.user.isNotEmpty && g.user != g.name) {
          children.add(Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Охотпользователь: ${g.user}', style: const TextStyle(fontSize: 15)),
          ));
        } else if (g.user.isEmpty) {
          children.add(const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Охотпользователь: в открытых данных не указан', style: TextStyle(fontSize: 15)),
          ));
        }
        final phone = '${p["phone"] ?? ""}';
        final address = '${p["address"] ?? ""}';
        final email = '${p["email"] ?? ""}';
        if (phone.isNotEmpty) children.add(_phone('Телефон хозяйства', phone));
        if (address.isNotEmpty) children.add(Text('Адрес: $address', style: const TextStyle(fontSize: 15)));
        if (email.isNotEmpty) children.add(Text('Эл. почта: $email', style: const TextStyle(fontSize: 15)));
        if (phone.isEmpty && address.isEmpty && email.isEmpty) {
          children.add(const Text('Контакты хозяйства в открытых данных не найдены',
              style: TextStyle(fontSize: 14, color: Colors.black54)));
        }
        if (g.region.isNotEmpty && regionCode != null && g.region != regionCode) {
          children.add(Text('Угодье числится в регионе: ${regionName(g.region)}',
              style: const TextStyle(fontSize: 13, color: Colors.black54)));
        }
        final src = '${p["source_url"] ?? ""}';
        final date = '${p["source_date"] ?? ""}';
        if (src.isNotEmpty) {
          children.add(Text('Источник границ: $src${date.isEmpty ? "" : " ($date)"}',
              style: const TextStyle(fontSize: 12, color: Colors.black54)));
        }
      }
      if (grounds.length > 1) {
        children.add(const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('Точка попала в несколько угодий: границы из разных источников могут перекрываться.',
              style: TextStyle(fontSize: 13, color: Colors.black54)),
        ));
      }
    }

    children.add(_head('Экстренные службы'));
    children.add(_phone('Единый номер экстренных служб', '112'));

    children.add(_head('Охотнадзор${regionCode == null ? "" : ": ${regionName(regionCode)}"}'));
    if (sup != null) {
      children.add(Text('${sup["name"]}', style: const TextStyle(fontSize: 15)));
      if ('${sup["address"] ?? ""}'.isNotEmpty) {
        children.add(Text('${sup["address"]}', style: const TextStyle(fontSize: 14)));
      }
      for (final ph in (sup['phones'] as List? ?? const [])) {
        children.add(_phone('', '$ph'));
      }
      if ('${sup["email"] ?? ""}'.isNotEmpty) {
        children.add(Text('Эл. почта: ${sup["email"]}', style: const TextStyle(fontSize: 14)));
      }
      if ('${sup["note"] ?? ""}'.isNotEmpty) {
        children.add(Text('${sup["note"]}', style: const TextStyle(fontSize: 13, color: Colors.black54)));
      }
    } else {
      children.add(const Text('Контакты охотнадзора этого региона пока не собраны.',
          style: TextStyle(fontSize: 15)));
    }

    children.add(_head('МЧС${regionCode == null ? "" : ": ${regionName(regionCode)}"}'));
    children.add(_phone('Пожарные и спасатели', '101'));
    if (mchs != null) {
      for (final ph in (mchs['phones'] as List? ?? const [])) {
        final m = (ph as Map).cast<String, dynamic>();
        children.add(_phone('${m["label"] ?? ""}', '${m["number"] ?? ""}'));
      }
      if ('${mchs["address"] ?? ""}'.isNotEmpty) {
        children.add(Text('${mchs["address"]}', style: const TextStyle(fontSize: 14)));
      }
    } else {
      children.add(const Text('Контакты регионального МЧС не определены.', style: TextStyle(fontSize: 15)));
    }

    children.add(_head('Полиция'));
    children.add(_phone('Полиция', '102'));
    children.add(const Text('Телефоны региональных управлений МВД пока не собраны.',
        style: TextStyle(fontSize: 13, color: Colors.black54)));

    children.add(const SizedBox(height: 12));
    children.add(const Text(
      'Границы и контакты взяты из открытых источников и могут быть неточными. Перед охотой уточняйте границы и правила у охотпользователя или в охотнадзоре.',
      style: TextStyle(fontSize: 12, color: Colors.black54),
    ));

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          children: children,
        ),
      ),
    );
  }
}
