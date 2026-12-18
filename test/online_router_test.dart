import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/features/routing/multimodal/multimodal_route.dart';
import 'package:moj_navigator/features/routing/online/online_router.dart';

void main() {
  const body = '{"code":"Ok","routes":['
      '{"distance":10600.5,"duration":1020.2,"geometry":{"type":"LineString","coordinates":[[92.87,56.01],[92.85,56.03],[92.79,56.05]]}},'
      '{"distance":12000,"duration":1100,"geometry":{"type":"LineString","coordinates":[[92.87,56.01],[92.80,56.04],[92.79,56.05]]}}]}';

  test('онлайн-маршрут: разбор ответа OSRM, варианты и подписи', () {
    final car = kOnlineProfiles[0];
    final r = parseOsrmResponse(car, body);
    expect(r.length, 2);
    expect(r[0].label, 'Онлайн: машина');
    expect(r[1].label, 'Онлайн: машина, вариант 2');
    expect(r[0].route.totalDistanceM, 10600.5);
    expect(r[0].route.stages.single.mode, TravelMode.car);
    expect(r[0].route.stages.single.geometry.first, [92.87, 56.01]);
    expect(r[1].toAlternative().label, 'Онлайн: машина, вариант 2');
  });

  test('онлайн-маршрут: нет маршрута или битый ответ', () {
    expect(parseOsrmResponse(kOnlineProfiles[1], '{"code":"NoRoute","routes":[]}'), isEmpty);
    expect(parseOsrmResponse(kOnlineProfiles[1], '{"code":"Ok","routes":[{"distance":1,"duration":1}]}'), isEmpty);
  });

  test('онлайн-маршрут: адрес запроса и велосипед', () {
    final u = onlineRouteUri(kOnlineProfiles[2], 56.01, 92.87, 56.05, 92.79);
    expect(u.host, 'routing.openstreetmap.de');
    expect(u.path, '/routed-bike/route/v1/bike/92.87,56.01;92.79,56.05');
    expect(u.queryParameters['alternatives'], '3');
    final bike = parseOsrmResponse(kOnlineProfiles[2], body).first;
    expect(bike.route.stages.single.mode, TravelMode.bike);
    expect(bike.label, 'Онлайн: велосипед');
  });
}
