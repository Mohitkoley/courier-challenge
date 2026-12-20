import 'dart:async';

import 'package:flutter/material.dart';

import 'courier.dart';
import 'infrastructure/connectivity_monitor.dart';
import 'presentation/delivery_list.dart';

void main() => runApp(const CourierApp());

class CourierApp extends StatefulWidget {
  const CourierApp({super.key, this.controller, this.connectivityMonitor});
  final CourierController? controller;
  final ConnectivityMonitor? connectivityMonitor;
  @override
  State<CourierApp> createState() => CourierAppState();
}

class CourierAppState extends State<CourierApp> with WidgetsBindingObserver {
  late final CourierController controller =
      widget.controller ??
      CourierController(CourierApi(), PlatformDeviceStore());
  late final ConnectivityMonitor connectivity =
      widget.connectivityMonitor ?? PlatformConnectivityMonitor();
  StreamSubscription<bool?>? _connectivitySubscription;
  int _connectivityRevision = 0;

  void _onConnectivityChanged(bool? available) {
    if (!mounted) return;
    _connectivityRevision++;
    controller.updateNetworkAvailability(available);
  }

  Future<void> _checkConnectivity() async {
    final revision = ++_connectivityRevision;
    try {
      final available = await connectivity.check();
      if (mounted && revision == _connectivityRevision) {
        controller.updateNetworkAvailability(available);
      }
    } catch (_) {
      if (mounted && revision == _connectivityRevision) {
        controller.updateNetworkAvailability(null);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.init();
    _connectivitySubscription = connectivity.changes.listen(
      _onConnectivityChanged,
      onError: (Object error, StackTrace stack) => _onConnectivityChanged(null),
    );
    unawaited(_checkConnectivity());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkConnectivity());
      controller.refresh();
      controller.sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Kerbwise Courier',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff922d67)),
      useMaterial3: true,
    ),
    home: DeliveryList(controller: controller),
  );
}
