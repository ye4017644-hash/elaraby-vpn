import 'package:elaraby_engine/models/models.dart';
import 'package:material_ui/material_ui.dart';

import '../core/elaraby_app_controller.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_code_l10n.dart';

/// Settings screen for Phase A: manages only the encrypted app-scoped device ID
/// opt-in consent toggle and reset confirmation flow.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  static const Key deviceIdSwitchKey = Key('settings_device_id_switch');
  static const Key resetDeviceIdButtonKey = Key(
    'settings_reset_device_id_button',
  );
  static const Key resetConfirmButtonKey = Key(
    'settings_reset_device_id_confirm',
  );
  static const Key resetCancelButtonKey = Key(
    'settings_reset_device_id_cancel',
  );
  static const Key errorBannerKey = Key('settings_error_banner');

  final ElarabyAppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isUpdating = false;
  EngineErrorCode? _errorCode;

  Future<void> _handleToggle(bool enabled) async {
    if (_isUpdating) return;

    setState(() {
      _isUpdating = true;
      _errorCode = null;
    });

    try {
      await widget.controller.setSendDeviceIdWithSubscriptions(enabled);
    } on EngineException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorCode = e.code;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorCode = EngineErrorCode.storageWriteFailed;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUpdating = false;
        });
      }
    }
  }

  Future<void> _handleResetPressed() async {
    if (_isUpdating) return;

    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(l10n.settingsDeviceIdResetTitle),
          content: Text(l10n.settingsDeviceIdResetMessage),
          actions: <Widget>[
            TextButton(
              key: SettingsScreen.resetCancelButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.actionCancel),
            ),
            FilledButton(
              key: SettingsScreen.resetConfirmButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.settingsDeviceIdResetConfirm),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isUpdating = true;
      _errorCode = null;
    });

    try {
      await widget.controller.resetDeviceId();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.settingsDeviceIdResetSuccess)),
      );
    } on EngineException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorCode = e.code;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorCode = EngineErrorCode.storageWriteFailed;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUpdating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final canInteract =
            !_isUpdating &&
            !widget.controller.isBusy &&
            widget.controller.isDeviceIdAvailable;

        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsTitle)),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  l10n.settingsDeviceIdTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colorScheme.primary,
                  ),
                ),
              ),
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SwitchListTile(
                      key: SettingsScreen.deviceIdSwitchKey,
                      value: widget.controller.sendDeviceIdWithSubscriptions,
                      onChanged: canInteract ? _handleToggle : null,
                      title: Text(l10n.settingsDeviceIdToggleTitle),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(l10n.settingsDeviceIdToggleSubtitle),
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: OutlinedButton.icon(
                        key: SettingsScreen.resetDeviceIdButtonKey,
                        onPressed: canInteract ? _handleResetPressed : null,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.settingsDeviceIdResetButton),
                      ),
                    ),
                  ],
                ),
              ),
              if (_errorCode != null) ...<Widget>[
                const SizedBox(height: 16),
                Container(
                  key: SettingsScreen.errorBannerKey,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.error_outline,
                        size: 20,
                        color: colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.localizeEngineError(_errorCode!),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
