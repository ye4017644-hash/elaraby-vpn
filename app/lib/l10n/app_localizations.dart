import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ar'),
    Locale('ru'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'ELARABY VPN'**
  String get appTitle;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navProfiles.
  ///
  /// In en, this message translates to:
  /// **'Profiles'**
  String get navProfiles;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get actionImport;

  /// No description provided for @actionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get actionPaste;

  /// No description provided for @actionClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get actionClear;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @homeStatusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get homeStatusDisconnected;

  /// No description provided for @homeStatusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get homeStatusConnecting;

  /// No description provided for @homeStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get homeStatusConnected;

  /// No description provided for @homeStatusDisconnecting.
  ///
  /// In en, this message translates to:
  /// **'Disconnecting...'**
  String get homeStatusDisconnecting;

  /// No description provided for @homeStatusError.
  ///
  /// In en, this message translates to:
  /// **'Connection error'**
  String get homeStatusError;

  /// No description provided for @homeConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get homeConnect;

  /// No description provided for @homeDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get homeDisconnect;

  /// No description provided for @homeActiveProfileLabel.
  ///
  /// In en, this message translates to:
  /// **'Active profile'**
  String get homeActiveProfileLabel;

  /// No description provided for @homeNoProfileSelected.
  ///
  /// In en, this message translates to:
  /// **'No profile selected'**
  String get homeNoProfileSelected;

  /// No description provided for @homeSelectProfileHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a profile from the Profiles tab to connect.'**
  String get homeSelectProfileHint;

  /// No description provided for @homeGoToProfiles.
  ///
  /// In en, this message translates to:
  /// **'Open Profiles'**
  String get homeGoToProfiles;

  /// No description provided for @homeNotificationPermissionNotice.
  ///
  /// In en, this message translates to:
  /// **'Notification permission is off. The VPN tunnel will still run without a status notification.'**
  String get homeNotificationPermissionNotice;

  /// No description provided for @profilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Profiles'**
  String get profilesTitle;

  /// No description provided for @profilesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No profiles yet'**
  String get profilesEmptyTitle;

  /// No description provided for @profilesEmptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Import a profile URI or subscription link to get started.'**
  String get profilesEmptySubtitle;

  /// No description provided for @profilesImportButton.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get profilesImportButton;

  /// No description provided for @profilesSectionSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get profilesSectionSubscriptions;

  /// No description provided for @profilesSectionManual.
  ///
  /// In en, this message translates to:
  /// **'Single profiles'**
  String get profilesSectionManual;

  /// No description provided for @profilesActiveBadge.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get profilesActiveBadge;

  /// No description provided for @profilesCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 profiles} =1{1 profile} other{{count} profiles}}'**
  String profilesCountLabel(int count);

  /// No description provided for @profilesLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated: {timestamp}'**
  String profilesLastUpdated(String timestamp);

  /// No description provided for @profilesNeverUpdated.
  ///
  /// In en, this message translates to:
  /// **'Not updated yet'**
  String get profilesNeverUpdated;

  /// No description provided for @profilesRefreshing.
  ///
  /// In en, this message translates to:
  /// **'Refreshing...'**
  String get profilesRefreshing;

  /// No description provided for @profilesDeleteProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete profile?'**
  String get profilesDeleteProfileTitle;

  /// No description provided for @profilesDeleteProfileMessage.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\" from your saved profiles?'**
  String profilesDeleteProfileMessage(String name);

  /// No description provided for @profilesDeleteSubscriptionTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete subscription?'**
  String get profilesDeleteSubscriptionTitle;

  /// No description provided for @profilesDeleteSubscriptionMessage.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{This will delete \"{name}\". No saved profiles are attached to it.} =1{This will delete \"{name}\" and its 1 saved profile.} other{This will delete \"{name}\" and all {count} of its saved profiles.}}'**
  String profilesDeleteSubscriptionMessage(String name, int count);

  /// No description provided for @importTitle.
  ///
  /// In en, this message translates to:
  /// **'Import link'**
  String get importTitle;

  /// No description provided for @importInputLabel.
  ///
  /// In en, this message translates to:
  /// **'Profile URI or subscription URL'**
  String get importInputLabel;

  /// No description provided for @importInputHint.
  ///
  /// In en, this message translates to:
  /// **'Paste vless://, vmess://, trojan://, ss://, hy2://, or https:// link'**
  String get importInputHint;

  /// No description provided for @importSubscriptionNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Subscription name (optional)'**
  String get importSubscriptionNameLabel;

  /// No description provided for @importDetectedProfile.
  ///
  /// In en, this message translates to:
  /// **'Single profile detected'**
  String get importDetectedProfile;

  /// No description provided for @importDetectedSubscription.
  ///
  /// In en, this message translates to:
  /// **'Subscription URL detected'**
  String get importDetectedSubscription;

  /// No description provided for @importUnrecognizedLink.
  ///
  /// In en, this message translates to:
  /// **'Unrecognized link format'**
  String get importUnrecognizedLink;

  /// No description provided for @importProtocolLabel.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get importProtocolLabel;

  /// No description provided for @importServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get importServerLabel;

  /// No description provided for @importHysteria2Warning.
  ///
  /// In en, this message translates to:
  /// **'Hysteria2 profiles can be saved, but the current Android Xray core does not support connecting to Hysteria2 yet.'**
  String get importHysteria2Warning;

  /// No description provided for @importClipboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'Clipboard is empty'**
  String get importClipboardEmpty;

  /// No description provided for @importWorking.
  ///
  /// In en, this message translates to:
  /// **'Importing...'**
  String get importWorking;

  /// No description provided for @importProfileSaved.
  ///
  /// In en, this message translates to:
  /// **'Profile saved'**
  String get importProfileSaved;

  /// No description provided for @importSubscriptionSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Imported 1 profile} other{Imported {count} profiles}}'**
  String importSubscriptionSaved(int count);

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsLanguageTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// No description provided for @settingsLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// No description provided for @settingsLanguageArabic.
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get settingsLanguageArabic;

  /// No description provided for @settingsLanguageRussian.
  ///
  /// In en, this message translates to:
  /// **'Русский'**
  String get settingsLanguageRussian;

  /// No description provided for @settingsThemeTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsThemeTitle;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy & storage'**
  String get settingsPrivacyTitle;

  /// No description provided for @settingsPrivacySummary.
  ///
  /// In en, this message translates to:
  /// **'Zero logging. Profiles are encrypted locally on this device.'**
  String get settingsPrivacySummary;

  /// No description provided for @settingsPrivacyDetails.
  ///
  /// In en, this message translates to:
  /// **'Stored with AES-256-GCM encryption protected by Android Keystore. Subscriptions use HTTPS only, with no telemetry or crash logs.'**
  String get settingsPrivacyDetails;

  /// No description provided for @settingsLicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Open-source licenses'**
  String get settingsLicensesTitle;

  /// No description provided for @settingsLicensesSummary.
  ///
  /// In en, this message translates to:
  /// **'Uses libXray (MIT) and Xray-core (MPL-2.0).'**
  String get settingsLicensesSummary;

  /// No description provided for @settingsLicensesViewAll.
  ///
  /// In en, this message translates to:
  /// **'View notices'**
  String get settingsLicensesViewAll;

  /// No description provided for @settingsAboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAboutTitle;

  /// No description provided for @settingsAboutVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsAboutVersionLabel;

  /// No description provided for @settingsAboutDescription.
  ///
  /// In en, this message translates to:
  /// **'Private, zero-logging VPN client for Android powered by Xray-core.'**
  String get settingsAboutDescription;

  /// No description provided for @settingsDeviceIdTitle.
  ///
  /// In en, this message translates to:
  /// **'Subscription device ID'**
  String get settingsDeviceIdTitle;

  /// No description provided for @settingsDeviceIdToggleTitle.
  ///
  /// In en, this message translates to:
  /// **'Send app device ID with subscriptions'**
  String get settingsDeviceIdToggleTitle;

  /// No description provided for @settingsDeviceIdToggleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Generates a random encrypted ID stored only in this app and sends it as the x-hwid header when fetching subscriptions. No hardware or system IDs are used.'**
  String get settingsDeviceIdToggleSubtitle;

  /// No description provided for @settingsDeviceIdResetButton.
  ///
  /// In en, this message translates to:
  /// **'Reset device ID'**
  String get settingsDeviceIdResetButton;

  /// No description provided for @settingsDeviceIdResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset device ID?'**
  String get settingsDeviceIdResetTitle;

  /// No description provided for @settingsDeviceIdResetMessage.
  ///
  /// In en, this message translates to:
  /// **'This will replace the app\'s random device ID with a new one. Your subscription provider may count it as a new device toward your device limit.'**
  String get settingsDeviceIdResetMessage;

  /// No description provided for @settingsDeviceIdResetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get settingsDeviceIdResetConfirm;

  /// No description provided for @settingsDeviceIdResetSuccess.
  ///
  /// In en, this message translates to:
  /// **'Device ID reset.'**
  String get settingsDeviceIdResetSuccess;

  /// No description provided for @errorInvalidUri.
  ///
  /// In en, this message translates to:
  /// **'The link format is invalid.'**
  String get errorInvalidUri;

  /// No description provided for @errorInputTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The input is too large to process.'**
  String get errorInputTooLarge;

  /// No description provided for @errorUnsupportedProtocol.
  ///
  /// In en, this message translates to:
  /// **'This protocol is not supported by the current VPN core.'**
  String get errorUnsupportedProtocol;

  /// No description provided for @errorUnsupportedTransport.
  ///
  /// In en, this message translates to:
  /// **'This transport type is not supported.'**
  String get errorUnsupportedTransport;

  /// No description provided for @errorUnsupportedSecurity.
  ///
  /// In en, this message translates to:
  /// **'This security mode is not supported.'**
  String get errorUnsupportedSecurity;

  /// No description provided for @errorUnsupportedFeature.
  ///
  /// In en, this message translates to:
  /// **'This profile uses an unsupported feature.'**
  String get errorUnsupportedFeature;

  /// No description provided for @errorMissingRequiredField.
  ///
  /// In en, this message translates to:
  /// **'The profile is missing a required field.'**
  String get errorMissingRequiredField;

  /// No description provided for @errorInvalidHost.
  ///
  /// In en, this message translates to:
  /// **'The server address is invalid.'**
  String get errorInvalidHost;

  /// No description provided for @errorInvalidPort.
  ///
  /// In en, this message translates to:
  /// **'The server port is invalid.'**
  String get errorInvalidPort;

  /// No description provided for @errorInvalidEncoding.
  ///
  /// In en, this message translates to:
  /// **'The link encoding is invalid.'**
  String get errorInvalidEncoding;

  /// No description provided for @errorInvalidJson.
  ///
  /// In en, this message translates to:
  /// **'The configuration data is not valid JSON.'**
  String get errorInvalidJson;

  /// No description provided for @errorEmptySubscription.
  ///
  /// In en, this message translates to:
  /// **'The subscription did not contain any valid profiles.'**
  String get errorEmptySubscription;

  /// No description provided for @errorInvalidConfig.
  ///
  /// In en, this message translates to:
  /// **'The generated VPN configuration is invalid.'**
  String get errorInvalidConfig;

  /// No description provided for @errorLoggingNotDisabled.
  ///
  /// In en, this message translates to:
  /// **'Refused to start because zero-logging verification failed.'**
  String get errorLoggingNotDisabled;

  /// No description provided for @errorInvalidStorageKey.
  ///
  /// In en, this message translates to:
  /// **'Secure storage key is invalid.'**
  String get errorInvalidStorageKey;

  /// No description provided for @errorStorageDecryptionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not decrypt saved profiles.'**
  String get errorStorageDecryptionFailed;

  /// No description provided for @errorStorageCorrupted.
  ///
  /// In en, this message translates to:
  /// **'Saved profile storage is corrupted.'**
  String get errorStorageCorrupted;

  /// No description provided for @errorStorageReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read saved profiles.'**
  String get errorStorageReadFailed;

  /// No description provided for @errorStorageWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save changes to encrypted storage.'**
  String get errorStorageWriteFailed;

  /// No description provided for @errorRuntimeStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not start the VPN tunnel.'**
  String get errorRuntimeStartFailed;

  /// No description provided for @errorRuntimeStopFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not stop the VPN tunnel cleanly.'**
  String get errorRuntimeStopFailed;

  /// No description provided for @errorUnknown.
  ///
  /// In en, this message translates to:
  /// **'An unexpected error occurred.'**
  String get errorUnknown;

  /// No description provided for @errorSubscriptionInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Subscription links must use HTTPS.'**
  String get errorSubscriptionInvalidUrl;

  /// No description provided for @errorSubscriptionFetchFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the subscription link on your current network. Check your connection and try again.'**
  String get errorSubscriptionFetchFailed;

  /// No description provided for @homeServersSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get homeServersSectionTitle;

  /// No description provided for @homeTestAllButton.
  ///
  /// In en, this message translates to:
  /// **'Test all'**
  String get homeTestAllButton;

  /// No description provided for @homeStopTestButton.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get homeStopTestButton;

  /// No description provided for @homeRefreshSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get homeRefreshSubscriptions;

  /// No description provided for @homeSubscriptionDaysLeft.
  ///
  /// In en, this message translates to:
  /// **'Days left'**
  String get homeSubscriptionDaysLeft;

  /// No description provided for @homeSubscriptionExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get homeSubscriptionExpired;

  /// No description provided for @homeSubscriptionUsageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Usage data not provided by the provider'**
  String get homeSubscriptionUsageUnavailable;

  /// No description provided for @homeSubscriptionUnlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get homeSubscriptionUnlimited;

  /// No description provided for @windowsTunAdminTitle.
  ///
  /// In en, this message translates to:
  /// **'Administrator privileges required'**
  String get windowsTunAdminTitle;

  /// No description provided for @windowsTunAdminMessage.
  ///
  /// In en, this message translates to:
  /// **'TUN mode routes all device traffic and requires running ELARABY VPN as Administrator. Relaunch as Administrator now?'**
  String get windowsTunAdminMessage;

  /// No description provided for @windowsTunRelaunchAction.
  ///
  /// In en, this message translates to:
  /// **'Relaunch as Admin'**
  String get windowsTunRelaunchAction;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
    case 'ru':
      return AppLocalizationsRu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
