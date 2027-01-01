import 'dart:async';
import 'dart:io';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:material_ui/material_ui.dart';

import '../core/elaraby_app_controller.dart';
import '../core/server_latency_tester.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_code_l10n.dart';
import '../theme/elaraby_theme.dart';
import '../widgets/elaraby_logo.dart';
import '../widgets/latency_badge.dart';
import '../widgets/ltr_text.dart';
import '../widgets/new_year_sparkle_ring.dart';
import '../widgets/profile_name_text.dart';
import '../widgets/protocol_summary.dart';
import '../widgets/smart_import_sheet.dart';

/// Primary VPN home screen reflecting real [EngineConnectionState] from
/// [ElarabyAppController], with active profile display, real connection
/// duration, subscription usage, quick server switching, real TCP latency
/// badges, and standardized zero-leakage error reporting.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    this.onOpenProfiles,
    this.readClipboard,
    this.clock,
  });

  static const Key statusLabelKey = Key('home_status_label');
  static const Key windowsModeSwitcherKey = Key('home_windows_mode_switcher');
  static const Key connectionDurationKey = Key('home_connection_duration');
  static const Key connectButtonKey = Key('home_connect_button');
  static const Key errorBannerKey = Key('home_error_banner');
  static const Key activeProfileCardKey = Key('home_active_profile_card');
  static const Key noProfileCardKey = Key('home_no_profile_card');
  static const Key importButtonKey = Key('home_import_button');
  static const Key openProfilesButtonKey = Key('home_open_profiles_button');
  static const Key serversSectionKey = Key('home_servers_section');
  static const Key testAllLatenciesButtonKey = Key('home_test_all_latencies');
  static const Key refreshSubscriptionsButtonKey = Key(
    'home_refresh_subscriptions',
  );
  static const Key subscriptionUsageKey = Key('home_subscription_usage');

  static Key quickServerRowKey(String id) => Key('home_server_row_$id');
  static Key quickServerLatencyKey(String id) => Key('home_server_latency_$id');

  final ElarabyAppController controller;
  final VoidCallback? onOpenProfiles;
  final Future<String?> Function()? readClipboard;
  final DateTime Function()? clock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _transitionNeon = Color(0xFFF59E0B);

  bool _errorBannerDismissed = false;
  bool _isPrimaryPressed = false;
  bool _isRefreshingSubscriptions = false;
  EngineConnectionStatus? _lastObservedStatus;
  EngineErrorCode? _lastObservedEngineError;
  Timer? _durationTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncDurationTimer);
    _syncDurationTimer();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncDurationTimer);
      widget.controller.addListener(_syncDurationTimer);
      _syncDurationTimer();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncDurationTimer);
    _durationTimer?.cancel();
    _durationTimer = null;
    super.dispose();
  }

  void _syncDurationTimer() {
    final state = widget.controller.connectionState;
    final shouldTick =
        state.status == EngineConnectionStatus.connected &&
        state.connectedAt != null;

    if (shouldTick) {
      _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } else {
      _durationTimer?.cancel();
      _durationTimer = null;
    }
  }

  String _formatConnectionDuration(DateTime connectedAt) {
    final elapsed = DateTime.now().toUtc().difference(connectedAt);
    final totalSeconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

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

  Future<void> _handleSelectWindowsMode(WindowsConnectionMode mode) async {
    if (mode == widget.controller.windowsConnectionMode) return;

    if (mode == WindowsConnectionMode.tun && !widget.controller.isWindowsAdmin) {
      final l10n = AppLocalizations.of(context)!;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: Text(l10n.windowsTunAdminTitle),
            content: Text(l10n.windowsTunAdminMessage),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.windowsTunRelaunchAction),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
      final relaunched = await widget.controller.relaunchWindowsAsAdminForTun();
      if (relaunched) {
        exit(0);
      }
      return;
    }

    await widget.controller.setWindowsConnectionMode(mode);
  }

  void _handleDismissError() {
    widget.controller.clearErrors();
    setState(() {
      _errorBannerDismissed = true;
    });
  }

  Future<void> _handleQuickSelectProfile(Profile profile) async {
    if (profile.id == widget.controller.activeProfileId) return;
    if (_errorBannerDismissed) {
      setState(() {
        _errorBannerDismissed = false;
      });
    }
    try {
      await widget.controller.selectActiveProfile(profile.id);
    } on EngineException {
      // Controller already records and notifies standardized error code.
    } catch (_) {
      // Handled safely without leaking raw exceptions.
    }
  }

  Future<void> _handleToggleLatencyTest() async {
    if (widget.controller.isTestingLatencies) {
      widget.controller.cancelLatencyTests();
    } else {
      await widget.controller.testAllProfileLatencies();
    }
  }

  Future<void> _handleRefreshSubscriptions() async {
    if (_isRefreshingSubscriptions) return;
    setState(() {
      _isRefreshingSubscriptions = true;
      _errorBannerDismissed = false;
    });
    try {
      final result = await widget.controller.refreshAllSubscriptions();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: LtrText('${result.succeededCount}/${result.totalCount}'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshingSubscriptions = false;
        });
      }
    }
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
      JsonConfigImportOutcome(:final result) =>
        result.importedCount == 1
            ? l10n.importProfileSaved
            : l10n.importSubscriptionSaved(result.importedCount),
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

  Widget _smoothSwitcherTransition(Widget child, Animation<double> animation) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);
    final connectedAccent = tokens.connectedAccent;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        _syncDismissalState(widget.controller);

        final connectionState = widget.controller.connectionState;
        final status = connectionState.status;
        final connectedAt = connectionState.connectedAt;
        final activeProfile = widget.controller.activeProfile;
        final profiles = widget.controller.profiles;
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
            connectedAccent.withAlpha(32),
            connectedAccent,
            Icons.shield_outlined,
            connectedAccent,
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

        final disconnectBg = colorScheme.surfaceContainerHigh;
        final disconnectFg = colorScheme.error;
        final connectBg = tokens.isDark
            ? const Color(0xFF13223D)
            : tokens.accent;
        final connectFg = tokens.isDark
            ? const Color(0xFFE2E8F0)
            : colorScheme.onPrimary;
        final connectIconColor = tokens.isDark
            ? const Color(0xFF60A5FA)
            : colorScheme.onPrimary;
        final viewportWidth = MediaQuery.sizeOf(context).width;
        final isWideLayout = viewportWidth >= 920;
        final showInlineAppBar = viewportWidth < 920;
        final double connectButtonSize = isWideLayout ? 168 : 184;

        final Widget? windowsModeSwitcher =
            widget.controller.supportsWindowsConnectionMode
            ? Center(
                child: SegmentedButton<WindowsConnectionMode>(
                  key: HomeScreen.windowsModeSwitcherKey,
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    selectedBackgroundColor: tokens.accent.withAlpha(
                      tokens.isDark ? 44 : 28,
                    ),
                    selectedForegroundColor: tokens.isDark
                        ? const Color(0xFF93C5FD)
                        : tokens.accent,
                    backgroundColor: tokens.elevatedSurface.withAlpha(
                      tokens.isDark ? 175 : 255,
                    ),
                    foregroundColor: colorScheme.onSurfaceVariant,
                    side: BorderSide(color: tokens.subtleBorder, width: 1),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  segments: const <ButtonSegment<WindowsConnectionMode>>[
                    ButtonSegment<WindowsConnectionMode>(
                      value: WindowsConnectionMode.systemProxy,
                      label: Text('System Proxy'),
                    ),
                    ButtonSegment<WindowsConnectionMode>(
                      value: WindowsConnectionMode.tun,
                      label: Text('TUN'),
                      icon: Icon(Icons.admin_panel_settings_outlined, size: 15),
                    ),
                  ],
                  selected: <WindowsConnectionMode>{
                    widget.controller.windowsConnectionMode,
                  },
                  onSelectionChanged: isTransitioning
                      ? null
                      : (Set<WindowsConnectionMode> selection) {
                          if (selection.isNotEmpty) {
                            unawaited(
                              _handleSelectWindowsMode(selection.first),
                            );
                          }
                        },
                ),
              )
            : null;

        final primaryColumnChildren = <Widget>[
          if (errorMessage != null) ...<Widget>[
            _HomeErrorBanner(
              message: errorMessage,
              onDismiss: _handleDismissError,
            ),
            const SizedBox(height: 16),
          ],
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeInOutCubic,
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: glowColor.withAlpha(isConnected ? 115 : 55),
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
          if (isConnected && connectedAt != null) ...<Widget>[
            const SizedBox(height: 8),
            Center(
              child: LtrText(
                _formatConnectionDuration(connectedAt),
                key: HomeScreen.connectionDurationKey,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: connectedAccent,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
          SizedBox(height: isWideLayout ? 18 : 24),
          Center(
            child: NewYearSparkleRing(
              active: isConnected,
              clock: widget.clock,
              child: Listener(
                onPointerDown: canTapPrimary
                    ? (_) => _setPrimaryPressed(true)
                    : null,
                onPointerUp: (_) => _setPrimaryPressed(false),
                onPointerCancel: (_) => _setPrimaryPressed(false),
                child: AnimatedScale(
                  scale: _isPrimaryPressed && canTapPrimary ? 0.96 : 1.0,
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeInOutCubic,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: glowColor.withAlpha(
                          isConnected ? 185 : (canTapPrimary ? 150 : 40),
                        ),
                        width: isConnected ? 2.0 : 1.8,
                      ),
                      boxShadow: buttonShadows,
                    ),
                    child: SizedBox(
                      width: connectButtonSize,
                      height: connectButtonSize,
                      child: FilledButton(
                        key: HomeScreen.connectButtonKey,
                        onPressed: canTapPrimary ? _handlePrimaryAction : null,
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          backgroundColor: isConnected
                              ? disconnectBg
                              : connectBg,
                          foregroundColor: isConnected
                              ? disconnectFg
                              : connectFg,
                          padding: const EdgeInsets.all(18),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 280),
                              transitionBuilder: _smoothSwitcherTransition,
                              child: isTransitioning
                                  ? SizedBox(
                                      key: const ValueKey<String>(
                                        'home_primary_spinner',
                                      ),
                                      width: 34,
                                      height: 34,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 3,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    )
                                  : Icon(
                                      Icons.power_settings_new_rounded,
                                      key: ValueKey<bool>(isConnected),
                                      size: isWideLayout ? 38 : 42,
                                      color: canTapPrimary
                                          ? (isConnected
                                                ? disconnectFg
                                                : connectIconColor)
                                          : colorScheme.onSurfaceVariant,
                                    ),
                            ),
                            const SizedBox(height: 10),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 260),
                              transitionBuilder: _smoothSwitcherTransition,
                              child: Text(
                                primaryButtonLabel,
                                key: ValueKey<String>(primaryButtonLabel),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: canTapPrimary
                                      ? (isConnected
                                            ? disconnectFg
                                            : connectFg)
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
          ),
          SizedBox(height: isWideLayout ? 22 : 28),
          if (activeProfile != null)
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isWideLayout ? 390 : double.infinity,
                ),
                child: _ActiveProfileCard(
                  profile: activeProfile,
                  subscription: widget.controller.activeSubscription,
                  isConnected: isConnected,
                  onTap: widget.onOpenProfiles,
                ),
              ),
            )
          else
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isWideLayout ? 390 : double.infinity,
                ),
                child: _NoActiveProfileCard(
                  onImport: _openImportSheet,
                  onOpenProfiles: widget.onOpenProfiles,
                ),
              ),
            ),
        ];

        final quickServersSection = profiles.isNotEmpty
            ? _QuickServersSection(
                profiles: profiles,
                activeProfileId: widget.controller.activeProfileId,
                isTestingLatencies: widget.controller.isTestingLatencies,
                latencyForProfile: widget.controller.latencyForProfile,
                onToggleTestAll: _handleToggleLatencyTest,
                onSelectProfile: _handleQuickSelectProfile,
                showRefreshSubscriptions:
                    widget.controller.subscriptions.isNotEmpty,
                isRefreshingSubscriptions: _isRefreshingSubscriptions,
                onRefreshSubscriptions: _handleRefreshSubscriptions,
                scrollableList: isWideLayout,
              )
            : null;

        final Widget bodyContent;
        if (isWideLayout && quickServersSection != null) {
          bodyContent = Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (windowsModeSwitcher != null) ...<Widget>[
                            SizedBox(height: 40, child: windowsModeSwitcher),
                            const SizedBox(height: 8),
                          ],
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(
                                top: 6,
                                bottom: 16,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: primaryColumnChildren,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 28),
                    Expanded(
                      flex: 6,
                      child: quickServersSection,
                    ),
                  ],
                ),
              ),
            ),
          );
        } else {
          final listView = ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: <Widget>[
              if (windowsModeSwitcher != null) ...<Widget>[
                windowsModeSwitcher,
                const SizedBox(height: 14),
              ],
              ...primaryColumnChildren,
              if (quickServersSection != null) ...<Widget>[
                const SizedBox(height: 24),
                quickServersSection,
              ],
            ],
          );
          bodyContent = isWideLayout
              ? Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: listView,
                  ),
                )
              : listView;
        }

        return DecoratedBox(
          decoration: tokens.isDark
              ? const BoxDecoration(
                  gradient: ElarabyTheme.darkBackgroundGradient,
                )
              : BoxDecoration(color: colorScheme.surface),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: showInlineAppBar
                ? AppBar(
                    title: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const ElarabyLogo(size: 26),
                        const SizedBox(width: 10),
                        Text(l10n.appTitle),
                      ],
                    ),
                  )
                : null,
            body: SafeArea(child: bodyContent),
          ),
        );
      },
    );
  }
}

class _ActiveProfileCard extends StatelessWidget {
  const _ActiveProfileCard({
    required this.profile,
    required this.subscription,
    required this.isConnected,
    required this.onTap,
  });

  final Profile profile;
  final Subscription? subscription;
  final bool isConnected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);
    final connectedBorder = tokens.connectedAccent;

    final borderColor = isConnected
        ? connectedBorder.withAlpha(115)
        : tokens.accent.withAlpha(55);

    return Card(
      key: HomeScreen.activeProfileCardKey,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor, width: 1.1),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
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
                            ? connectedBorder
                            : colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    ProfileNameText(
                      profile.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        ProtocolSummaryBadge(
                          profile: profile,
                          compact: true,
                          accentColor: isConnected ? connectedBorder : null,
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
                    if (subscription != null) ...<Widget>[
                      const SizedBox(height: 10),
                      _SubscriptionUsageLine(subscription: subscription!),
                    ],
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

class _SubscriptionUsageLine extends StatelessWidget {
  const _SubscriptionUsageLine({required this.subscription});

  final Subscription subscription;

  static String _formatBytes(int bytes) {
    const gib = 1024 * 1024 * 1024;
    const mib = 1024 * 1024;
    if (bytes >= gib) {
      return '${(bytes / gib).toStringAsFixed(1)} GB';
    }
    return '${(bytes / mib).toStringAsFixed(0)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final usage = subscription.usage;

    if (usage == null || !usage.hasAnyData) {
      return Text(
        l10n.homeSubscriptionUsageUnavailable,
        key: HomeScreen.subscriptionUsageKey,
        style: style,
      );
    }

    final parts = <Widget>[];
    final expireAt = usage.expireAt;
    if (expireAt != null) {
      final remaining = expireAt.difference(DateTime.now().toUtc());
      if (remaining.isNegative) {
        parts.add(Text(l10n.homeSubscriptionExpired, style: style));
      } else {
        final daysLeft = (remaining.inMinutes / Duration.minutesPerDay).ceil();
        parts.add(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('${l10n.homeSubscriptionDaysLeft}: ', style: style),
              LtrText('$daysLeft', style: style),
            ],
          ),
        );
      }
    }

    final usedBytes = usage.usedBytes;
    final totalBytes = usage.totalBytes;
    if (usage.isUnlimitedTraffic) {
      if (usedBytes != null) {
        parts.add(LtrText('${_formatBytes(usedBytes)} / ∞', style: style));
      } else {
        parts.add(Text(l10n.homeSubscriptionUnlimited, style: style));
      }
    } else if (usedBytes != null && totalBytes != null) {
      parts.add(
        LtrText(
          '${_formatBytes(usedBytes)} / ${_formatBytes(totalBytes)}',
          style: style,
        ),
      );
    } else if (usedBytes != null) {
      parts.add(LtrText(_formatBytes(usedBytes), style: style));
    }

    final double? limitedProgress =
        (!usage.isUnlimitedTraffic &&
                usedBytes != null &&
                totalBytes != null &&
                totalBytes > 0)
            ? (usedBytes / totalBytes).clamp(0.0, 1.0)
            : null;

    final summaryWrap = Wrap(
      key: HomeScreen.subscriptionUsageKey,
      spacing: 12,
      runSpacing: 4,
      children: parts,
    );

    if (limitedProgress == null) {
      return summaryWrap;
    }

    final tokens = ElarabyVisualTokens.of(context);
    final barColor = limitedProgress >= 0.9
        ? tokens.errorAccent
        : (limitedProgress >= 0.75 ? tokens.connectingAccent : tokens.accent);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        summaryWrap,
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: limitedProgress,
            minHeight: 3,
            backgroundColor: tokens.subtleBorder.withAlpha(140),
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }
}

class _QuickServersSection extends StatelessWidget {
  const _QuickServersSection({
    required this.profiles,
    required this.activeProfileId,
    required this.isTestingLatencies,
    required this.latencyForProfile,
    required this.onToggleTestAll,
    required this.onSelectProfile,
    required this.showRefreshSubscriptions,
    required this.isRefreshingSubscriptions,
    required this.onRefreshSubscriptions,
    this.scrollableList = false,
  });

  final List<Profile> profiles;
  final String? activeProfileId;
  final bool isTestingLatencies;
  final ServerLatencyResult Function(String profileId) latencyForProfile;
  final VoidCallback onToggleTestAll;
  final ValueChanged<Profile> onSelectProfile;
  final bool showRefreshSubscriptions;
  final bool isRefreshingSubscriptions;
  final VoidCallback onRefreshSubscriptions;
  final bool scrollableList;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final header = Row(
      children: <Widget>[
        Expanded(
          child: Text(
            l10n.homeServersSectionTitle,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (showRefreshSubscriptions)
          TextButton.icon(
            key: HomeScreen.refreshSubscriptionsButtonKey,
            onPressed: isRefreshingSubscriptions
                ? null
                : onRefreshSubscriptions,
            icon: isRefreshingSubscriptions
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, size: 18),
            label: Text(l10n.homeRefreshSubscriptions),
          ),
        TextButton.icon(
          key: HomeScreen.testAllLatenciesButtonKey,
          onPressed: onToggleTestAll,
          icon: Icon(
            isTestingLatencies ? Icons.stop_rounded : Icons.speed_rounded,
            size: 18,
          ),
          label: Text(
            isTestingLatencies
                ? l10n.homeStopTestButton
                : l10n.homeTestAllButton,
          ),
        ),
      ],
    );

    if (scrollableList) {
      final tokens = ElarabyVisualTokens.of(context);
      return Column(
        key: HomeScreen.serversSectionKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          header,
          const SizedBox(height: 8),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: tokens.subtleBorder, width: 1),
              ),
              child: _ScrollableQuickServersList(
                profiles: profiles,
                activeProfileId: activeProfileId,
                latencyForProfile: latencyForProfile,
                onSelectProfile: onSelectProfile,
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      key: HomeScreen.serversSectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        header,
        const SizedBox(height: 6),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < profiles.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 1),
                _QuickServerRow(
                  profile: profiles[i],
                  isActive: profiles[i].id == activeProfileId,
                  latency: latencyForProfile(profiles[i].id),
                  onTap: () => onSelectProfile(profiles[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ScrollableQuickServersList extends StatefulWidget {
  const _ScrollableQuickServersList({
    required this.profiles,
    required this.activeProfileId,
    required this.latencyForProfile,
    required this.onSelectProfile,
  });

  final List<Profile> profiles;
  final String? activeProfileId;
  final ServerLatencyResult Function(String profileId) latencyForProfile;
  final ValueChanged<Profile> onSelectProfile;

  @override
  State<_ScrollableQuickServersList> createState() =>
      _ScrollableQuickServersListState();
}

class _ScrollableQuickServersListState
    extends State<_ScrollableQuickServersList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Colors.white, Colors.white, Colors.transparent],
          stops: <double>[0.0, 0.92, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        radius: const Radius.circular(999),
        thickness: 4,
        child: ListView.separated(
          controller: _scrollController,
          padding: const EdgeInsetsDirectional.only(end: 6, bottom: 16),
          itemCount: widget.profiles.length,
          separatorBuilder: (BuildContext context, int index) =>
              const Divider(height: 1),
          itemBuilder: (BuildContext context, int index) {
            final profile = widget.profiles[index];
            return _QuickServerRow(
              profile: profile,
              isActive: profile.id == widget.activeProfileId,
              latency: widget.latencyForProfile(profile.id),
              onTap: () => widget.onSelectProfile(profile),
            );
          },
        ),
      ),
    );
  }
}

class _QuickServerRow extends StatelessWidget {
  const _QuickServerRow({
    required this.profile,
    required this.isActive,
    required this.latency,
    required this.onTap,
  });

  final Profile profile;
  final bool isActive;
  final ServerLatencyResult latency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      key: HomeScreen.quickServerRowKey(profile.id),
      onTap: onTap,
      child: Container(
        color: isActive
            ? colorScheme.primaryContainer.withValues(alpha: 0.22)
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            Icon(
              isActive
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 18,
              color: isActive
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ProfileNameText(
                    profile.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  ProtocolSummaryBadge(profile: profile, compact: true),
                ],
              ),
            ),
            const SizedBox(width: 8),
            KeyedSubtree(
              key: HomeScreen.quickServerLatencyKey(profile.id),
              child: LatencyBadge(result: latency),
            ),
          ],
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