import 'package:flutter/services.dart';

const channel = MethodChannel('app.kerbwise.courier/device');

abstract class DeviceStore {
  Future<String?> read();
  Future<void> write(String data);
}

class PlatformDeviceStore implements DeviceStore {
  @override
  Future<String?> read() => channel.invokeMethod<String>('read');
  @override
  Future<void> write(String data) => channel.invokeMethod<void>('write', data);
}
