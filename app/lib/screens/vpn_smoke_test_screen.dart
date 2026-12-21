import 'dart:async';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:material_ui/material_ui.dart';

import '../core/external_ip_checker.dart';

/// Temporary 4d smoke test screen for proving a real Android VPN tunnel on device.
///
/// Security & privacy invariants:
/// - Profile URI stays strictly in memory and is never persisted or logged.
/// - Displays ONLY real states from [ConnectionController.stateStream].
/// - Displays ONLY standardized [EngineErrorCode] values (never raw URI or native errors).
/// - External IP check runs strictly on manual user request via HTTPS (`api.ipify.org`).
class VpnSmokeTestScreen extends StatefulWidget {
  const VpnSmokeTestScreen({
    required this.controller,
    required this.syncState,
    required this.requestNotificationPermission,
    required this.ipChecker,
    this.uriParser,
    super.key,
  });

  final ConnectionController controller;
  final Future<EngineConnectionState> Function() syncState;
  final Future<bool> Function() requestNotificationPermission;
  final ExternalIpChecker ipChecker;
  final UriParser? uriParser;

  @override
  State<VpnSmokeTestScreen> createState() => _VpnSmokeTestScreenState();
}

class _VpnSmokeTestScreenState extends State<VpnSmokeTestScreen> {
  final TextEditingController _uriController = TextEditingController();
  late final UriParser _fallbackUriParser = UriParser();

  StreamSubscription<EngineConnectionState>? _stateSubscription;
  late EngineConnectionState _connectionState;

  bool _busy = false;
  bool _notificationPermissionChecked = false;
  bool _notificationPermissionDenied = false;

  EngineException? _lastUiError;

  bool _checkingIp = false;
  String? _ipBeforeVpn;
  String? _ipAfterVpn;
  String? _latestIp;
  ExternalIpCheckFailure? _ipCheckFailure;

  @override
  void initState() {
    super.initState();
    _connectionState = widget.controller.currentState;
    _stateSubscription = widget.controller.stateStream.listen((state) {
      if (!mounted) {
        return;
      }
      setState(() {
        _connectionState = state;
        if (state.status != EngineConnectionStatus.error) {
          _lastUiError = null;
        }
      });
    });
    unawaited(_syncInitialState());
  }

  @override
  void dispose() {
    unawaited(_stateSubscription?.cancel());
    _uriController.dispose();
    super.dispose();
  }

  Future<void> _syncInitialState() async {
    final synced = await widget.syncState();
    if (!mounted) {
      return;
    }
    setState(() {
      _connectionState = synced;
    });
  }

  Future<void> _handleConnect() async {
    if (_busy) {
      return;
    }

    final rawUri = _uriController.text.trim();
    if (rawUri.isEmpty) {
      setState(() {
        _lastUiError = const EngineException(
          EngineErrorCode.invalidUri,
          field: 'uri',
        );
      });
      return;
    }

    final Profile parsedProfile;
    try {
      final parser = widget.uriParser ?? _fallbackUriParser;
      parsedProfile = parser.parse(rawUri);
    } on EngineException catch (e) {
      setState(() {
        _lastUiError = e;
      });
      return;
    } catch (_) {
      setState(() {
        _lastUiError = const EngineException(
          EngineErrorCode.invalidUri,
          field: 'uri',
        );
      });
      return;
    }

    setState(() {
      _busy = true;
      _lastUiError = null;
    });

    try {
      if (!_notificationPermissionChecked) {
        final granted = await widget.requestNotificationPermission();
        _notificationPermissionChecked = true;
        if (mounted) {
          setState(() {
            _notificationPermissionDenied = !granted;
          });
        }
      }

      await widget.controller.connect(parsedProfile);
    } on EngineException catch (e) {
      if (mounted) {
        setState(() {
          _lastUiError = e;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _lastUiError = const EngineException(
            EngineErrorCode.runtimeStartFailed,
            field: 'runtime',
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _handleDisconnect() async {
    if (_busy) {
      return;
    }

    setState(() {
      _busy = true;
      _lastUiError = null;
    });

    try {
      await widget.controller.disconnect();
    } on EngineException catch (e) {
      if (mounted) {
        setState(() {
          _lastUiError = e;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _lastUiError = const EngineException(
            EngineErrorCode.runtimeStopFailed,
            field: 'runtime',
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _handleCheckExternalIp() async {
    if (_checkingIp) {
      return;
    }

    setState(() {
      _checkingIp = true;
      _ipCheckFailure = null;
    });

    try {
      final ip = await widget.ipChecker.fetchExternalIp();
      if (!mounted) {
        return;
      }
      setState(() {
        _latestIp = ip;
        if (_connectionState.status == EngineConnectionStatus.connected) {
          _ipAfterVpn = ip;
        } else if (_connectionState.status ==
            EngineConnectionStatus.disconnected) {
          _ipBeforeVpn = ip;
        }
      });
    } on ExternalIpCheckException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _ipCheckFailure = e.failure;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _ipCheckFailure = ExternalIpCheckFailure.networkError;
      });
    } finally {
      if (mounted) {
        setState(() {
          _checkingIp = false;
        });
      }
    }
  }

  String _formatErrorDisplay() {
    final uiError = _lastUiError;
    if (uiError != null) {
      final field = uiError.field;
      if (field != null && field.isNotEmpty) {
        return '${uiError.code.name} ($field)';
      }
      return uiError.code.name;
    }

    final stateError = _connectionState.errorCode;
    if (stateError != null) {
      return stateError.name;
    }
    return '-';
  }

  @override
  Widget build(BuildContext context) {
    final status = _connectionState.status;
    final canConnect = !_busy &&
        (status == EngineConnectionStatus.disconnected ||
            status == EngineConnectionStatus.error);
    final canDisconnect =
        !_busy && status != EngineConnectionStatus.disconnected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ELARABY VPN - 4d Smoke Test'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Temporary real-device tunnel verification screen. '
                'Profile URI stays in memory only and is never saved or logged.',
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Status: ${status.name}'),
                      const SizedBox(height: 4),
                      Text(
                        'Active Profile ID: ${_connectionState.activeProfileId ?? '-'}',
                      ),
                      const SizedBox(height: 4),
                      Text('Error Code: ${_formatErrorDisplay()}'),
                      if (_notificationPermissionDenied) ...<Widget>[
                        const SizedBox(height: 8),
                        const Text(
                          'Notification permission denied; VPN tunnel still operates without status notification.',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('profile_uri_input'),
                controller: _uriController,
                maxLines: 3,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Profile URI (vless / vmess / trojan / ss / hysteria2)',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    key: const Key('clear_uri_button'),
                    tooltip: 'Clear URI',
                    onPressed: _busy
                        ? null
                        : () {
                            _uriController.clear();
                            setState(() {
                              _lastUiError = null;
                            });
                          },
                    icon: const Icon(Icons.clear),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('connect_button'),
                      onPressed: canConnect ? _handleConnect : null,
                      child: const Text('Connect'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('disconnect_button'),
                      onPressed: canDisconnect ? _handleDisconnect : null,
                      child: const Text('Disconnect'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'External IP Verification (Manual HTTPS via api.ipify.org)',
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        key: const Key('check_ip_button'),
                        onPressed: _checkingIp ? null : _handleCheckExternalIp,
                        child: Text(
                          _checkingIp ? 'Checking IP...' : 'Check External IP',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('Before VPN: ${_ipBeforeVpn ?? '-'}'),
                      const SizedBox(height: 4),
                      Text('After VPN: ${_ipAfterVpn ?? '-'}'),
                      const SizedBox(height: 4),
                      Text('Latest IP: ${_latestIp ?? '-'}'),
                      if (_ipCheckFailure != null) ...<Widget>[
                        const SizedBox(height: 4),
                        Text('IP Check Status: ${_ipCheckFailure!.name}'),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}