import 'dart:io';

import 'package:courier_app/courier.dart';
import 'package:flutter_test/flutter_test.dart';

const mode = String.fromEnvironment('COURIER_INTEGRATION');

class TestStore implements DeviceStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String data) async => value = data;
}

class TestApi extends CourierApi {
  TestApi() : super(base: 'http://127.0.0.1:4000');
  bool offline = false;
  final statuses = <int>[];
  final keys = <String?>[];
  @override
  Future<ApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? key,
  }) async {
    if (offline) throw const SocketException('Simulated offline');
    final response = await super.request(method, path, body: body, key: key);
    if (method == 'POST') {
      statuses.add(response.status);
      keys.add(key);
    }
    return response;
  }
}

Future<void> settled(CourierController c) async {
  final deadline = DateTime.now().add(const Duration(seconds: 12));
  while (c.syncing && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(c.syncing, isFalse, reason: 'Sync did not finish within 12 seconds');
}

Future<void> verifyDelivered(CourierApi api, int id) async {
  final response = await api.request('GET', '/deliveries/$id');
  expect(response.status, 200);
  expect((response.body as Map)['status'], 'delivered');
}

void main() {
  test('calm: paginated list, detail and cash completion', () async {
    final api = TestApi();
    final c = CourierController(api, TestStore());
    addTearDown(c.dispose);
    await c.init();
    expect(c.deliveries.length, 60, reason: c.message);
    final detail = await api.request('GET', '/deliveries/10');
    expect(detail.status, 200);
    expect((detail.body as Map)['cashDue'], 113.25);
    final delivery = c.deliveries.singleWhere((d) => d.id == 10);
    expect(
      await Future.wait([
        c.complete(delivery, 11325),
        c.complete(delivery, 11325),
      ]),
      [true, false],
    );
    await settled(c);
    expect(api.statuses, [200]);
    expect(c.pending(10), isNull);
    await verifyDelivered(api, 10);
  }, skip: mode != 'calm');

  test(
    'real: simulated offline restart, 503, 429 and lost response',
    () async {
      final store = TestStore();
      final firstApi = TestApi();
      final first = CourierController(firstApi, store);
      await first.init();
      expect(first.deliveries.length, 60, reason: first.message);
      final detail = await firstApi.request('GET', '/deliveries/10');
      expect(detail.status, 200);
      expect((detail.body as Map)['cashDue'], 113.25);
      firstApi.offline = true;
      expect(
        await first.complete(
          first.deliveries.singleWhere((d) => d.id == 10),
          11325,
        ),
        isTrue,
      );
      await settled(first);
      final key = first.pending(10)!['key'];
      first.dispose();

      final api = TestApi()..offline = true;
      final c = CourierController(api, store);
      addTearDown(c.dispose);
      await c.init();
      expect(c.pending(10)!['key'], key);
      api.offline = false;
      await c.sync();
      expect(c.pending(10), isNull);
      expect(api.keys.last, key);
      await verifyDelivered(api, 10);

      expect(
        await c.complete(c.deliveries.singleWhere((d) => d.id == 7), 26250),
        isTrue,
      );
      await settled(c);
      expect(api.statuses.last, 503);
      await c.sync();
      expect(api.statuses.last, 503);
      await c.sync();
      expect(api.statuses.last, 200);
      await verifyDelivered(api, 7);

      expect(
        await c.complete(c.deliveries.singleWhere((d) => d.id == 20), 22325),
        isTrue,
      );
      await settled(c);
      expect(api.statuses.last, 429);
      final count = api.statuses.length;
      await c.sync();
      expect(api.statuses.length, count);
      await Future<void>.delayed(const Duration(seconds: 4));
      await c.sync();
      expect(api.statuses.last, 200);
      await verifyDelivered(api, 20);

      expect(
        await c.complete(c.deliveries.singleWhere((d) => d.id == 33), 0),
        isTrue,
      );
      await settled(c);
      final delayedKey = c.pending(33)!['key'];
      await c.sync();
      expect(c.pending(33), isNull);
      expect(api.keys.last, delayedKey);
      await verifyDelivered(api, 33);
    },
    skip: mode != 'real',
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
