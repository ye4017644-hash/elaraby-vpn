import 'dart:async';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/main.dart';
import 'package:elaraby_app/screens/elaraby_shell.dart';
import 'package:elaraby_app/screens/home_screen.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'ElarabyApp renders ElarabyShell and HomeScreen with injected in-memory controller',
    (WidgetTester tester) async {
      final keyManager = StorageKeyManager(
        wrappedKeyStore: AtomicFileStore('in_memory_unused.key'),
        keyWrapper: _FakeKeyWrapper(),
      );
      final vaultRepository = EncryptedVaultRepository(
        vaultStore: AtomicFileStore('in_memory_unused.enc'),
        keyManager: keyManager,
      );
      final localeStore = AppLocaleStore(
        store: AtomicFileStore('in_memory_unused_locale.json'),
      );
      final themeStore = AppThemeStore(
        store: AtomicFileStore('in_memory_unused_theme.txt'),
      );
      final connectionController = ConnectionController(
        runtime: _FakeVpnRuntime(),
        configBuilder: const AndroidXrayConfigBuilder(),
      );

      final controller = _InMemoryBootstrapController(
        vaultRepository: vaultRepository,
        localeStore: localeStore,
        themeStore: themeStore,
        connectionController: connectionController,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(ElarabyApp(controller: controller));
      await tester.pump();

      expect(find.byType(ElarabyShell), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(ElarabyShell.navigationBarKey), findsOneWidget);
      expect(
        controller.connectionState.status,
        EngineConnectionStatus.disconnected,
      );
    },
  );
}

class _InMemoryBootstrapController extends ElarabyAppController {
  _InMemoryBootstrapController({
    required super.vaultRepository,
    required super.localeStore,
    required super.themeStore,
    required super.connectionController,
  });

  final EngineConnectionState _state = EngineConnectionState.disconnected();

  @override
  bool get isInitialized => true;

  @override
  List<Profile> get profiles => const <Profile>[];

  @override
  List<Subscription> get subscriptions => const <Subscription>[];

  @override
  String? get activeProfileId => null;

  @override
  Profile? get activeProfile => null;

  @override
  List<Profile> get manualProfiles => const <Profile>[];

  @override
  EngineConnectionState get connectionState => _state;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}
}

class _FakeKeyWrapper implements StorageKeyWrapper {
  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    validateStorageKeyLength(rawKey);
    return Uint8List.fromList(
      rawKey.map((b) => b ^ 0x5A).toList(growable: false),
    );
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    validateStorageKeyLength(wrappedKey);
    return Uint8List.fromList(
      wrappedKey.map((b) => b ^ 0x5A).toList(growable: false),
    );
  }
}

class _FakeVpnRuntime implements VpnRuntime {
  final StreamController<EngineConnectionState> _controller =
      StreamController<EngineConnectionState>.broadcast();

  final EngineConnectionState _state = EngineConnectionState.disconnected();

  @override
  EngineConnectionState get currentState => _state;

  @override
  Stream<EngineConnectionState> get stateStream => _controller.stream;

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}