// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'ELARABY VPN';

  @override
  String get navHome => 'الرئيسية';

  @override
  String get navProfiles => 'الملفات';

  @override
  String get navSettings => 'الإعدادات';

  @override
  String get actionCancel => 'إلغاء';

  @override
  String get actionDelete => 'حذف';

  @override
  String get actionSave => 'حفظ';

  @override
  String get actionImport => 'استيراد';

  @override
  String get actionRefresh => 'تحديث';

  @override
  String get actionRetry => 'إعادة المحاولة';

  @override
  String get actionPaste => 'لصق';

  @override
  String get actionClear => 'مسح';

  @override
  String get actionClose => 'إغلاق';

  @override
  String get homeStatusDisconnected => 'غير متصل';

  @override
  String get homeStatusConnecting => 'جارٍ الاتصال...';

  @override
  String get homeStatusConnected => 'متصل';

  @override
  String get homeStatusDisconnecting => 'جارٍ قطع الاتصال...';

  @override
  String get homeStatusError => 'خطأ في الاتصال';

  @override
  String get homeConnect => 'اتصال';

  @override
  String get homeDisconnect => 'قطع الاتصال';

  @override
  String get homeActiveProfileLabel => 'الملف النشط';

  @override
  String get homeNoProfileSelected => 'لم يتم اختيار ملف';

  @override
  String get homeSelectProfileHint => 'اختر ملفاً من تبويب الملفات للاتصال.';

  @override
  String get homeGoToProfiles => 'فتح الملفات';

  @override
  String get homeNotificationPermissionNotice =>
      'إذن الإشعارات غير مفعّل. سيستمر نفق VPN في العمل دون إشعار الحالة.';

  @override
  String get profilesTitle => 'الملفات';

  @override
  String get profilesEmptyTitle => 'لا توجد ملفات بعد';

  @override
  String get profilesEmptySubtitle => 'استورد رابط ملف أو رابط اشتراك للبدء.';

  @override
  String get profilesImportButton => 'استيراد';

  @override
  String get profilesSectionSubscriptions => 'الاشتراكات';

  @override
  String get profilesSectionManual => 'ملفات فردية';

  @override
  String get profilesActiveBadge => 'نشط';

  @override
  String profilesCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ملف',
      many: '$count ملفاً',
      few: '$count ملفات',
      two: 'ملفان',
      one: 'ملف واحد',
      zero: '0 ملفات',
    );
    return '$_temp0';
  }

  @override
  String profilesLastUpdated(String timestamp) {
    return 'آخر تحديث: $timestamp';
  }

  @override
  String get profilesNeverUpdated => 'لم يتم التحديث بعد';

  @override
  String get profilesRefreshing => 'جارٍ التحديث...';

  @override
  String get profilesDeleteProfileTitle => 'حذف الملف؟';

  @override
  String profilesDeleteProfileMessage(String name) {
    return 'هل تريد إزالة «$name» من الملفات المحفوظة؟';
  }

  @override
  String get profilesDeleteSubscriptionTitle => 'حذف الاشتراك؟';

  @override
  String profilesDeleteSubscriptionMessage(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'سيتم حذف «$name» وجميع ملفاته المحفوظة ($count ملف).',
      many: 'سيتم حذف «$name» وجميع ملفاته المحفوظة ($count ملفاً).',
      few: 'سيتم حذف «$name» وجميع ملفاته المحفوظة ($count ملفات).',
      two: 'سيتم حذف «$name» والملفين المحفوظين المرتبطين به.',
      one: 'سيتم حذف «$name» والملف المحفوظ المرتبط به (ملف واحد).',
      zero: 'سيتم حذف «$name». لا توجد ملفات محفوظة مرتبطة بهذا الاشتراك.',
    );
    return '$_temp0';
  }

  @override
  String get importTitle => 'استيراد رابط';

  @override
  String get importInputLabel => 'رابط ملف أو رابط اشتراك';

  @override
  String get importInputHint =>
      'الصق رابط vless:// أو vmess:// أو trojan:// أو ss:// أو hy2:// أو https://';

  @override
  String get importSubscriptionNameLabel => 'اسم الاشتراك (اختياري)';

  @override
  String get importDetectedProfile => 'تم التعرف على ملف فردي';

  @override
  String get importDetectedSubscription => 'تم التعرف على رابط اشتراك';

  @override
  String get importUnrecognizedLink => 'صيغة الرابط غير معروفة';

  @override
  String get importProtocolLabel => 'البروتوكول';

  @override
  String get importServerLabel => 'الخادم';

  @override
  String get importHysteria2Warning =>
      'يمكن حفظ ملفات Hysteria2، لكن نواة Xray الحالية على أندرويد لا تدعم الاتصال ببروتوكول Hysteria2 بعد.';

  @override
  String get importClipboardEmpty => 'الحافظة فارغة';

  @override
  String get importWorking => 'جارٍ الاستيراد...';

  @override
  String get importProfileSaved => 'تم حفظ الملف';

  @override
  String importSubscriptionSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم استيراد $count ملف',
      many: 'تم استيراد $count ملفاً',
      few: 'تم استيراد $count ملفات',
      two: 'تم استيراد ملفين',
      one: 'تم استيراد ملف واحد',
      zero: 'لم يتم استيراد أي ملفات',
    );
    return '$_temp0';
  }

  @override
  String get settingsTitle => 'الإعدادات';

  @override
  String get settingsLanguageTitle => 'اللغة';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsLanguageArabic => 'العربية';

  @override
  String get settingsLanguageRussian => 'Русский';

  @override
  String get settingsThemeTitle => 'المظهر';

  @override
  String get settingsThemeSystem => 'افتراضي النظام';

  @override
  String get settingsThemeLight => 'فاتح';

  @override
  String get settingsThemeDark => 'داكن';

  @override
  String get settingsPrivacyTitle => 'الخصوصية والتخزين';

  @override
  String get settingsPrivacySummary =>
      'دون أي سجلات. تُحفظ الملفات مشفّرة محلياً على هذا الجهاز.';

  @override
  String get settingsPrivacyDetails =>
      'تُحفظ البيانات بتشفير AES-256-GCM المحمي عبر Android Keystore. تستخدم الاشتراكات بروتوكول HTTPS فقط دون أي تتبع أو سجلات أعطال.';

  @override
  String get settingsLicensesTitle => 'تراخيص المصادر المفتوحة';

  @override
  String get settingsLicensesSummary =>
      'يستخدم libXray (MIT) وXray-core (MPL-2.0).';

  @override
  String get settingsLicensesViewAll => 'عرض الإشعارات';

  @override
  String get settingsAboutTitle => 'حول التطبيق';

  @override
  String get settingsAboutVersionLabel => 'الإصدار';

  @override
  String get settingsAboutDescription =>
      'عميل VPN خاص ودون أي سجلات لنظام أندرويد، يعتمد على نواة Xray-core.';

  @override
  String get settingsDeviceIdTitle => 'معرّف الجهاز للاشتراكات';

  @override
  String get settingsDeviceIdToggleTitle =>
      'إرسال معرّف الجهاز الخاص بالتطبيق مع الاشتراكات';

  @override
  String get settingsDeviceIdToggleSubtitle =>
      'ينشئ معرّفاً عشوائياً مشفّراً يُحفظ داخل هذا التطبيق فقط ويُرسل في ترويسة x-hwid عند تنزيل الاشتراكات. لا تُستخدم أي معرّفات للأجهزة أو النظام.';

  @override
  String get settingsDeviceIdResetButton => 'إعادة تعيين معرّف الجهاز';

  @override
  String get settingsDeviceIdResetTitle => 'إعادة تعيين معرّف الجهاز؟';

  @override
  String get settingsDeviceIdResetMessage =>
      'سيؤدي هذا إلى استبدال المعرّف العشوائي الخاص بالتطبيق بمعرّف جديد. قد يحتسبه مزوّد الاشتراك كجهاز جديد ضمن حد الأجهزة المسموح به.';

  @override
  String get settingsDeviceIdResetConfirm => 'إعادة تعيين';

  @override
  String get settingsDeviceIdResetSuccess => 'تمت إعادة تعيين معرّف الجهاز.';

  @override
  String get errorInvalidUri => 'صيغة الرابط غير صالحة.';

  @override
  String get errorInputTooLarge =>
      'البيانات المدخلة كبيرة جداً ولا يمكن معالجتها.';

  @override
  String get errorUnsupportedProtocol =>
      'هذا البروتوكول غير مدعوم في نواة VPN الحالية.';

  @override
  String get errorUnsupportedTransport => 'نوع النقل هذا غير مدعوم.';

  @override
  String get errorUnsupportedSecurity => 'وضع الأمان هذا غير مدعوم.';

  @override
  String get errorUnsupportedFeature => 'يستخدم هذا الملف ميزة غير مدعومة.';

  @override
  String get errorMissingRequiredField => 'ينقص هذا الملف حقل مطلوب.';

  @override
  String get errorInvalidHost => 'عنوان الخادم غير صالح.';

  @override
  String get errorInvalidPort => 'منفذ الخادم غير صالح.';

  @override
  String get errorInvalidEncoding => 'ترميز الرابط غير صالح.';

  @override
  String get errorInvalidJson => 'بيانات الإعداد ليست بصيغة JSON صالحة.';

  @override
  String get errorEmptySubscription => 'لم يتضمن الاشتراك أي ملفات صالحة.';

  @override
  String get errorInvalidConfig => 'إعداد VPN المُنشأ غير صالح.';

  @override
  String get errorLoggingNotDisabled =>
      'تم رفض التشغيل لفشل التحقق من تعطيل السجلات بالكامل.';

  @override
  String get errorInvalidStorageKey => 'مفتاح التخزين الآمن غير صالح.';

  @override
  String get errorStorageDecryptionFailed => 'تعذّر فك تشفير الملفات المحفوظة.';

  @override
  String get errorStorageCorrupted => 'ملف التخزين المحفوظ تالف.';

  @override
  String get errorStorageReadFailed => 'تعذّرت قراءة الملفات المحفوظة.';

  @override
  String get errorStorageWriteFailed =>
      'تعذّر حفظ التغييرات في التخزين المشفّر.';

  @override
  String get errorRuntimeStartFailed => 'تعذّر تشغيل نفق VPN.';

  @override
  String get errorRuntimeStopFailed => 'تعذّر إيقاف نفق VPN بشكل سليم.';

  @override
  String get errorUnknown => 'حدث خطأ غير متوقع.';

  @override
  String get errorSubscriptionInvalidUrl =>
      'يجب أن تستخدم روابط الاشتراكات بروتوكول HTTPS.';

  @override
  String get errorSubscriptionFetchFailed =>
      'تعذّر الوصول إلى رابط الاشتراك من شبكتك الحالية. تحقّق من الاتصال أو جرّب مرة أخرى.';

  @override
  String get homeServersSectionTitle => 'الخوادم';

  @override
  String get homeTestAllButton => 'اختبار الكل';

  @override
  String get homeStopTestButton => 'إيقاف';

  @override
  String get homeRefreshSubscriptions => 'تحديث';

  @override
  String get homeSubscriptionDaysLeft => 'الأيام المتبقية';

  @override
  String get homeSubscriptionExpired => 'منتهي';

  @override
  String get homeSubscriptionUsageUnavailable =>
      'بيانات الاستهلاك غير متوفرة من المزود';

  @override
  String get homeSubscriptionUnlimited => 'غير محدود';

  @override
  String get windowsTunAdminTitle => 'مطلوب صلاحيات المسؤول';

  @override
  String get windowsTunAdminMessage =>
      'وضع TUN يوجّه كل حركة مرور الجهاز ويحتاج تشغيل ELARABY VPN كمسؤول. هل تريد إعادة التشغيل كمسؤول الآن؟';

  @override
  String get windowsTunRelaunchAction => 'إعادة التشغيل كمسؤول';
}
