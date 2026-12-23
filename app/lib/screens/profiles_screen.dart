import 'package:elaraby_engine/models/models.dart';
import 'package:material_ui/material_ui.dart';

import '../core/elaraby_app_controller.dart';
import '../core/subscription_fetcher.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_code_l10n.dart';
import '../widgets/ltr_text.dart';
import '../widgets/smart_import_sheet.dart';

/// Displays saved subscriptions (with refresh and cascade-delete actions) and
/// manual/single profiles, allowing active profile selection and smart import.
class ProfilesScreen extends StatefulWidget {
  const ProfilesScreen({
    super.key,
    required this.controller,
    this.readClipboard,
  });

  static const Key importAppBarButtonKey = Key('profiles_import_appbar_button');
  static const Key emptyStateKey = Key('profiles_empty_state');
  static const Key emptyImportButtonKey = Key('profiles_empty_import_button');
  static const Key errorBannerKey = Key('profiles_error_banner');
  static const Key confirmDeleteButtonKey = Key('profiles_confirm_delete');
  static const Key cancelDeleteButtonKey = Key('profiles_cancel_delete');

  static Key subscriptionCardKey(String id) => Key('profiles_sub_card_$id');
  static Key subscriptionRefreshButtonKey(String id) =>
      Key('profiles_sub_refresh_$id');
  static Key subscriptionDeleteButtonKey(String id) =>
      Key('profiles_sub_delete_$id');
  static Key profileRowKey(String id) => Key('profiles_row_$id');
  static Key profileActiveBadgeKey(String id) =>
      Key('profiles_active_badge_$id');
  static Key profileDeleteButtonKey(String id) =>
      Key('profiles_row_delete_$id');

  final ElarabyAppController controller;
  final Future<String?> Function()? readClipboard;

  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  final Set<String> _refreshingSubscriptionIds = <String>{};
  EngineErrorCode? _errorEngineCode;
  SubscriptionFetchErrorCode? _errorFetchCode;

  void _clearBannerError() {
    if (_errorEngineCode == null && _errorFetchCode == null) return;
    setState(() {
      _errorEngineCode = null;
      _errorFetchCode = null;
    });
  }

  void _setEngineError(EngineErrorCode code) {
    if (!mounted) return;
    setState(() {
      _errorEngineCode = code;
      _errorFetchCode = null;
    });
  }

  void _setFetchError(SubscriptionFetchErrorCode code) {
    if (!mounted) return;
    setState(() {
      _errorFetchCode = code;
      _errorEngineCode = null;
    });
  }

  String? _resolveErrorMessage(AppLocalizations l10n) {
    if (_errorFetchCode != null) {
      return l10n.localizeFetchError(_errorFetchCode!);
    }
    if (_errorEngineCode != null) {
      return l10n.localizeEngineError(_errorEngineCode!);
    }
    return null;
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openImportSheet() async {
    _clearBannerError();
    final outcome = await SmartImportSheet.show(
      context,
      controller: widget.controller,
      readClipboard: widget.readClipboard,
    );
    if (!mounted || outcome == null) return;

    final l10n = AppLocalizations.of(context)!;
    switch (outcome) {
      case ProfileImportOutcome():
        _showSnackBar(l10n.importProfileSaved);
      case SubscriptionImportOutcome(:final result):
        _showSnackBar(l10n.importSubscriptionSaved(result.importedCount));
    }
  }

  Future<void> _handleSelectProfile(Profile profile) async {
    _clearBannerError();
    try {
      await widget.controller.selectActiveProfile(profile.id);
    } on EngineException catch (e) {
      _setEngineError(e.code);
    } catch (_) {
      _setEngineError(EngineErrorCode.unknown);
    }
  }

  Future<void> _handleRefreshSubscription(Subscription subscription) async {
    if (_refreshingSubscriptionIds.contains(subscription.id)) return;

    setState(() {
      _refreshingSubscriptionIds.add(subscription.id);
      _errorEngineCode = null;
      _errorFetchCode = null;
    });

    try {
      final result = await widget.controller.refreshSubscription(
        subscription.id,
      );
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      _showSnackBar(l10n.importSubscriptionSaved(result.importedCount));
    } on SubscriptionFetchException catch (e) {
      _setFetchError(e.code);
    } on EngineException catch (e) {
      _setEngineError(e.code);
    } catch (_) {
      _setEngineError(EngineErrorCode.unknown);
    } finally {
      if (mounted) {
        setState(() {
          _refreshingSubscriptionIds.remove(subscription.id);
        });
      }
    }
  }

  Future<void> _handleDeleteProfile(Profile profile) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(l10n.profilesDeleteProfileTitle),
          content: Text(l10n.profilesDeleteProfileMessage(profile.name)),
          actions: <Widget>[
            TextButton(
              key: ProfilesScreen.cancelDeleteButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.actionCancel),
            ),
            FilledButton(
              key: ProfilesScreen.confirmDeleteButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              child: Text(l10n.actionDelete),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    _clearBannerError();
    try {
      await widget.controller.deleteProfile(profile.id);
    } on EngineException catch (e) {
      _setEngineError(e.code);
    } catch (_) {
      _setEngineError(EngineErrorCode.unknown);
    }
  }

  Future<void> _handleDeleteSubscription(
    Subscription subscription,
    int profileCount,
  ) async {
    if (_refreshingSubscriptionIds.contains(subscription.id)) return;

    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(l10n.profilesDeleteSubscriptionTitle),
          content: Text(
            l10n.profilesDeleteSubscriptionMessage(
              subscription.name,
              profileCount,
            ),
          ),
          actions: <Widget>[
            TextButton(
              key: ProfilesScreen.cancelDeleteButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.actionCancel),
            ),
            FilledButton(
              key: ProfilesScreen.confirmDeleteButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              child: Text(l10n.actionDelete),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    if (_refreshingSubscriptionIds.contains(subscription.id)) return;

    _clearBannerError();
    try {
      await widget.controller.deleteSubscription(subscription.id);
    } on EngineException catch (e) {
      _setEngineError(e.code);
    } catch (_) {
      _setEngineError(EngineErrorCode.unknown);
    }
  }

  static String _formatLocalTimestamp(DateTime dateTime) {
    final local = dateTime.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final subscriptions = widget.controller.subscriptions;
        final manualProfiles = widget.controller.manualProfiles;
        final activeProfileId = widget.controller.activeProfileId;
        final isEmpty =
            subscriptions.isEmpty && widget.controller.profiles.isEmpty;
        final errorMessage = _resolveErrorMessage(l10n);

        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.profilesTitle),
            actions: <Widget>[
              TextButton.icon(
                key: ProfilesScreen.importAppBarButtonKey,
                onPressed: _openImportSheet,
                icon: const Icon(Icons.add),
                label: Text(l10n.profilesImportButton),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: isEmpty
              ? _EmptyProfilesView(
                  errorMessage: errorMessage,
                  onDismissError: _clearBannerError,
                  onImportPressed: _openImportSheet,
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: <Widget>[
                    if (errorMessage != null) ...<Widget>[
                      _ErrorBanner(
                        message: errorMessage,
                        onDismiss: _clearBannerError,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (subscriptions.isNotEmpty) ...<Widget>[
                      _SectionHeader(title: l10n.profilesSectionSubscriptions),
                      const SizedBox(height: 8),
                      for (final subscription in subscriptions) ...<Widget>[
                        _SubscriptionGroupCard(
                          subscription: subscription,
                          profiles: widget.controller.profilesForSubscription(
                            subscription.id,
                          ),
                          activeProfileId: activeProfileId,
                          isRefreshing: _refreshingSubscriptionIds.contains(
                            subscription.id,
                          ),
                          formattedLastUpdated: subscription.lastUpdatedAt !=
                                  null
                              ? _formatLocalTimestamp(
                                  subscription.lastUpdatedAt!,
                                )
                              : null,
                          onRefresh: () =>
                              _handleRefreshSubscription(subscription),
                          onDeleteSubscription: (int count) =>
                              _handleDeleteSubscription(subscription, count),
                          onSelectProfile: _handleSelectProfile,
                          onDeleteProfile: _handleDeleteProfile,
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                    if (manualProfiles.isNotEmpty) ...<Widget>[
                      if (subscriptions.isNotEmpty) const SizedBox(height: 8),
                      _SectionHeader(title: l10n.profilesSectionManual),
                      const SizedBox(height: 8),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: <Widget>[
                            for (var i = 0; i < manualProfiles.length; i++) ...[
                              if (i > 0) const Divider(height: 1),
                              _ProfileRow(
                                profile: manualProfiles[i],
                                isActive:
                                    manualProfiles[i].id == activeProfileId,
                                deleteEnabled: true,
                                onTap: () =>
                                    _handleSelectProfile(manualProfiles[i]),
                                onDelete: () =>
                                    _handleDeleteProfile(manualProfiles[i]),
                              ),
                            ],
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

class _EmptyProfilesView extends StatelessWidget {
  const _EmptyProfilesView({
    required this.errorMessage,
    required this.onDismissError,
    required this.onImportPressed,
  });

  final String? errorMessage;
  final VoidCallback onDismissError;
  final VoidCallback onImportPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      key: ProfilesScreen.emptyStateKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (errorMessage != null) ...<Widget>[
                _ErrorBanner(
                  message: errorMessage!,
                  onDismiss: onDismissError,
                ),
                const SizedBox(height: 24),
              ],
              Icon(
                Icons.vpn_key_outlined,
                size: 56,
                color: colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.profilesEmptyTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.profilesEmptySubtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                key: ProfilesScreen.emptyImportButtonKey,
                onPressed: onImportPressed,
                icon: const Icon(Icons.add),
                label: Text(l10n.profilesImportButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SubscriptionGroupCard extends StatelessWidget {
  const _SubscriptionGroupCard({
    required this.subscription,
    required this.profiles,
    required this.activeProfileId,
    required this.isRefreshing,
    required this.formattedLastUpdated,
    required this.onRefresh,
    required this.onDeleteSubscription,
    required this.onSelectProfile,
    required this.onDeleteProfile,
  });

  final Subscription subscription;
  final List<Profile> profiles;
  final String? activeProfileId;
  final bool isRefreshing;
  final String? formattedLastUpdated;
  final VoidCallback onRefresh;
  final ValueChanged<int> onDeleteSubscription;
  final ValueChanged<Profile> onSelectProfile;
  final ValueChanged<Profile> onDeleteProfile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final profileCount = profiles.length;

    final subtitleText = isRefreshing
        ? l10n.profilesRefreshing
        : formattedLastUpdated != null
            ? l10n.profilesLastUpdated('\u2066$formattedLastUpdated\u2069')
            : l10n.profilesNeverUpdated;

    return Card(
      key: ProfilesScreen.subscriptionCardKey(subscription.id),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        subscription.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.profilesCountLabel(profileCount),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  key: ProfilesScreen.subscriptionRefreshButtonKey(
                    subscription.id,
                  ),
                  onPressed: isRefreshing ? null : onRefresh,
                  tooltip: l10n.actionRefresh,
                  icon: isRefreshing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
                IconButton(
                  key: ProfilesScreen.subscriptionDeleteButtonKey(
                    subscription.id,
                  ),
                  onPressed: isRefreshing
                      ? null
                      : () => onDeleteSubscription(profileCount),
                  tooltip: l10n.actionDelete,
                  icon: Icon(
                    Icons.delete_outline,
                    color: isRefreshing ? null : colorScheme.error,
                  ),
                ),
              ],
            ),
          ),
          if (profiles.isNotEmpty) ...<Widget>[
            const Divider(height: 1),
            for (var i = 0; i < profiles.length; i++) ...<Widget>[
              if (i > 0) const Divider(height: 1),
              _ProfileRow(
                profile: profiles[i],
                isActive: profiles[i].id == activeProfileId,
                deleteEnabled: !isRefreshing,
                onTap: () => onSelectProfile(profiles[i]),
                onDelete: () => onDeleteProfile(profiles[i]),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.profile,
    required this.isActive,
    required this.deleteEnabled,
    required this.onTap,
    required this.onDelete,
  });

  final Profile profile;
  final bool isActive;
  final bool deleteEnabled;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      key: ProfilesScreen.profileRowKey(profile.id),
      onTap: onTap,
      child: Container(
        color: isActive
            ? colorScheme.primaryContainer.withValues(alpha: 0.22)
            : null,
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: <Widget>[
            Icon(
              isActive
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color:
                  isActive ? colorScheme.primary : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          profile.name,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight:
                                isActive ? FontWeight.w600 : FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isActive) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          key: ProfilesScreen.profileActiveBadgeKey(profile.id),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            l10n.profilesActiveBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: LtrText(
                          profile.protocol.name.toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: LtrText(
                          '${profile.server}:${profile.port}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              key: ProfilesScreen.profileDeleteButtonKey(profile.id),
              onPressed: deleteEnabled ? onDelete : null,
              tooltip: l10n.actionDelete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      key: ProfilesScreen.errorBannerKey,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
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