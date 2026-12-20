import 'package:connectivity_plus/connectivity_plus.dart';

abstract interface class ConnectivityMonitor {
  Future<bool?> check();
  Stream<bool?> get changes;
}

class PlatformConnectivityMonitor implements ConnectivityMonitor {
  PlatformConnectivityMonitor() : _connectivity = Connectivity();
  final Connectivity _connectivity;

  bool? _hasNetwork(List<ConnectivityResult> results) => results.isEmpty
      ? null
      : results.any((result) => result != ConnectivityResult.none);

  @override
  Future<bool?> check() async =>
      _hasNetwork(await _connectivity.checkConnectivity());

  @override
  Stream<bool?> get changes =>
      _connectivity.onConnectivityChanged.map(_hasNetwork);
}
