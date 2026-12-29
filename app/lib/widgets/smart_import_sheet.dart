import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/elaraby_app_controller.dart';
import '../core/subscription_fetcher.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_code_l10n.dart';
import '../theme/elaraby_theme.dart';
import 'ltr_text.dart';
import 'protocol_summary.dart';

/// Result returned when [SmartImportSheet] successfully imports a profile or
/// subscription into the encrypted vault.
sealed class SmartImportOutcome {
  const SmartImportOutcome();
}

final class ProfileImportOutcome extends SmartImportOutcome {
  const ProfileImportOutcome(this.profile);

  final Profile profile;
}

final class SubscriptionImportOutcome extends SmartImportOutcome {
  const SubscriptionImportOutcome(this.result);

  final SubscriptionImportResult result;
}

final class JsonConfigImportOutcome extends SmartImportOutcome {
  const JsonConfigImportOutcome(this.result);

  final JsonImportResult result;
}

/// Single-input import sheet that auto-detects proxy profile URIs, Xray JSON,
/// and HTTPS subscription URLs, previews parsed metadata in LTR, and surfaces
/// only localized standardized errors.
class SmartImportSheet extends StatefulWidget {
  const SmartImportSheet({
    super.key,
    required this.controller,
    this.onImported,
    this.popOnSuccess = false,
    this.readClipboard,
  });

  static const Key inputFieldKey = Key('smart_import_input');
  static const Key pasteButtonKey = Key('smart_import_paste_button');
  static const Key clearButtonKey = Key('smart_import_clear_button');
  static const Key subscriptionNameFieldKey = Key('smart_import_sub_name');
  static const Key submitButtonKey = Key('smart_import_submit_button');
  static const Key errorBannerKey = Key('smart_import_error_banner');
  static const Key retryButtonKey = Key('smart_import_retry_button');

  final ElarabyAppController controller;
  final ValueChanged<SmartImportOutcome>? onImported;
  final bool popOnSuccess;
  final Future<String?> Function()? readClipboard;

  /// Presents [SmartImportSheet] inside a modal bottom sheet and pops with the
  /// resulting [SmartImportOutcome] upon successful import.
  static Future<SmartImportOutcome?> show(
    BuildContext context, {
    required ElarabyAppController controller,
    ValueChanged<SmartImportOutcome>? onImported,
    Future<String?> Function()? readClipboard,
  }) {
    return showModalBottomSheet<SmartImportOutcome>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SmartImportSheet(
          controller: controller,
          onImported: onImported,
          popOnSuccess: true,
          readClipboard: readClipboard,
        );
      },
    );
  }

  @override
  State<SmartImportSheet> createState() => _SmartImportSheetState();
}

class _SmartImportSheetState extends State<SmartImportSheet> {
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _subscriptionNameController =
      TextEditingController();

  ImportPreview _preview = const ImportPreview(
    kind: ImportInputKind.unrecognized,
  );
  bool _isImporting = false;
  bool _clipboardWasEmpty = false;
  EngineErrorCode? _submitEngineError;
  SubscriptionFetchException? _submitFetchException;

  @override
  void dispose() {
    _inputController.dispose();
    _subscriptionNameController.dispose();
    super.dispose();
  }

  bool get _hasInput => _inputController.text.trim().isNotEmpty;

  bool get _canSubmit {
    if (_isImporting) return false;
    return _preview.kind == ImportInputKind.profile ||
        _preview.kind == ImportInputKind.jsonConfig ||
        _preview.kind == ImportInputKind.subscription;
  }

  bool get _canRetrySubmit {
    return _canSubmit &&
        (_submitFetchException != null || _submitEngineError != null);
  }

  void _handleInputChanged(String value) {
    setState(() {
      _preview = widget.controller.inspectImportInput(value);
      _clipboardWasEmpty = false;
      _submitEngineError = null;
      _submitFetchException = null;
    });
  }

  Future<String?> _defaultReadClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text;
    } catch (_) {
      return null;
    }
  }

  Future<void> _handlePaste() async {
    if (_isImporting) return;

    final reader = widget.readClipboard ?? _defaultReadClipboard;
    String? pasted;
    try {
      pasted = await reader();
    } catch (_) {
      pasted = null;
    }

    if (!mounted) return;

    final trimmed = pasted?.trim() ?? '';
    if (trimmed.isEmpty) {
      setState(() {
        _clipboardWasEmpty = true;
        _submitEngineError = null;
        _submitFetchException = null;
      });
      return;
    }

    _inputController.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    _handleInputChanged(trimmed);
  }

  void _handleClear() {
    if (_isImporting) return;
    _inputController.clear();
    _subscriptionNameController.clear();
    _handleInputChanged('');
  }

  Future<void> _handleSubmit() async {
    if (!_canSubmit) return;

    final rawInput = _inputController.text.trim();
    final kind = _preview.kind;

    setState(() {
      _isImporting = true;
      _clipboardWasEmpty = false;
      _submitEngineError = null;
      _submitFetchException = null;
    });

    try {
      final SmartImportOutcome outcome;
      if (kind == ImportInputKind.profile) {
        final profile = await widget.controller.importSingleProfileUri(
          rawInput,
        );
        outcome = ProfileImportOutcome(profile);
      } else if (kind == ImportInputKind.jsonConfig) {
        final result = await widget.controller.importXrayJson(rawInput);
        outcome = JsonConfigImportOutcome(result);
      } else {
        final result = await widget.controller.importSubscriptionUrl(
          rawInput,
          name: _subscriptionNameController.text,
        );
        outcome = SubscriptionImportOutcome(result);
      }

      if (!mounted) return;

      widget.onImported?.call(outcome);
      if (widget.popOnSuccess) {
        await Navigator.maybePop(context, outcome);
      }
    } on SubscriptionFetchException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitFetchException = e;
      });
    } on EngineException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitEngineError = e.code;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitEngineError = EngineErrorCode.unknown;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isImporting = false;
        });
      }
    }
  }

  String? _resolveErrorText(AppLocalizations l10n) {
    if (_submitFetchException != null) {
      return l10n.localizeFetchException(_submitFetchException!);
    }
    if (_submitEngineError != null) {
      return l10n.localizeEngineError(_submitEngineError!);
    }
    if (!_hasInput || _preview.kind != ImportInputKind.unrecognized) {
      return null;
    }
    if (_preview.fetchErrorCode != null) {
      return l10n.localizeFetchError(_preview.fetchErrorCode!);
    }
    if (_preview.engineErrorCode != null) {
      return l10n.localizeEngineError(_preview.engineErrorCode!);
    }
    return l10n.importUnrecognizedLink;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = ElarabyVisualTokens.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final errorText = _resolveErrorText(l10n);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.importTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (widget.popOnSuccess)
                IconButton(
                  onPressed: _isImporting
                      ? null
                      : () => Navigator.maybePop(context),
                  tooltip: l10n.actionClose,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: SmartImportSheet.inputFieldKey,
            controller: _inputController,
            enabled: !_isImporting,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            enableSuggestions: false,
            minLines: 1,
            maxLines: 5,
            onChanged: _handleInputChanged,
            decoration: InputDecoration(
              labelText: l10n.importInputLabel,
              hintText: l10n.importInputHint,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                key: SmartImportSheet.pasteButtonKey,
                onPressed: _isImporting ? null : _handlePaste,
                icon: const Icon(Icons.content_paste_outlined),
                label: Text(l10n.actionPaste),
              ),
              if (_hasInput)
                TextButton.icon(
                  key: SmartImportSheet.clearButtonKey,
                  onPressed: _isImporting ? null : _handleClear,
                  icon: const Icon(Icons.clear),
                  label: Text(l10n.actionClear),
                ),
            ],
          ),
          if (_clipboardWasEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              l10n.importClipboardEmpty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (_preview.kind == ImportInputKind.profile &&
              _preview.profile != null) ...<Widget>[
            const SizedBox(height: 16),
            _ProfilePreviewCard(profile: _preview.profile!),
          ],
          if (_preview.kind == ImportInputKind.jsonConfig &&
              _preview.profiles.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            if (_preview.profile != null)
              _ProfilePreviewCard(profile: _preview.profile!)
            else
              _JsonProfilesPreviewCard(
                profiles: _preview.profiles,
                rejectedCount: _preview.rejectedCount,
              ),
          ],
          if (_preview.kind == ImportInputKind.subscription &&
              _preview.subscriptionUri != null) ...<Widget>[
            const SizedBox(height: 16),
            _SubscriptionPreviewCard(host: _preview.subscriptionUri!.host),
            const SizedBox(height: 12),
            TextField(
              key: SmartImportSheet.subscriptionNameFieldKey,
              controller: _subscriptionNameController,
              enabled: !_isImporting,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: l10n.importSubscriptionNameLabel,
              ),
            ),
          ],
          if (errorText != null) ...<Widget>[
            const SizedBox(height: 16),
            _StatusBanner(
              key: SmartImportSheet.errorBannerKey,
              icon: Icons.error_outline,
              backgroundColor: colorScheme.errorContainer,
              foregroundColor: colorScheme.onErrorContainer,
              borderColor: tokens.errorAccent.withAlpha(110),
              message: errorText,
              actionKey: SmartImportSheet.retryButtonKey,
              actionLabel: _canRetrySubmit ? l10n.actionRetry : null,
              onAction: _canRetrySubmit ? _handleSubmit : null,
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: SmartImportSheet.submitButtonKey,
            onPressed: _canSubmit ? _handleSubmit : null,
            child: _isImporting
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(l10n.importWorking),
                    ],
                  )
                : Text(l10n.actionImport),
          ),
        ],
      ),
    );
  }
}

class _ProfilePreviewCard extends StatelessWidget {
  const _ProfilePreviewCard({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.vpn_key_outlined,
                  size: 18,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.importDetectedProfile,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              profile.name,
              style: theme.textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),
            _PreviewMetaRow(
              label: l10n.importProtocolLabel,
              technicalValue: formatProtocolSummary(profile),
            ),
            const SizedBox(height: 6),
            _PreviewMetaRow(
              label: l10n.importServerLabel,
              technicalValue: '${profile.server}:${profile.port}',
            ),
          ],
        ),
      ),
    );
  }
}

class _JsonProfilesPreviewCard extends StatelessWidget {
  const _JsonProfilesPreviewCard({
    required this.profiles,
    required this.rejectedCount,
  });

  final List<Profile> profiles;
  final int rejectedCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final protocols =
        profiles
            .map((Profile p) => p.protocol.name.toUpperCase())
            .toSet()
            .toList()
          ..sort();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.data_object, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.importDetectedProfile,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              l10n.profilesCountLabel(profiles.length),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _PreviewMetaRow(
              label: l10n.importProtocolLabel,
              technicalValue: protocols.join(', '),
            ),
            if (rejectedCount > 0) ...<Widget>[
              const SizedBox(height: 6),
              LtrText(
                'Xray JSON: ${profiles.length} / ${profiles.length + rejectedCount}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SubscriptionPreviewCard extends StatelessWidget {
  const _SubscriptionPreviewCard({required this.host});

  final String host;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.link, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.importDetectedSubscription,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _PreviewMetaRow(
              label: l10n.importServerLabel,
              technicalValue: host,
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewMetaRow extends StatelessWidget {
  const _PreviewMetaRow({required this.label, required this.technicalValue});

  final String label;
  final String technicalValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: LtrText(
              technicalValue,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.message,
    this.borderColor,
    this.actionKey,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final String message;
  final Color? borderColor;
  final Key? actionKey;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, size: 20, color: foregroundColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: actionKey,
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: foregroundColor,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
