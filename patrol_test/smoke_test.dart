import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

void main() {
  patrolTest('native Android runner launches and returns to app', ($) async {
    await $.pumpWidgetAndSettle(
      const MaterialApp(home: Scaffold(body: Text('Patrol ready'))),
    );
    expect($('Patrol ready'), findsOneWidget);
    await $.platform.android.pressHome();
  });
}
