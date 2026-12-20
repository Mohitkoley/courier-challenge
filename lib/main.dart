import 'package:flutter/material.dart';

import 'courier.dart';
import 'presentation/delivery_list.dart';

void main() => runApp(const CourierApp());

class CourierApp extends StatefulWidget {
  const CourierApp({super.key, this.controller});
  final CourierController? controller;
  @override
  State<CourierApp> createState() => CourierAppState();
}

class CourierAppState extends State<CourierApp> with WidgetsBindingObserver {
  late final CourierController controller =
      widget.controller ??
      CourierController(CourierApi(), PlatformDeviceStore());
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      controller.refresh();
      controller.sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
