// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'ELARABY VPN';

  @override
  String get navHome => 'Home';

  @override
  String get navProfiles => 'Profiles';

  @override
  String get navSettings => 'Settings';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionSave => 'Save';

  @override
  String get actionImport => 'Import';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionPaste => 'Paste';

  @override
  String get actionClear => 'Clear';

  @override
  String get actionClose => 'Close';

  @override
  String get homeStatusDisconnected => 'Disconnected';

  @override
  String get homeStatusConnecting => 'Connecting...';

  @override
  String get homeStatusConnected => 'Connected';

  @override
  String get homeStatusDisconnecting => 'Disconnecting...';

  @override
  String get homeStatusError => 'Connection error';

  @override
  String get homeConnect => 'Connect';

  @override
  String get homeDisconnect => 'Disconnect';

  @override
  String get homeActiveProfileLabel => 'Active profile';

  @override
  String get homeNoProfileSelected => 'No profile selected';

  @override
  String get homeSelectProfileHint =>
      'Choose a profile from the Profiles tab to connect.';

  @override
  String get homeGoToProfiles => 'Open Profiles';

  @override
  String get homeNotificationPermissionNotice =>
      'Notification permission is off. The VPN tunnel will still run without a status notification.';

  @override
  String get profilesTitle => 'Profiles';

  @override
  String get profilesEmptyTitle => 'No profiles yet';

  @override
  String get profilesEmptySubtitle =>
      'Import a profile URI or subscription link to get started.';

  @override
  String get profilesImportButton => 'Import';

  @override
  String get profilesSectionSubscriptions => 'Subscriptions';

  @override
  String get profilesSectionManual => 'Single profiles';

  @override
  String get profilesActiveBadge => 'Active';

  @override
  String profilesCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count profiles',
      one: '1 profile',
      zero: '0 profiles',
    );
    return '$_temp0';
  }

  @override
  String profilesLastUpdated(String timestamp) {
    return 'Updated: $timestamp';
  }

  @override
  String get profilesNeverUpdated => 'Not updated yet';

  @override
  String get profilesRefreshing => 'Refreshing...';

  @override
  String get profilesDeleteProfileTitle => 'Delete profile?';

  @override
  String profilesDeleteProfileMessage(String name) {
    return 'Remove \"$name\" from your saved profiles?';
  }

  @override
  String get profilesDeleteSubscriptionTitle => 'Delete subscription?';

  @override
  String profilesDeleteSubscriptionMessage(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This will delete \"$name\" and all $count of its saved profiles.',
      one: 'This will delete \"$name\" and its 1 saved profile.',
      zero: 'This will delete \"$name\". No saved profiles are attached to it.',
    );
    return '$_temp0';
  }

  @override
  String get importTitle => 'Import link';

  @override
  String get importInputLabel => 'Profile URI or subscription URL';

  @override
  String get importInputHint =>
      'Paste vless://, vmess://, trojan://, ss://, hy2://, or https:// link';

  @override
  String get importSubscriptionNameLabel => 'Subscription name (optional)';

  @override
  String get importDetectedProfile => 'Single profile detected';

  @override
  String get importDetectedSubscription => 'Subscription URL detected';

  @override
  String get importUnrecognizedLink => 'Unrecognized link format';

  @override
  String get importProtocolLabel => 'Protocol';

  @override
  String get importServerLabel => 'Server';

  @override
  String get importHysteria2Warning =>
      'Hysteria2 profiles can be saved, but the current Android Xray core does not support connecting to Hysteria2 yet.';

  @override
  String get importClipboardEmpty => 'Clipboard is empty';

  @override
  String get importWorking => 'Importing...';

  @override
  String get importProfileSaved => 'Profile saved';

  @override
  String importSubscriptionSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count profiles',
      one: 'Imported 1 profile',
    );
    return '$_temp0';
  }

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsLanguageArabic => 'العربية';

  @override
  String get settingsLanguageRussian => 'Русский';

  @override
  String get settingsThemeTitle => 'Appearance';

  @override
  String get settingsThemeSystem => 'System default';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsPrivacyTitle => 'Privacy & storage';

  @override
  String get settingsPrivacySummary =>
      'Zero logging. Profiles are encrypted locally on this device.';

  @override
  String get settingsPrivacyDetails =>
      'Stored with AES-256-GCM encryption protected by Android Keystore. Subscriptions use HTTPS only, with no telemetry or crash logs.';

  @override
  String get settingsLicensesTitle => 'Open-source licenses';

  @override
  String get settingsLicensesSummary =>
      'Uses libXray (MIT) and Xray-core (MPL-2.0).';

  @override
  String get settingsLicensesViewAll => 'View notices';

  @override
  String get settingsAboutTitle => 'About';

  @override
  String get settingsAboutVersionLabel => 'Version';

  @override
  String get settingsAboutDescription =>
      'Private, zero-logging VPN client for Android powered by Xray-core.';

  @override
  String get settingsDeviceIdTitle => 'Subscription device ID';

  @override
  String get settingsDeviceIdToggleTitle =>
      'Send app device ID with subscriptions';

  @override
  String get settingsDeviceIdToggleSubtitle =>
      'Generates a random encrypted ID stored only in this app and sends it as the x-hwid header when fetching subscriptions. No hardware or system IDs are used.';

  @override
  String get settingsDeviceIdResetButton => 'Reset device ID';

  @override
  String get settingsDeviceIdResetTitle => 'Reset device ID?';

  @override
  String get settingsDeviceIdResetMessage =>
      'This will replace the app\'s random device ID with a new one. Your subscription provider may count it as a new device toward your device limit.';

  @override
  String get settingsDeviceIdResetConfirm => 'Reset';

  @override
  String get settingsDeviceIdResetSuccess => 'Device ID reset.';

  @override
  String get errorInvalidUri => 'The link format is invalid.';

  @override
  String get errorInputTooLarge => 'The input is too large to process.';

  @override
  String get errorUnsupportedProtocol =>
      'This protocol is not supported by the current VPN core.';

  @override
  String get errorUnsupportedTransport =>
      'This transport type is not supported.';

  @override
  String get errorUnsupportedSecurity => 'This security mode is not supported.';

  @override
  String get errorUnsupportedFeature =>
      'This profile uses an unsupported feature.';

  @override
  String get errorMissingRequiredField =>
      'The profile is missing a required field.';

  @override
  String get errorInvalidHost => 'The server address is invalid.';

  @override
  String get errorInvalidPort => 'The server port is invalid.';

  @override
  String get errorInvalidEncoding => 'The link encoding is invalid.';

  @override
  String get errorInvalidJson => 'The configuration data is not valid JSON.';

  @override
  String get errorEmptySubscription =>
      'The subscription did not contain any valid profiles.';

  @override
  String get errorInvalidConfig =>
      'The generated VPN configuration is invalid.';

  @override
  String get errorLoggingNotDisabled =>
      'Refused to start because zero-logging verification failed.';

  @override
  String get errorInvalidStorageKey => 'Secure storage key is invalid.';

  @override
  String get errorStorageDecryptionFailed =>
      'Could not decrypt saved profiles.';

  @override
  String get errorStorageCorrupted => 'Saved profile storage is corrupted.';

  @override
  String get errorStorageReadFailed => 'Could not read saved profiles.';

  @override
  String get errorStorageWriteFailed =>
      'Could not save changes to encrypted storage.';

  @override
  String get errorRuntimeStartFailed => 'Could not start the VPN tunnel.';

  @override
  String get errorRuntimeStopFailed => 'Could not stop the VPN tunnel cleanly.';

  @override
  String get errorUnknown => 'An unexpected error occurred.';

  @override
  String get errorSubscriptionInvalidUrl =>
      'Subscription links must use HTTPS.';

  @override
  String get errorSubscriptionFetchFailed =>
      'Couldn\'t reach the subscription link on your current network. Check your connection and try again.';

  @override
  String get homeServersSectionTitle => 'Servers';

  @override
  String get homeTestAllButton => 'Test all';

  @override
  String get homeStopTestButton => 'Stop';

  @override
  String get homeRefreshSubscriptions => 'Refresh';

  @override
  String get homeSubscriptionDaysLeft => 'Days left';

  @override
  String get homeSubscriptionExpired => 'Expired';

  @override
  String get homeSubscriptionUsageUnavailable =>
      'Usage data not provided by the provider';

  @override
  String get homeSubscriptionUnlimited => 'Unlimited';

  @override
  String get windowsTunAdminTitle => 'Administrator privileges required';

  @override
  String get windowsTunAdminMessage =>
      'TUN mode routes all device traffic and requires running ELARABY VPN as Administrator. Relaunch as Administrator now?';

  @override
  String get windowsTunRelaunchAction => 'Relaunch as Admin';
}
