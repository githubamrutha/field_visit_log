import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'connectivity_probe_stub.dart'
    if (dart.library.io) 'connectivity_probe_io.dart'
    if (dart.library.html) 'connectivity_probe_web.dart';

/// Contract for checking real device internet connectivity.
abstract class ConnectivityMonitor {
  Future<bool> hasInternetConnection();
  Stream<bool> get onConnectivityChanged;
  void dispose() {}
}

/// Checks real OS network interfaces via [Connectivity] and verifies actual
/// upstream reachability so offline / no-data states are detected accurately.
class DeviceConnectivityMonitor implements ConnectivityMonitor {
  DeviceConnectivityMonitor({Connectivity? connectivity})
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<bool> hasInternetConnection() async {
    try {
      final result = await _connectivity.checkConnectivity();
      if (result == ConnectivityResult.none) {
        return false;
      }
    } catch (_) {
      // Fall back to direct network reachability probe if the native plugin
      // channel is unavailable (e.g. hot-restarting before a native rebuild).
    }

    try {
      return await probeInternetReachability();
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<bool> get onConnectivityChanged {
    return _connectivity.onConnectivityChanged
        .asyncMap((result) async {
          if (result == ConnectivityResult.none) {
            return false;
          }
          return hasInternetConnection();
        })
        .handleError((_) {})
        .distinct();
  }

  @override
  void dispose() {}
}

/// Deterministic connectivity monitor for unit and widget tests.
class FakeConnectivityMonitor implements ConnectivityMonitor {
  FakeConnectivityMonitor({bool initialOnline = true})
      : _online = initialOnline;

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  bool _online;

  bool get isOnline => _online;

  void setOnline(bool value) {
    if (_online == value) return;
    _online = value;
    if (!_controller.isClosed) {
      _controller.add(value);
    }
  }

  @override
  Future<bool> hasInternetConnection() async => _online;

  @override
  Stream<bool> get onConnectivityChanged => _controller.stream;

  @override
  void dispose() {
    _controller.close();
  }
}
