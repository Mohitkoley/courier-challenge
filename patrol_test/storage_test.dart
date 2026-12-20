import 'package:courier_app/data/device_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

void main() {
  patrolTest('storage operations execute in order', ($) async {
    final store = PlatformDeviceStore();
    await Future.wait([store.write('first'), store.write('second')]);
    expect(await store.read(), 'second');
  });
}
