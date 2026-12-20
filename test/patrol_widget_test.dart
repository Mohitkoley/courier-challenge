import 'package:courier_app/courier.dart';
import 'package:courier_app/presentation/delivery_list.dart';
import 'package:courier_app/presentation/delivery_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';

import 'widget_test.dart' as fixtures;

void main() {
  patrolWidgetTest('cash rejects invalid values before accepting exact pence', (
    $,
  ) async {
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await controller.init();
    controller.timer?.cancel();
    api.offline = true;
    addTearDown(controller.dispose);
    await $.pumpWidgetAndSettle(
      MaterialApp(home: DeliveryPage(controller: controller, id: 1)),
    );

    for (final input in ['', '12.49', '12.51', '12.501', '-1']) {
      await $.tester.enterText(find.byType(TextField), input);
      await $('Mark delivered').tap();
      expect($('Enter exactly £12.50.'), findsOneWidget);
      expect(api.keys, isEmpty);
    }
    await $.tester.enterText(find.byType(TextField), '12.50');
    await $('Mark delivered').tap();
    await $.pumpAndSettle();
    expect(
      $('Delivery saved on this phone and waiting to sync.'),
      findsOneWidget,
    );
    expect(controller.pending(1), isNotNull);
  });

  patrolWidgetTest('paid delivery sends zero without a cash field', ($) async {
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await controller.init();
    controller.timer?.cancel();
    controller.deliveries[0] = DeliveryMapper.fromJson({
      ...DeliveryMapper.toJson(controller.deliveries.first),
      'paymentMode': 'paid',
    });
    api.offline = true;
    addTearDown(controller.dispose);
    await $.pumpWidgetAndSettle(
      MaterialApp(home: DeliveryPage(controller: controller, id: 1)),
    );
    expect($('Amount due: £0.00'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    api.offline = false;
    await $('Mark delivered').tap();
    await $.tester.pump();
    expect(api.bodies.single!['cashCollected'], 0);
  });

  patrolWidgetTest('unavailable payment and phone cannot be used', ($) async {
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await controller.init();
    controller.timer?.cancel();
    controller.deliveries[0] = DeliveryMapper.fromJson({
      ...DeliveryMapper.toJson(controller.deliveries.first),
      'amount': null,
      'phone': null,
    });
    api.offline = true;
    addTearDown(controller.dispose);
    await $.pumpWidgetAndSettle(
      MaterialApp(home: DeliveryPage(controller: controller, id: 1)),
    );
    expect($('Amount due unavailable'), findsOneWidget);
    expect($('Mark delivered'), findsNothing);
    final button = $.tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Phone number unavailable'),
    );
    expect(button.onPressed, isNull);
  });

  patrolWidgetTest('storage failure stays visible and does not send', (
    $,
  ) async {
    final api = fixtures.FakeApi();
    final store = fixtures.MemoryStore();
    final controller = CourierController(api, store);
    await controller.init();
    controller.timer?.cancel();
    api.offline = true;
    addTearDown(controller.dispose);
    await $.pumpWidgetAndSettle(
      MaterialApp(home: DeliveryPage(controller: controller, id: 1)),
    );
    store.fail = true;
    await $.tester.enterText(find.byType(TextField), '12.50');
    await $('Mark delivered').tap();
    await $.tester.pump();
    expect(
      $('Could not save completion on this phone. Please try again.'),
      findsOneWidget,
    );
    expect(controller.pending(1), isNull);
    expect(api.keys, isEmpty);
  });

  patrolWidgetTest('cached list remains visible when refresh fails', ($) async {
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await controller.init();
    controller.timer?.cancel();
    api.offline = true;
    await controller.refresh();
    addTearDown(controller.dispose);
    await $.pumpWidgetAndSettle(
      MaterialApp(home: DeliveryList(controller: controller)),
    );
    expect(
      $('Could not refresh. Showing saved deliveries if available.'),
      findsOneWidget,
    );
    expect(find.byType(ListTile), findsWidgets);
  });

  patrolWidgetTest('list distinguishes loading, empty and error states', (
    $,
  ) async {
    final controller = CourierController(
      fixtures.FakeApi(),
      fixtures.MemoryStore(),
    );
    addTearDown(controller.dispose);
    controller.refreshState.loading = true;
    await $.tester.pumpWidget(
      MaterialApp(home: DeliveryList(controller: controller)),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    controller.initialized = true;
    controller.refreshState.loading = false;
    controller.changed();
    await $.tester.pump();
    expect($('No deliveries to show. Pull down to refresh.'), findsOneWidget);
    controller.message =
        'Could not refresh. Showing saved deliveries if available.';
    controller.changed();
    await $.tester.pump();
    expect($('No deliveries to show. Pull down to refresh.'), findsNothing);
    expect(
      $('Could not refresh. Showing saved deliveries if available.'),
      findsOneWidget,
    );
  });

  patrolWidgetTest('a stopped completion prompts reconciliation', ($) async {
    final api = fixtures.FakeApi();
    final controller = CourierController(api, fixtures.MemoryStore());
    await controller.init();
    controller.timer?.cancel();
    api.offline = true;
    controller.queue.add({
      'id': 1,
      'cash': 1250,
      'key': 'saved-key',
      'created': DateTime.now().toUtc().toIso8601String(),
      'error': 'Reassigned. Contact the office.',
    });
    addTearDown(controller.dispose);
    await $.pumpWidgetAndSettle(
      MaterialApp(home: DeliveryPage(controller: controller, id: 1)),
    );
    expect($('Reassigned. Contact the office.'), findsOneWidget);
    expect($('Try syncing'), findsNothing);
    expect($('Mark delivered'), findsNothing);
    expect(find.textContaining('Do not submit again'), findsOneWidget);
  });
}
