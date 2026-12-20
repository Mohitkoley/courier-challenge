import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:courier_app/courier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:courier_app/presentation/delivery_list.dart';
import 'package:courier_app/presentation/delivery_page.dart';
import 'package:flutter/services.dart';

class MemoryStore implements DeviceStore {
  String? data;
  bool fail = false;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String value) async {
    if (fail) throw Exception('disk full');
    data = value;
  }
}

class DelayedFailStore extends MemoryStore {
  Completer<void>? gate;
  bool failNext = false;
  @override
  Future<void> write(String value) async {
    if (failNext) {
      failNext = false;
      await gate!.future;
      throw Exception('disk full');
    }
    await super.write(value);
  }
}

class HeadersFake implements HttpHeaders {
  HeadersFake([this.retryAfter]);
  final String? retryAfter;
  @override
  String? value(String name) =>
      name.toLowerCase() == 'retry-after' ? retryAfter : null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeApi extends CourierApi {
  final calls = <String>[];
  final keys = <String?>[];
  bool offline = false;
  int postStatus = 200;
  String? postCode;
  String? retryAfter;
  String? detailNotes;
  String? phone;
  bool loseFirstResponse = false;
  Completer<void>? postGate;
  final bodies = <Map<String, dynamic>?>[];
  @override
  Future<ApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? key,
  }) async {
    calls.add('$method $path');
    if (method == 'POST') {
      keys.add(key);
      bodies.add(body);
      if (postGate != null) await postGate!.future;
    }
    if (offline) throw const SocketException('offline');
    if (method == 'POST' && loseFirstResponse && keys.length == 1) {
      throw const SocketException('response lost after acceptance');
    }
    if (method == 'POST') {
      return ApiResponse(
        postStatus,
        postCode != null
            ? {'code': postCode}
            : postStatus == 409
            ? {'code': 'reassigned'}
            : {},
        HeadersFake(retryAfter),
      );
    }
    if (path == '/deliveries/1') {
      return ApiResponse(200, {
        ...sample(),
        'phone': phone,
        'notes': detailNotes,
      }, HeadersFake());
    }
    final second = path.contains('after=1');
    return ApiResponse(200, {
      'items': [sample(id: second ? 2 : 1)],
      'next': second ? null : 1,
    }, HeadersFake());
  }
}

class DelayedListApi extends FakeApi {
  Completer<void>? listGate;
  @override
  Future<ApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? key,
  }) async {
    if (method == 'GET' && listGate != null) await listGate!.future;
    return super.request(method, path, body: body, key: key);
  }
}

class SixtyApi extends CourierApi {
  final paths = <String>[];
  @override
  Future<ApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? key,
  }) async {
    paths.add(path);
    final after =
        int.tryParse(Uri.parse(path).queryParameters['after'] ?? '') ?? 0;
    final end = (after + 25).clamp(0, 60);
    return ApiResponse(200, {
      'items': [for (var id = after + 1; id <= end; id++) sample(id: id)],
      'next': end < 60 ? end : null,
    }, HeadersFake());
  }
}

Map<String, dynamic> sample({int id = 1}) => {
  'id': id,
  'customerName': 'A',
  'address': {'line1': 'Street'},
  'phone': null,
  'amount': '12.50',
  'status': 'assigned',
  'paymentMode': 'cash',
  'scheduledAt': DateTime.now().toUtc().toIso8601String(),
};

void main() {
  test('async state tracks loading and retains data after an error', () async {
    final state = AsyncState<int>();
    final pending = Completer<int>();
    final first = state.run(() => pending.future, errorMessage: 'Failed');
    expect(state.loading, isTrue);
    pending.complete(42);
    expect(await first, 42);
    expect(state.loading, isFalse);
    expect(state.data, 42);
    expect(
      await state.run(() async => throw Exception(), errorMessage: 'Failed'),
      isNull,
    );
    expect(state.error, 'Failed');
    expect(state.data, 42);
  });

  test('loads all 60 records through pages of 25', () async {
    final api = SixtyApi();
    final c = CourierController(api, MemoryStore());
    await c.init();
    expect(
      c.deliveries.map((d) => d.id).toList(),
      List.generate(60, (i) => i + 1),
    );
    expect(api.paths, [
      '/deliveries?limit=25',
      '/deliveries?limit=25&after=25',
      '/deliveries?limit=25&after=50',
    ]);
    c.dispose();
  });

  test(
    'paid completion sends zero and concurrent taps send one request',
    () async {
      final api = FakeApi();
      final c = CourierController(api, MemoryStore());
      await c.init();
      final paid = DeliveryMapper.fromJson({
        ...DeliveryMapper.toJson(c.deliveries.first),
        'paymentMode': 'paid',
      });
      c.deliveries[0] = paid;
      api.postGate = Completer<void>();
      final results = await Future.wait([
        c.complete(paid, 0),
        c.complete(paid, 0),
      ]);
      expect(results, [true, false]);
      expect(api.keys, hasLength(1));
      expect(api.bodies.single!['cashCollected'], 0);
      api.postGate!.complete();
      await Future<void>.delayed(Duration.zero);
      c.dispose();
    },
  );

  test('paid completion rejects a nonzero collection', () async {
    final api = FakeApi();
    final c = CourierController(api, MemoryStore());
    await c.init();
    final paid = DeliveryMapper.fromJson({
      ...DeliveryMapper.toJson(c.deliveries.first),
      'paymentMode': 'paid',
    });
    c.deliveries[0] = paid;
    expect(await c.complete(paid, 1250), isFalse);
    expect(api.keys, isEmpty);
    c.dispose();
  });

  test('a stale delivery cannot be completed again after sync', () async {
    final api = FakeApi();
    final c = CourierController(api, MemoryStore());
    await c.init();
    final stale = c.deliveries.first;
    expect(await c.complete(stale, 1250), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(c.deliveries.first.status, 'delivered');
    expect(await c.complete(stale, 1250), isFalse);
    expect(api.keys, hasLength(1));
    c.dispose();
  });

  test(
    'an older refresh cannot undo a completion saved while it was loading',
    () async {
      final api = DelayedListApi();
      final c = CourierController(api, MemoryStore());
      await c.init();
      api.listGate = Completer<void>();
      final refresh = c.refresh();
      expect(await c.complete(c.deliveries.first, 1250), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(c.queue, isEmpty);
      api.listGate!.complete();
      await refresh;
      expect(c.deliveries.first.status, 'delivered');
      c.dispose();
    },
  );

  test(
    'detail failure leaves saved delivery available with a visible message',
    () async {
      final api = FakeApi();
      final c = CourierController(api, MemoryStore());
      await c.init();
      api.offline = true;
      await c.loadDetails(1);
      expect(c.deliveries.first.id, 1);
      expect(c.detailMessages[1], contains('could not be refreshed'));
      c.dispose();
    },
  );

  test('unexpected optional fields do not crash delivery display', () {
    final d = DeliveryMapper.fromJson({
      ...sample(),
      'customerName': 1,
      'phone': 5,
      'address': 'bad',
      'status': false,
    });
    expect(d.name, 'Customer');
    expect(d.phone, isNull);
    expect(d.addressText, isEmpty);
    expect(d.status, isEmpty);
    expect(
      () => DeliveryMapper.fromJson({...sample(), 'id': 'bad'}),
      throwsFormatException,
    );
  });

  test('a failed write does not erase a concurrent completion', () async {
    final api = FakeApi();
    final store = DelayedFailStore();
    final c = CourierController(api, store);
    await c.init();
    api.offline = true;
    store.gate = Completer<void>();
    store.failNext = true;
    final first = c.complete(c.deliveries[0], 1250);
    final second = c.complete(c.deliveries[1], 1250);
    await Future<void>.delayed(Duration.zero);
    store.gate!.complete();
    expect(await Future.wait([first, second]), [false, true]);
    expect(c.pending(1), isNull);
    expect(c.pending(2), isNotNull);
    expect(jsonDecode(store.data!)['queue'], hasLength(1));
    c.dispose();
  });

  testWidgets('list builds visible rows lazily', (tester) async {
    final c = CourierController(SixtyApi(), MemoryStore());
    await c.init();
    await tester.pumpWidget(MaterialApp(home: DeliveryList(controller: c)));
    expect(find.textContaining('60 stops'), findsOneWidget);
    expect(tester.widgetList(find.byType(ListTile)).length, lessThan(60));
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('opening details does not notify during route build', (
    tester,
  ) async {
    final c = CourierController(FakeApi(), MemoryStore());
    await c.init();
    await tester.pumpWidget(MaterialApp(home: DeliveryList(controller: c)));
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    expect(find.text('Delivery'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  test('refresh retains detail notes for offline use after restart', () async {
    final store = MemoryStore();
    final api = FakeApi()..detailNotes = 'Leave at reception';
    final first = CourierController(api, store);
    await first.init();
    await first.loadDetails(1);
    await first.refresh();
    expect(first.deliveries.first.notes, 'Leave at reception');
    first.dispose();
    final offline = FakeApi()..offline = true;
    final restarted = CourierController(offline, store);
    await restarted.init();
    await restarted.loadDetails(1);
    expect(restarted.deliveries.first.notes, 'Leave at reception');
    expect(restarted.detailMessages[1], isNotNull);
    restarted.dispose();
  });

  test(
    'a lost response and restart reuse the original completion key',
    () async {
      final store = MemoryStore();
      final api = FakeApi()..loseFirstResponse = true;
      final first = CourierController(api, store);
      await first.init();
      await first.complete(first.deliveries.first, 1250);
      await Future<void>.delayed(Duration.zero);
      expect(first.queue, hasLength(1));
      final key = api.keys.single;
      final payload = api.bodies.single;
      first.dispose();
      final restartedApi = FakeApi();
      final restarted = CourierController(restartedApi, store);
      await restarted.init();
      expect(restartedApi.keys.single, key);
      expect(restartedApi.bodies.single, payload);
      expect(restarted.queue, isEmpty);
      restarted.dispose();
    },
  );

  test('429 waits for Retry-After and keeps the same key', () async {
    final api = FakeApi()
      ..postStatus = 429
      ..retryAfter = '3600';
    final c = CourierController(api, MemoryStore());
    await c.init();
    await c.complete(c.deliveries.first, 1250);
    await Future<void>.delayed(Duration.zero);
    expect(c.pending(1)!['retryAt'], isNotNull);
    await c.sync();
    expect(api.keys, hasLength(1));
    expect(c.pending(1)!['key'], api.keys.single);
    c.dispose();
  });

  test(
    'expired operation stops even when Retry-After is still in the future',
    () async {
      final store = MemoryStore();
      final api = FakeApi()..offline = true;
      final c = CourierController(api, store);
      await c.init();
      c.queue.add({
        'id': 1,
        'cash': 1250,
        'key': 'old-key',
        'created': DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 21))
            .toIso8601String(),
        'retryAt': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 3))
            .toIso8601String(),
        'error': null,
      });
      await c.sync();
      expect(c.pending(1)!['error'], contains('Pending too long'));
      expect(api.keys, isEmpty);
      await c.sync();
      expect(api.keys, isEmpty);
      expect(jsonDecode(store.data!)['queue'][0]['error'], isNotNull);
      c.dispose();
    },
  );

  test(
    '422 is retained for reconciliation and never blindly retried',
    () async {
      final api = FakeApi()
        ..postStatus = 422
        ..postCode = 'cash_mismatch';
      final c = CourierController(api, MemoryStore());
      await c.init();
      await c.complete(c.deliveries.first, 1250);
      await Future<void>.delayed(Duration.zero);
      expect(c.pending(1)!['error'], contains('Cash amount rejected'));
      await c.sync();
      expect(api.keys, hasLength(1));
      c.dispose();
    },
  );

  test(
    'conflict stays stopped in memory if saving the response fails',
    () async {
      final store = MemoryStore();
      final api = FakeApi();
      final c = CourierController(api, store);
      await c.init();
      api.offline = true;
      expect(await c.complete(c.deliveries.first, 1250), isTrue);
      await Future<void>.delayed(Duration.zero);
      api.offline = false;
      api.postStatus = 409;
      store.fail = true;
      await c.sync();
      expect(c.pending(1)!['error'], contains('Reassigned'));
      final attempts = api.keys.length;
      await c.sync();
      expect(api.keys, hasLength(attempts));
      c.dispose();
    },
  );

  testWidgets('stopped completion shows reconciliation instead of retry', (
    tester,
  ) async {
    final api = FakeApi();
    final c = CourierController(api, MemoryStore());
    await c.init();
    c.queue.add({
      'id': 1,
      'cash': 1250,
      'key': 'key',
      'created': DateTime.now().toUtc().toIso8601String(),
      'error': 'Reassigned. Contact the office.',
    });
    await tester.pumpWidget(
      MaterialApp(home: DeliveryPage(controller: c, id: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Try syncing'), findsNothing);
    expect(find.textContaining('Do not submit again'), findsOneWidget);
    await c.sync();
    expect(api.keys, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('detail validates cash and opens customer dialer', (
    tester,
  ) async {
    final api = FakeApi()..phone = '+447400000000';
    final c = CourierController(api, MemoryStore());
    await c.init();
    MethodCall? dial;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      dial = call;
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(home: DeliveryPage(controller: c, id: 1)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Call customer'));
    await tester.pump();
    expect(dial?.method, 'dial');
    expect(dial?.arguments, '+447400000000');
    await tester.enterText(find.byType(TextField), '5.55');
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '5.555555'),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '5.55',
    );
    await tester.enterText(find.byType(TextField), '12.49');
    await tester.ensureVisible(find.text('Mark delivered'));
    await tester.tap(find.text('Mark delivered'));
    await tester.pump();
    expect(find.text('Enter exactly £12.50.'), findsOneWidget);
    expect(api.keys, isEmpty);
    await tester.enterText(find.byType(TextField), '12.50');
    await tester.tap(find.text('Mark delivered'));
    await tester.pumpAndSettle();
    expect(api.bodies.single!['cashCollected'], 12.5);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    );
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  test('money parsing is exact and rejects invalid entries', () {
    expect(parsePence('12.5'), 1250);
    expect(parsePence(40), 4000);
    expect(parsePence('0.01'), 1);
    for (final invalid in ['1.001', '-1', '1e2', '', 'NaN']) {
      expect(parsePence(invalid), isNull);
    }
  });

  test('fetches all pages and keeps saved list when offline', () async {
    final api = FakeApi();
    final store = MemoryStore();
    final c = CourierController(api, store);
    await c.init();
    expect(c.deliveries.map((d) => d.id), [1, 2]);
    expect(api.calls, contains('GET /deliveries?limit=25&after=1'));
    api.offline = true;
    await c.refresh();
    expect(c.deliveries.length, 2);
    expect(jsonDecode(store.data!)['deliveries'], hasLength(2));
    c.dispose();
  });

  test(
    'offline completion persists once and retries with the same key',
    () async {
      final api = FakeApi();
      final store = MemoryStore();
      final c = CourierController(api, store);
      await c.init();
      api.offline = true;
      expect(await c.complete(c.deliveries.first, 1250), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(await c.complete(c.deliveries.first, 1250), isFalse);
      expect(jsonDecode(store.data!)['queue'], hasLength(1));
      api.offline = false;
      await c.sync();
      expect(api.keys, hasLength(2));
      expect(api.keys[0], api.keys[1]);
      expect(c.queue, isEmpty);
      expect(c.deliveries.first.status, 'delivered');
      c.dispose();
    },
  );

  test(
    'refuses wrong cash and does not lose a completion on storage failure',
    () async {
      final api = FakeApi();
      final store = MemoryStore();
      final c = CourierController(api, store);
      await c.init();
      expect(await c.complete(c.deliveries.first, 1249), isFalse);
      store.fail = true;
      expect(await c.complete(c.deliveries.first, 1250), isFalse);
      expect(c.queue, isEmpty);
      expect(api.keys, isEmpty);
      c.dispose();
    },
  );

  test('conflicts remain visible and are not retried automatically', () async {
    final api = FakeApi();
    final store = MemoryStore();
    final c = CourierController(api, store);
    await c.init();
    api.postStatus = 409;
    await c.complete(c.deliveries.first, 1250);
    await Future<void>.delayed(Duration.zero);
    expect(c.queue.single['error'], contains('Reassigned'));
    await c.sync();
    expect(api.keys, hasLength(1));
    c.dispose();
  });
}
