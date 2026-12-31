import 'dart:async';

import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_info.dart';
import 'core/elaraby_app_controller.dart';
import 'l10n/app_localizations.dart';
import 'l10n/error_code_l10n.dart';
import 'screens/elaraby_shell.dart';
import 'theme/elaraby_theme.dart';

bool _thirdPartyLicensesRegistered = false;

/// Registers open-source license notices for native VPN core dependencies
/// (`libXray` and `Xray-core`) once per process.
void registerThirdPartyLicenses() {
  if (_thirdPartyLicensesRegistered) return;
  _thirdPartyLicensesRegistered = true;

  LicenseRegistry.addLicense(() {
    return Stream<LicenseEntry>.fromIterable(const <LicenseEntry>[
      LicenseEntryWithLineBreaks(
        <String>['libXray'],
        'MIT License\n\n'
        'ELARABY VPN bundles Android native bindings from libXray.\n'
        'Distributed under the terms of the MIT License.',
      ),
      LicenseEntryWithLineBreaks(
        <String>['Xray-core'],
        'Mozilla Public License Version 2.0 (MPL-2.0)\n\n'
        'ELARABY VPN uses Xray-core (v26.11.9) as its underlying VPN protocol '
        'engine on Android (via libXray) and Windows (official Xray-core '
        'binary).\n'
        'Source: https://github.com/XTLS/Xray-core\n'
        'Distributed under the terms of the Mozilla Public License 2.0.',
      ),
      LicenseEntryWithLineBreaks(
        <String>['Wintun'],
        'GNU General Public License Version 2.0 (GPL-2.0)\n\n'
        'ELARABY VPN bundles the official signed Wintun driver (v0.14.1, '
        'amd64) by WireGuard LLC for Windows TUN mode.\n'
        'Source: https://www.wintun.net/\n'
        'Distributed under the terms of the GNU General Public License v2.0.',
      ),
    ]);
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerThirdPartyLicenses();
  runApp(const ElarabyApp());
}

/// Root ELARABY VPN application widget.
///
/// In production, creates and initializes the default [ElarabyAppController]
/// wired to Android Keystore, encrypted local storage, and the native Xray
/// runtime. Tests may inject an in-memory [controller] to avoid real I/O.
class ElarabyApp extends StatefulWidget {
  const ElarabyApp({
    super.key,
    this.controller,
    this.controllerFactory,
    this.readClipboard,
  });

  final ElarabyAppController? controller;
  final Future<ElarabyAppController> Function()? controllerFactory;
  final Future<String?> Function()? readClipboard;

  @override
  State<ElarabyApp> createState() => _ElarabyAppState();
}

class _ElarabyAppState extends State<ElarabyApp> {
  ElarabyAppController? _controller;
  bool _ownsController = false;
  bool _isBootstrapping = false;
  bool _disposed = false;
  EngineErrorCode? _bootstrapError;

  @override
  void initState() {
    super.initState();
    registerThirdPartyLicenses();
    final injected = widget.controller;
    if (injected != null) {
      _attachController(injected, owns: false);
    } else {
      unawaited(_bootstrap());
    }
  }

  @override
  void didUpdateWidget(covariant ElarabyApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _detachController();
      final next = widget.controller;
      if (next != null) {
        _attachController(next, owns: false);
      } else {
        unawaited(_bootstrap());
      }
    }
  }

  void _attachController(
    ElarabyAppController controller, {
    required bool owns,
  }) {
    _controller = controller;
    _ownsController = owns;
    _controller!.addListener(_onControllerChanged);
  }

  void _detachController() {
    final existing = _controller;
    if (existing == null) return;
    existing.removeListener(_onControllerChanged);
    if (_ownsController) {
      existing.dispose();
    }
    _controller = null;
    _ownsController = false;
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _bootstrap() async {
    if (_isBootstrapping || _disposed) return;

    setState(() {
      _isBootstrapping = true;
      _bootstrapError = null;
    });

    ElarabyAppController? created;
    try {
      final factory =
          widget.controllerFactory ?? ElarabyAppController.createDefault;
      created = await factory();
      if (_disposed || !mounted) {
        created.dispose();
        return;
      }

      await created.initialize();
      if (_disposed || !mounted) {
        created.dispose();
        return;
      }

      setState(() {
        _attachController(created!, owns: true);
        _isBootstrapping = false;
      });
    } on EngineException catch (e) {
      created?.dispose();
      if (!mounted) return;
      setState(() {
        _bootstrapError = e.code;
        _isBootstrapping = false;
      });
    } catch (_) {
      created?.dispose();
      if (!mounted) return;
      setState(() {
        _bootstrapError = EngineErrorCode.storageReadFailed;
        _isBootstrapping = false;
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _detachController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    return MaterialApp(
      onGenerateTitle: (BuildContext context) =>
          AppLocalizations.of(context)?.appTitle ?? AppInfo.appName,
      debugShowCheckedModeBanner: false,
      theme: ElarabyTheme.light(),
      darkTheme: ElarabyTheme.dark(),
      themeMode: controller?.themeMode ?? ThemeMode.dark,
      locale: controller?.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: _buildHome(controller),
    );
  }

  Widget _buildHome(ElarabyAppController? controller) {
    if (controller != null) {
      return ElarabyShell(
        controller: controller,
        readClipboard: widget.readClipboard,
      );
    }

    if (_bootstrapError != null) {
      return _BootstrapErrorView(
        errorCode: _bootstrapError!,
        onRetry: _bootstrap,
      );
    }

    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _BootstrapErrorView extends StatelessWidget {
  const _BootstrapErrorView({required this.errorCode, required this.onRetry});

  final EngineErrorCode errorCode;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.appTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Icon(Icons.error_outline, size: 48, color: colorScheme.error),
                const SizedBox(height: 16),
                Text(
                  l10n.localizeEngineError(errorCode),
                  style: theme.textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.actionRefresh),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
