import 'dart:async';

import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:material_ui/material_ui.dart';

import 'core/android_vpn_runtime.dart';
import 'core/external_ip_checker.dart';
import 'screens/vpn_smoke_test_screen.dart';

void main() {
  runApp(const ElarabyBootstrapApp());
}

class ElarabyBootstrapApp extends StatefulWidget {
  const ElarabyBootstrapApp({super.key});

  @override
  State<ElarabyBootstrapApp> createState() => _ElarabyBootstrapAppState();
}

class _ElarabyBootstrapAppState extends State<ElarabyBootstrapApp> {
  late final AndroidVpnRuntime _runtime;
  late final ConnectionController _controller;
  late final ExternalIpChecker _ipChecker;

  @override
  void initState() {
    super.initState();
    _runtime = AndroidVpnRuntime();
    _controller = ConnectionController(
      runtime: _runtime,
      configBuilder: const AndroidSingboxConfigBuilder(),
    );
    _ipChecker = ExternalIpChecker();
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    unawaited(_runtime.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ELARABY VPN',
      debugShowCheckedModeBanner: false,
      home: VpnSmokeTestScreen(
        controller: _controller,
        syncState: _runtime.syncState,
        requestNotificationPermission: _runtime.requestNotificationPermission,
        ipChecker: _ipChecker,
      ),
    );
  }
}