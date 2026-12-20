import 'dart:convert';
import 'dart:io';

import 'package:courier_app/courier.dart';
import 'package:courier_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

final delivery = {
  'id': 1,
  'customerName': 'Patrol Customer',
  'phone': '+15551234567',
  'address': {'line1': 'Test Street'},
  'amount': 12.50,
  'status': 'assigned',
  'paymentMode': 'cash',
  'scheduledAt': '2026-12-20T09:00:00Z',
};

Future<HttpServer> startServer(
  int port,
  void Function() onComplete, {
  int Function()? completionStatus,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  server.listen((request) async {
    request.response.headers.contentType = ContentType.json;
    if (request.method == 'POST') {
      onComplete();
      final status = completionStatus?.call() ?? 200;
      request.response.statusCode = status;
      request.response.write(
        jsonEncode(
          status == 409 ? {'code': 'reassigned'} : {'status': 'delivered'},
        ),
      );
    } else if (request.uri.path == '/deliveries/1') {
      request.response.write(jsonEncode({...delivery, 'cashDue': 12.50}));
    } else {
      request.response.write(
        jsonEncode({
          'items': [delivery],
          'next': null,
        }),
      );
    }
    await request.response.close();
  });
  return server;
}

void main() {
  patrolTest('Android dialer opens with customer number', ($) async {
    final server = await startServer(0, () {});
    addTearDown(() => server.close(force: true));
    final controller = CourierController(
      CourierApi(base: 'http://127.0.0.1:${server.port}'),
      PlatformDeviceStore(),
    );
    await $.pumpWidgetAndSettle(CourierApp(controller: controller));
    await $('Patrol Customer').waitUntilVisible();
    await $('Patrol Customer').tap();
    await $('Call customer').tap();
    await $.platform.android.waitUntilVisible(
      AndroidSelector(
        resourceName: 'com.google.android.dialer:id/digits',
        textContains: '555',
      ),
    );
  });

  patrolTest('queued completion survives app rebuild and syncs', ($) async {
    var completions = 0;
    var server = await startServer(0, () => completions++);
    final port = server.port;
    addTearDown(() => server.close(force: true));
    CourierController controller() => CourierController(
      CourierApi(base: 'http://127.0.0.1:$port'),
      PlatformDeviceStore(),
    );
    await $.pumpWidgetAndSettle(CourierApp(controller: controller()));
    await $('Patrol Customer').waitUntilVisible();
    await $('Patrol Customer').tap();
    await $('Amount due: £12.50').waitUntilVisible();
    await server.close(force: true);
    await $.tester.enterText(find.byType(TextField), '12.50');
    await $('Mark delivered').tap();
    await $('Delivery saved on this phone and waiting to sync.')
        .waitUntilVisible();
    expect(completions, 0);

    await $.tester.pumpWidget(const SizedBox());
    await $.pumpWidgetAndSettle(CourierApp(controller: controller()));
    await $('Patrol Customer').waitUntilVisible();
    await $('Patrol Customer').tap();
    await $('Delivery saved on this phone and waiting to sync.')
        .waitUntilVisible();
    server = await startServer(port, () => completions++);
    await $('Try syncing').tap();
    await $('This delivery is already marked delivered.').waitUntilVisible();
    expect(completions, 1);
  });

  patrolTest('Android shows reassignment without offering retry', ($) async {
    var attempts = 0;
    final server = await startServer(
      0,
      () => attempts++,
      completionStatus: () => 409,
    );
    addTearDown(() => server.close(force: true));
    await $.pumpWidgetAndSettle(
      CourierApp(
        controller: CourierController(
          CourierApi(base: 'http://127.0.0.1:${server.port}'),
          PlatformDeviceStore(),
        ),
      ),
    );
    await $('Patrol Customer').waitUntilVisible();
    await $('Patrol Customer').tap();
    await $.tester.enterText(find.byType(TextField), '12.50');
    await $('Mark delivered').tap();
    await $('Reassigned to another courier. Contact the office.')
        .waitUntilVisible();
    expect($('Try syncing'), findsNothing);
    expect(find.textContaining('Do not submit again'), findsOneWidget);
    expect(attempts, 1);
  });

  patrolTest('Android retains a 503 completion and retries', ($) async {
    var attempts = 0;
    var status = 503;
    final server = await startServer(
      0,
      () => attempts++,
      completionStatus: () => status,
    );
    addTearDown(() => server.close(force: true));
    await $.pumpWidgetAndSettle(
      CourierApp(
        controller: CourierController(
          CourierApi(base: 'http://127.0.0.1:${server.port}'),
          PlatformDeviceStore(),
        ),
      ),
    );
    await $('Patrol Customer').waitUntilVisible();
    await $('Patrol Customer').tap();
    await $.tester.enterText(find.byType(TextField), '12.50');
    await $('Mark delivered').tap();
    await $('Delivery saved on this phone and waiting to sync.')
        .waitUntilVisible();
    await $.tester.pumpAndSettle();
    expect(attempts, 1);
    status = 200;
    await $('Try syncing').tap();
    await $('This delivery is already marked delivered.').waitUntilVisible();
    expect(attempts, 2);
  });
}
