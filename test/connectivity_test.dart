import 'dart:async';

import 'package:courier_app/courier.dart';
import 'package:courier_app/infrastructure/connectivity_monitor.dart';
import 'package:courier_app/main.dart';
import 'package:courier_app/presentation/widgets/status_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' as fixtures;

class FakeConnectivityMonitor implements ConnectivityMonitor {
  final initial = Completer<bool?>();
  final events = StreamController<bool?>.broadcast();

  @override
  Future<bool?> check() => initial.future;
  @override
  Stream<bool?> get changes => events.stream;
}

class OverlappingConnectivityMonitor extends FakeConnectivityMonitor {
  final resumed = Completer<bool?>();
  int checks = 0;

  @override
  Future<bool?> check() => checks++ == 0 ? initial.future : resumed.future;
}

void main() {
  testWidgets('connectivity events override a stale initial check', (
    tester,
  ) async {
    final monitor = FakeConnectivityMonitor();
    final controller = CourierController(
      fixtures.FakeApi(),
      fixtures.MemoryStore(),
    );
    await tester.pumpWidget(
      CourierApp(controller: controller, connectivityMonitor: monitor),
    );
    await tester.pumpAndSettle();
    monitor.events.add(false);
    await tester.pumpAndSettle();
    expect(find.text(noNetworkMessage), findsOneWidget);
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    expect(find.text(noNetworkMessage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    monitor.initial.complete(true);
    await tester.pumpAndSettle();
    expect(find.text(noNetworkMessage), findsOneWidget);
    monitor.events.add(true);
    await tester.pumpAndSettle();
    expect(find.text(noNetworkMessage), findsNothing);
    monitor.events.addError(StateError('monitor unavailable'));
    await tester.pumpAndSettle();
    expect(controller.networkAvailable, isNull);
    await tester.pumpWidget(const SizedBox());
    expect(monitor.events.hasListener, isFalse);
    await monitor.events.close();
  });

  testWidgets('a newer resume check wins over an older check', (tester) async {
    final monitor = OverlappingConnectivityMonitor();
    final controller = CourierController(
      fixtures.FakeApi(),
      fixtures.MemoryStore(),
    );
    await tester.pumpWidget(
      CourierApp(controller: controller, connectivityMonitor: monitor),
    );
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    monitor.resumed.complete(true);
    await tester.pumpAndSettle();
    monitor.initial.complete(false);
    await tester.pumpAndSettle();
    expect(controller.networkAvailable, isTrue);
    expect(find.text(noNetworkMessage), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await monitor.events.close();
  });

  testWidgets('restored connectivity triggers a queued completion', (
    tester,
  ) async {
    final monitor = FakeConnectivityMonitor();
    monitor.initial.complete(true);
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await tester.pumpWidget(
      CourierApp(controller: controller, connectivityMonitor: monitor),
    );
    await tester.pumpAndSettle();
    api.offline = true;
    monitor.events.add(false);
    await tester.pump();
    expect(
      await controller.complete(controller.deliveries.first, 1250),
      isTrue,
    );
    await tester.pump();
    expect(controller.pending(1), isNotNull);
    api.offline = false;
    monitor.events.add(true);
    await tester.pumpAndSettle();
    expect(controller.pending(1), isNull);
    expect(api.keys, hasLength(2));
    expect(api.keys.first, api.keys.last);
    await tester.pumpWidget(const SizedBox());
    await monitor.events.close();
  });

  test(
    'reconnection during an in-flight sync retries with the same key',
    () async {
      final api = fixtures.FakeApi()..loseFirstResponse = true;
      final controller = CourierController(api, fixtures.MemoryStore());
      await controller.init();
      controller.updateNetworkAvailability(false);
      api.postGate = Completer<void>();
      expect(
        await controller.complete(controller.deliveries.first, 1250),
        isTrue,
      );
      expect(controller.syncing, isTrue);
      controller.updateNetworkAvailability(true);
      api.postGate!.complete();
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while ((controller.syncing || controller.queue.isNotEmpty) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(controller.queue, isEmpty);
      expect(api.keys, hasLength(2));
      expect(api.keys.first, api.keys.last);
      controller.dispose();
    },
  );

  test('reported offline status does not block an API request', () async {
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await controller.init();
    controller.updateNetworkAvailability(false);
    expect(
      await controller.complete(controller.deliveries.first, 1250),
      isTrue,
    );
    await Future<void>.delayed(Duration.zero);
    expect(api.keys, hasLength(1));
    expect(controller.pending(1), isNull);
    controller.dispose();
  });
}
