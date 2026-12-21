import 'dart:async';

import 'package:elaraby_app/core/external_ip_checker.dart';
import 'package:elaraby_app/screens/vpn_smoke_test_screen.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeVpnRuntime implements VpnRuntime {
  _FakeVpnRuntime({this.emitConnectedOnStart = false});

  final bool emitConnectedOnStart;
  final StreamController<EngineConnectionState> _controller =
      StreamController<EngineConnectionState>.broadcast();
  EngineConnectionState _state = EngineConnectionState.disconnected();

  int startCalls = 0;
  int stopCalls = 0;

  @override
  EngineConnectionState get currentState => _state;

  @override
  Stream<EngineConnectionState> get stateStream => _controller.stream;

  void emit(EngineConnectionState next) {
    _state = next;
    _controller.add(next);
  }

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {
    startCalls++;
    emit(EngineConnectionState.connecting(profileId));
    if (emitConnectedOnStart) {
      emit(EngineConnectionState.connected(profileId));
    }
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    emit(EngineConnectionState.disconnecting(_state.activeProfileId));
    emit(EngineConnectionState.disconnected());
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeExternalIpChecker extends ExternalIpChecker {
  _FakeExternalIpChecker(this.responses);

  final List<String> responses;
  int callCount = 0;

  @override
  Future<String> fetchExternalIp() async {
    final index = callCount++;
    return responses[index];
  }
}

void main() {
  const sampleVlessUri =
      'vless://00000000-0000-4000-8000-000000000001@198.51.100.10:443'
      '?security=tls&sni=node.example.com&type=tcp#SmokeNode';

  testWidgets('rejects invalid URI with standardized EngineErrorCode without leaking raw URI', (
    WidgetTester tester,
  ) async {
    final runtime = _FakeVpnRuntime();
    final controller = ConnectionController(
      runtime: runtime,
      configBuilder: const AndroidSingboxConfigBuilder(),
    );
    final ipChecker = _FakeExternalIpChecker(<String>['198.51.100.1']);
    addTearDown(() async {
      await controller.dispose();
      await runtime.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: VpnSmokeTestScreen(
          controller: controller,
          syncState: () async => runtime.currentState,
          requestNotificationPermission: () async => true,
          ipChecker: ipChecker,
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('profile_uri_input')),
      'invalid://secret-token-value',
    );
    await tester.tap(find.byKey(const Key('connect_button')));
    await tester.pumpAndSettle();

    expect(runtime.startCalls, 0);
    expect(
      find.text('Error Code: unsupportedProtocol (protocol)'),
      findsOneWidget,
    );
    expect(find.textContaining('Error Code: invalid://'), findsNothing);
    expect(ipChecker.callCount, 0);
  });

  testWidgets('continues connecting when POST_NOTIFICATIONS is denied and reflects real state transitions + manual IP check', (
    WidgetTester tester,
  ) async {
    final runtime = _FakeVpnRuntime(emitConnectedOnStart: false);
    final controller = ConnectionController(
      runtime: runtime,
      configBuilder: const AndroidSingboxConfigBuilder(),
    );
    final ipChecker = _FakeExternalIpChecker(
      <String>['203.0.113.5', '198.51.100.99'],
    );
    var notificationRequests = 0;
    addTearDown(() async {
      await controller.dispose();
      await runtime.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: VpnSmokeTestScreen(
          controller: controller,
          syncState: () async => runtime.currentState,
          requestNotificationPermission: () async {
            notificationRequests++;
            return false;
          },
          ipChecker: ipChecker,
        ),
      ),
    );
    await tester.pump();

    // IP check must never run automatically.
    expect(ipChecker.callCount, 0);

    // Manual IP check before VPN.
    final checkIpButton = find.byKey(const Key('check_ip_button'));
    await tester.ensureVisible(checkIpButton);
    await tester.pumpAndSettle();
    await tester.tap(checkIpButton);
    await tester.pumpAndSettle();
    expect(ipChecker.callCount, 1);
    expect(find.text('Before VPN: 203.0.113.5'), findsOneWidget);

    // Connect with valid URI; notification permission is denied but does not block connect.
    final uriInput = find.byKey(const Key('profile_uri_input'));
    await tester.ensureVisible(uriInput);
    await tester.pumpAndSettle();
    await tester.enterText(uriInput, sampleVlessUri);

    final connectButton = find.byKey(const Key('connect_button'));
    await tester.ensureVisible(connectButton);
    await tester.pumpAndSettle();
    await tester.tap(connectButton);
    await tester.pumpAndSettle();

    expect(notificationRequests, 1);
    expect(runtime.startCalls, 1);
    expect(find.text('Status: connecting'), findsOneWidget);
    expect(
      find.text(
        'Notification permission denied; VPN tunnel still operates without status notification.',
      ),
      findsOneWidget,
    );

    // Real runtime transitions to connected.
    runtime.emit(
      EngineConnectionState.connected(
        runtime.currentState.activeProfileId ?? 'prof-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Status: connected'), findsOneWidget);

    // Manual IP check after VPN (scroll into view because notification notice shifts layout down).
    await tester.ensureVisible(checkIpButton);
    await tester.pumpAndSettle();
    await tester.tap(checkIpButton);
    await tester.pumpAndSettle();
    expect(ipChecker.callCount, 2);
    expect(find.text('After VPN: 198.51.100.99'), findsOneWidget);

    // Disconnect.
    final disconnectButton = find.byKey(const Key('disconnect_button'));
    await tester.ensureVisible(disconnectButton);
    await tester.pumpAndSettle();
    await tester.tap(disconnectButton);
    await tester.pumpAndSettle();
    expect(runtime.stopCalls, 1);
    expect(find.text('Status: disconnected'), findsOneWidget);
  });
}