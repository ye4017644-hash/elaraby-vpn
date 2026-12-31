import 'package:elaraby_engine/models/models.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/elaraby_app_controller.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_code_l10n.dart';
import '../theme/elaraby_theme.dart';
import '../widgets/elaraby_logo.dart';
import '../widgets/ltr_text.dart';

/// Full Settings screen for ELARABY VPN:
/// - Language selection (`en`, `ar`, `ru`) with immediate RTL/LTR switching
/// - Appearance selection (`dark`, `light`, `system`)
/// - Encrypted app-scoped subscription device ID opt-in and reset flow
/// - Privacy & local encrypted storage summary
/// - Open-source license notices (`showLicensePage`)
/// - About section with synchronized app version
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  static const Key languageSelectorKey = Key('settings_language_selector');
  static const Key themeSelectorKey = Key('settings_theme_selector');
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
  static const Key licensesButtonKey = Key('settings_licenses_button');
  static const Key aboutVersionKey = Key('settings_about_version');
  static const Key errorBannerKey = Key('settings_error_banner');

  final ElarabyAppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isUpdating = false;
  EngineErrorCode? _errorCode;

  String _resolvedLocaleCode(BuildContext context) {
    final savedCode = widget.controller.locale?.languageCode.toLowerCase();
    if (savedCode != null &&
        ElarabyAppController.supportedLocaleCodes.contains(savedCode)) {
      return savedCode;
    }
    final activeCode = Localizations.localeOf(context).languageCode
        .toLowerCase();
    if (ElarabyAppController.supportedLocaleCodes.contains(activeCode)) {
      return activeCode;
    }
    return 'en';
  }

  Future<void> _handleLocaleSelected(String code) async {
    if (_isUpdating) return;

    setState(() {
      _isUpdating = true;
      _errorCode = null;
    });

    try {
      await widget.controller.setLocale(Locale(code));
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

  Future<void> _handleThemeSelected(ThemeMode mode) async {
    if (_isUpdating) return;

    setState(() {
      _isUpdating = true;
      _errorCode = null;
    });

    try {
      await widget.controller.setThemeMode(mode);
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

  Future<void> _handleToggleDeviceId(bool enabled) async {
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

  Future<void> _handleResetDeviceIdPressed() async {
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

  void _openLicensePage() {
    showLicensePage(
      context: context,
      applicationName: AppInfo.appName,
      applicationVersion: AppInfo.version,
      applicationIcon: const Padding(
        padding: EdgeInsets.only(top: 12),
        child: ElarabyLogo(size: 48, showGlow: true),
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context,
    String title,
    IconData icon,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final canEditPreferences = !_isUpdating && !widget.controller.isBusy;
        final canEditDeviceId =
            canEditPreferences && widget.controller.isDeviceIdAvailable;
        final selectedLocaleCode = _resolvedLocaleCode(context);

        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsTitle)),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: <Widget>[
              if (_errorCode != null) ...<Widget>[
                Container(
                  key: SettingsScreen.errorBannerKey,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: tokens.errorAccent.withAlpha(110),
                    ),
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
                const SizedBox(height: 16),
              ],
              _buildSectionHeader(
                context,
                l10n.settingsLanguageTitle,
                Icons.language,
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SegmentedButton<String>(
                    key: SettingsScreen.languageSelectorKey,
                    showSelectedIcon: false,
                    segments: <ButtonSegment<String>>[
                      ButtonSegment<String>(
                        value: 'en',
                        label: Text(l10n.settingsLanguageEnglish),
                      ),
                      ButtonSegment<String>(
                        value: 'ar',
                        label: Text(l10n.settingsLanguageArabic),
                      ),
                      ButtonSegment<String>(
                        value: 'ru',
                        label: Text(l10n.settingsLanguageRussian),
                      ),
                    ],
                    selected: <String>{selectedLocaleCode},
                    onSelectionChanged: canEditPreferences
                        ? (Set<String> selection) {
                            if (selection.isNotEmpty) {
                              _handleLocaleSelected(selection.first);
                            }
                          }
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader(
                context,
                l10n.settingsThemeTitle,
                Icons.palette_outlined,
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SegmentedButton<ThemeMode>(
                    key: SettingsScreen.themeSelectorKey,
                    showSelectedIcon: false,
                    segments: <ButtonSegment<ThemeMode>>[
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.dark,
                        label: Text(l10n.settingsThemeDark),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.light,
                        label: Text(l10n.settingsThemeLight),
                      ),
                      ButtonSegment<ThemeMode>(
                        value: ThemeMode.system,
                        label: Text(l10n.settingsThemeSystem),
                      ),
                    ],
                    selected: <ThemeMode>{widget.controller.themeMode},
                    onSelectionChanged: canEditPreferences
                        ? (Set<ThemeMode> selection) {
                            if (selection.isNotEmpty) {
                              _handleThemeSelected(selection.first);
                            }
                          }
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader(
                context,
                l10n.settingsDeviceIdTitle,
                Icons.fingerprint,
              ),
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SwitchListTile(
                      key: SettingsScreen.deviceIdSwitchKey,
                      value: widget.controller.sendDeviceIdWithSubscriptions,
                      onChanged: canEditDeviceId ? _handleToggleDeviceId : null,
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
                        onPressed: canEditDeviceId
                            ? _handleResetDeviceIdPressed
                            : null,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.settingsDeviceIdResetButton),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader(
                context,
                l10n.settingsPrivacyTitle,
                Icons.verified_user_outlined,
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.settingsPrivacySummary,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.settingsPrivacyDetails,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader(
                context,
                l10n.settingsLicensesTitle,
                Icons.description_outlined,
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        l10n.settingsLicensesSummary,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: SettingsScreen.licensesButtonKey,
                        onPressed: _openLicensePage,
                        icon: const Icon(Icons.article_outlined),
                        label: Text(l10n.settingsLicensesViewAll),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader(
                context,
                l10n.settingsAboutTitle,
                Icons.info_outline,
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const ElarabyLogo(size: 36, showGlow: true),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              l10n.appTitle,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: LtrText(
                              'v${AppInfo.version}',
                              key: SettingsScreen.aboutVersionKey,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${l10n.settingsAboutVersionLabel}: ${AppInfo.version}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.settingsAboutDescription,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
              ),
            ),
          ),
        );
      },
    );
  }
}
