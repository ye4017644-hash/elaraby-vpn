import 'package:elaraby_engine/models/models.dart';
import 'package:material_ui/material_ui.dart';

import '../core/elaraby_app_controller.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_code_l10n.dart';
import '../theme/elaraby_theme.dart';
import '../widgets/elaraby_logo.dart';
import '../widgets/ltr_text.dart';
import '../widgets/protocol_summary.dart';
import '../widgets/smart_import_sheet.dart';

/// Primary VPN home screen reflecting real [EngineConnectionState] from
/// [ElarabyAppController], with active profile display and standardized
/// zero-leakage error reporting.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    this.onOpenProfiles,
    this.readClipboard,
  });

  static const Key statusLabelKey = Key('home_status_label');
  static const Key connectButtonKey = Key('home_connect_button');
  static const Key errorBannerKey = Key('home_error_banner');
  static const Key activeProfileCardKey = Key('home_active_profile_card');
  static const Key noProfileCardKey = Key('home_no_profile_card');
  static const Key importButtonKey = Key('home_import_button');
  static const Key openProfilesButtonKey = Key('home_open_profiles_button');

  final ElarabyAppController controller;
  final VoidCallback? onOpenProfiles;
  final Future<String?> Function()? readClipboard;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _connectedNeon = Color(0xFF10B981);
  static const Color _transitionNeon = Color(0xFFF59E0B);

  bool _errorBannerDismissed = false;
  bool _isPrimaryPressed = false;
  EngineConnectionStatus? _lastObservedStatus;
  EngineErrorCode? _lastObservedEngineError;

  void _syncDismissalState(ElarabyAppController controller) {
    final status = controller.connectionState.status;
    final engineError =
        controller.connectionState.errorCode ?? controller.lastEngineError;
    if (status != _lastObservedStatus ||
        engineError != _lastObservedEngineError) {
      _lastObservedStatus = status;
      _lastObservedEngineError = engineError;
      _errorBannerDismissed = false;
    }
  }

  String? _resolveErrorMessage(
    AppLocalizations l10n,
    ElarabyAppController controller,
  ) {
    if (controller.connectionState.status == EngineConnectionStatus.connected) {
      return null;
    }
    if (_errorBannerDismissed) {
      return null;
    }

    final engineError =
        controller.connectionState.errorCode ?? controller.lastEngineError;
    if (engineError != null) {
      return l10n.localizeEngineError(engineError);
    }

    final fetchError = controller.lastFetchError;
    if (fetchError != null) {
      return l10n.localizeFetchError(fetchError);
    }

    return null;
  }

  Future<void> _handlePrimaryAction() async {
    if (_errorBannerDismissed) {
      setState(() {
        _errorBannerDismissed = false;
      });
    }

    final status = widget.controller.connectionState.status;
    if (status == EngineConnectionStatus.connected) {
      await widget.controller.disconnect();
    } else if (status == EngineConnectionStatus.disconnected ||
        status == EngineConnectionStatus.error) {
      await widget.controller.connect();
    }
  }

  void _handleDismissError() {
    widget.controller.clearErrors();
    setState(() {
      _errorBannerDismissed = true;
    });
  }

  Future<void> _openImportSheet() async {
    final outcome = await SmartImportSheet.show(
      context,
      controller: widget.controller,
      readClipboard: widget.readClipboard,
    );
    if (!mounted || outcome == null) return;

    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    final message = switch (outcome) {
      ProfileImportOutcome() => l10n.importProfileSaved,
      SubscriptionImportOutcome(:final result) => l10n.importSubscriptionSaved(
        result.importedCount,
      ),
    };

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _statusLabel(AppLocalizations l10n, EngineConnectionStatus status) {
    return switch (status) {
      EngineConnectionStatus.disconnected => l10n.homeStatusDisconnected,
      EngineConnectionStatus.connecting => l10n.homeStatusConnecting,
      EngineConnectionStatus.connected => l10n.homeStatusConnected,
      EngineConnectionStatus.disconnecting => l10n.homeStatusDisconnecting,
      EngineConnectionStatus.error => l10n.homeStatusError,
    };
  }

  void _setPrimaryPressed(bool pressed) {
    if (_isPrimaryPressed == pressed) return;
    setState(() {
      _isPrimaryPressed = pressed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        _syncDismissalState(widget.controller);

        final connectionState = widget.controller.connectionState;
        final status = connectionState.status;
        final activeProfile = widget.controller.activeProfile;
        final errorMessage = _resolveErrorMessage(l10n, widget.controller);

        final isTransitioning =
            status == EngineConnectionStatus.connecting ||
            status == EngineConnectionStatus.disconnecting;
        final isConnected = status == EngineConnectionStatus.connected;
        final canTapPrimary =
            !isTransitioning && (isConnected || activeProfile != null);

        final (
          Color pillBg,
          Color pillFg,
          IconData statusIcon,
          Color glowColor,
          double glowIntensity,
        ) = switch (status) {
          EngineConnectionStatus.connected => (
            _connectedNeon.withAlpha(32),
            _connectedNeon,
            Icons.shield_outlined,
            _connectedNeon,
            1.0,
          ),
          EngineConnectionStatus.connecting ||
          EngineConnectionStatus.disconnecting => (
            colorScheme.tertiaryContainer,
            colorScheme.onTertiaryContainer,
            Icons.sync,
            _transitionNeon,
            0.75,
          ),
          EngineConnectionStatus.error => (
            colorScheme.errorContainer,
            colorScheme.onErrorContainer,
            Icons.error_outline,
            tokens.errorAccent,
            0.65,
          ),
          EngineConnectionStatus.disconnected => (
            colorScheme.surfaceContainerHighest,
            colorScheme.onSurfaceVariant,
            Icons.shield_outlined,
            tokens.accent,
            activeProfile != null ? 0.45 : 0.0,
          ),
        };

        final primaryButtonLabel = switch (status) {
          EngineConnectionStatus.connected => l10n.homeDisconnect,
          EngineConnectionStatus.connecting => l10n.homeStatusConnecting,
          EngineConnectionStatus.disconnecting => l10n.homeStatusDisconnecting,
          EngineConnectionStatus.disconnected ||
          EngineConnectionStatus.error => l10n.homeConnect,
        };

        final buttonShadows = glowIntensity > 0
            ? tokens.glowFor(glowColor, intensity: glowIntensity)
            : const <BoxShadow>[];

        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const ElarabyLogo(size: 26),
                const SizedBox(width: 10),
                Text(l10n.appTitle),
              ],
            ),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: <Widget>[
                if (errorMessage != null) ...<Widget>[
                  _HomeErrorBanner(
                    message: errorMessage,
                    onDismiss: _handleDismissError,
                  ),
                  const SizedBox(height: 16),
                ],
                Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: glowColor.withAlpha(isConnected ? 120 : 60),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(statusIcon, size: 18, color: pillFg),
                        const SizedBox(width: 8),
                        Text(
                          _statusLabel(l10n, status),
                          key: HomeScreen.statusLabelKey,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: pillFg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Center(
                  child: Listener(
                    onPointerDown: canTapPrimary
                        ? (_) => _setPrimaryPressed(true)
                        : null,
                    onPointerUp: (_) => _setPrimaryPressed(false),
                    onPointerCancel: (_) => _setPrimaryPressed(false),
                    child: AnimatedScale(
                      scale: _isPrimaryPressed && canTapPrimary ? 0.96 : 1.0,
                      duration: const Duration(milliseconds: 120),
                      curve: Curves.easeOutCubic,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: glowColor.withAlpha(
                              isConnected ? 180 : (canTapPrimary ? 95 : 40),
                            ),
                            width: isConnected ? 2.0 : 1.5,
                          ),
                          boxShadow: buttonShadows,
                        ),
                        child: SizedBox(
                          width: 196,
                          height: 196,
                          child: FilledButton(
                            key: HomeScreen.connectButtonKey,
                            onPressed: canTapPrimary
                                ? _handlePrimaryAction
                                : null,
                            style: FilledButton.styleFrom(
                              shape: const CircleBorder(),
                              backgroundColor: isConnected
                                  ? colorScheme.errorContainer
                                  : colorScheme.primary,
                              foregroundColor: isConnected
                                  ? colorScheme.onErrorContainer
                                  : colorScheme.onPrimary,
                              padding: const EdgeInsets.all(20),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  child: isTransitioning
                                      ? SizedBox(
                                          key: const ValueKey<String>(
                                            'home_primary_spinner',
                                          ),
                                          width: 36,
                                          height: 36,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 3,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        )
                                      : Icon(
                                          Icons.power_settings_new_rounded,
                                          key: ValueKey<bool>(isConnected),
                                          size: 44,
                                          color: canTapPrimary
                                              ? (isConnected
                                                    ? colorScheme
                                                          .onErrorContainer
                                                    : colorScheme.onPrimary)
                                              : colorScheme.onSurfaceVariant,
                                        ),
                                ),
                                const SizedBox(height: 12),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: Text(
                                    primaryButtonLabel,
                                    key: ValueKey<String>(primaryButtonLabel),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: canTapPrimary
                                              ? (isConnected
                                                    ? colorScheme
                                                          .onErrorContainer
                                                    : colorScheme.onPrimary)
                                              : colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                if (activeProfile != null)
                  _ActiveProfileCard(
                    profile: activeProfile,
                    isConnected: isConnected,
                    onTap: widget.onOpenProfiles,
                  )
                else
                  _NoActiveProfileCard(
                    onImport: _openImportSheet,
                    onOpenProfiles: widget.onOpenProfiles,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ActiveProfileCard extends StatelessWidget {
  const _ActiveProfileCard({
    required this.profile,
    required this.isConnected,
    required this.onTap,
  });

  final Profile profile;
  final bool isConnected;
  final VoidCallback? onTap;

  static const Color _connectedBorder = Color(0xFF10B981);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);

    final borderColor = isConnected
        ? _connectedBorder.withAlpha(135)
        : tokens.accent.withAlpha(70);

    return Card(
      key: HomeScreen.activeProfileCardKey,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor, width: 1.2),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.homeActiveProfileLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: isConnected
                            ? _connectedBorder
                            : colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      profile.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        ProtocolSummaryBadge(
                          profile: profile,
                          compact: true,
                          accentColor: isConnected ? _connectedBorder : null,
                        ),
                        LtrText(
                          '${profile.server}:${profile.port}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoActiveProfileCard extends StatelessWidget {
  const _NoActiveProfileCard({
    required this.onImport,
    required this.onOpenProfiles,
  });

  final VoidCallback onImport;
  final VoidCallback? onOpenProfiles;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      key: HomeScreen.noProfileCardKey,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.homeNoProfileSelected,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.homeSelectProfileHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.icon(
                  key: HomeScreen.importButtonKey,
                  onPressed: onImport,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.profilesImportButton),
                ),
                if (onOpenProfiles != null)
                  OutlinedButton.icon(
                    key: HomeScreen.openProfilesButtonKey,
                    onPressed: onOpenProfiles,
                    icon: const Icon(Icons.dns_outlined),
                    label: Text(l10n.homeGoToProfiles),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeErrorBanner extends StatelessWidget {
  const _HomeErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);

    return Container(
      key: HomeScreen.errorBannerKey,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.errorAccent.withAlpha(110)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.error_outline,
            size: 20,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onErrorContainer,
              ),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            tooltip: l10n.actionClose,
            icon: Icon(
              Icons.close,
              size: 18,
              color: colorScheme.onErrorContainer,
            ),
          ),
        ],
      ),
    );
  }
}
