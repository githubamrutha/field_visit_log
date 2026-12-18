import 'package:flutter/material.dart';

import 'screens/today_visits_screen.dart';
import 'services/connectivity_service.dart';
import 'services/sync_endpoint.dart';
import 'services/visit_storage.dart';
import 'services/visit_sync_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FieldVisitApp());
}

/// Root widget wiring local persistence, the stub sync endpoint, and the
/// two-screen offline-first field visit experience.
class FieldVisitApp extends StatefulWidget {
  const FieldVisitApp({
    super.key,
    this.controller,
  });

  /// Optional pre-configured controller for tests.
  final VisitSyncController? controller;

  @override
  State<FieldVisitApp> createState() => _FieldVisitAppState();
}

class _FieldVisitAppState extends State<FieldVisitApp> {
  late final VisitSyncController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ??
        VisitSyncController(
          storage: SharedPreferencesVisitStorage(),
          endpoint: StubSyncEndpoint(),
          connectivity: DeviceConnectivityMonitor(),
        );
    if (!_controller.isInitialized) {
      _controller.initialize();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F4C5C),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'Field Visit Log',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        appBarTheme: AppBarTheme(
          backgroundColor: colorScheme.primary,
          foregroundColor: Colors.white,
          elevation: 0,
        ),
      ),
      home: TodayVisitsScreen(controller: _controller),
    );
  }
}
