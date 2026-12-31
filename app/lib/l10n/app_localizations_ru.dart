// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'ELARABY VPN';

  @override
  String get navHome => 'Главная';

  @override
  String get navProfiles => 'Профили';

  @override
  String get navSettings => 'Настройки';

  @override
  String get actionCancel => 'Отмена';

  @override
  String get actionDelete => 'Удалить';

  @override
  String get actionSave => 'Сохранить';

  @override
  String get actionImport => 'Импорт';

  @override
  String get actionRefresh => 'Обновить';

  @override
  String get actionRetry => 'Повторить';

  @override
  String get actionPaste => 'Вставить';

  @override
  String get actionClear => 'Очистить';

  @override
  String get actionClose => 'Закрыть';

  @override
  String get homeStatusDisconnected => 'Отключено';

  @override
  String get homeStatusConnecting => 'Подключение...';

  @override
  String get homeStatusConnected => 'Подключено';

  @override
  String get homeStatusDisconnecting => 'Отключение...';

  @override
  String get homeStatusError => 'Ошибка подключения';

  @override
  String get homeConnect => 'Подключить';

  @override
  String get homeDisconnect => 'Отключить';

  @override
  String get homeActiveProfileLabel => 'Активный профиль';

  @override
  String get homeNoProfileSelected => 'Профиль не выбран';

  @override
  String get homeSelectProfileHint =>
      'Выберите профиль на вкладке «Профили», чтобы подключиться.';

  @override
  String get homeGoToProfiles => 'Открыть профили';

  @override
  String get homeNotificationPermissionNotice =>
      'Разрешение на уведомления отключено. VPN-туннель продолжит работать без уведомления о состоянии.';

  @override
  String get profilesTitle => 'Профили';

  @override
  String get profilesEmptyTitle => 'Профилей пока нет';

  @override
  String get profilesEmptySubtitle =>
      'Импортируйте ссылку профиля или подписки, чтобы начать.';

  @override
  String get profilesImportButton => 'Импорт';

  @override
  String get profilesSectionSubscriptions => 'Подписки';

  @override
  String get profilesSectionManual => 'Отдельные профили';

  @override
  String get profilesActiveBadge => 'Активен';

  @override
  String profilesCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count профиля',
      many: '$count профилей',
      few: '$count профиля',
      one: '$count профиль',
      zero: '0 профилей',
    );
    return '$_temp0';
  }

  @override
  String profilesLastUpdated(String timestamp) {
    return 'Обновлено: $timestamp';
  }

  @override
  String get profilesNeverUpdated => 'Ещё не обновлялось';

  @override
  String get profilesRefreshing => 'Обновление...';

  @override
  String get profilesDeleteProfileTitle => 'Удалить профиль?';

  @override
  String profilesDeleteProfileMessage(String name) {
    return 'Удалить «$name» из сохранённых профилей?';
  }

  @override
  String get profilesDeleteSubscriptionTitle => 'Удалить подписку?';

  @override
  String profilesDeleteSubscriptionMessage(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Подписка «$name» и все связанные с ней сохранённые профили ($count) будут удалены.',
      many:
          'Подписка «$name» и все связанные с ней $count сохранённых профилей будут удалены.',
      few:
          'Подписка «$name» и все связанные с ней $count сохранённых профиля будут удалены.',
      one:
          'Подписка «$name» и связанный с ней $count сохранённый профиль будут удалены.',
      zero:
          'Подписка «$name» будет удалена. Связанных сохранённых профилей нет.',
    );
    return '$_temp0';
  }

  @override
  String get importTitle => 'Импорт ссылки';

  @override
  String get importInputLabel => 'URI профиля или URL подписки';

  @override
  String get importInputHint =>
      'Вставьте ссылку vless://, vmess://, trojan://, ss://, hy2:// или https://';

  @override
  String get importSubscriptionNameLabel => 'Название подписки (необязательно)';

  @override
  String get importDetectedProfile => 'Обнаружен отдельный профиль';

  @override
  String get importDetectedSubscription => 'Обнаружен URL подписки';

  @override
  String get importUnrecognizedLink => 'Нераспознанный формат ссылки';

  @override
  String get importProtocolLabel => 'Протокол';

  @override
  String get importServerLabel => 'Сервер';

  @override
  String get importHysteria2Warning =>
      'Профили Hysteria2 можно сохранить, но текущее ядро Xray для Android пока не поддерживает подключение по Hysteria2.';

  @override
  String get importClipboardEmpty => 'Буфер обмена пуст';

  @override
  String get importWorking => 'Импорт...';

  @override
  String get importProfileSaved => 'Профиль сохранён';

  @override
  String importSubscriptionSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Импортировано профилей: $count',
      many: 'Импортировано $count профилей',
      few: 'Импортировано $count профиля',
      one: 'Импортирован $count профиль',
      zero: 'Профили не импортированы',
    );
    return '$_temp0';
  }

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get settingsLanguageTitle => 'Язык';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsLanguageArabic => 'العربية';

  @override
  String get settingsLanguageRussian => 'Русский';

  @override
  String get settingsThemeTitle => 'Оформление';

  @override
  String get settingsThemeSystem => 'Как в системе';

  @override
  String get settingsThemeLight => 'Светлая';

  @override
  String get settingsThemeDark => 'Тёмная';

  @override
  String get settingsPrivacyTitle => 'Конфиденциальность и хранение';

  @override
  String get settingsPrivacySummary =>
      'Без логов. Профили шифруются локально на этом устройстве.';

  @override
  String get settingsPrivacyDetails =>
      'Данные хранятся с шифрованием AES-256-GCM под защитой Android Keystore. Подписки используют только HTTPS, без телеметрии и журналов сбоев.';

  @override
  String get settingsLicensesTitle => 'Лицензии открытого ПО';

  @override
  String get settingsLicensesSummary =>
      'Использует libXray (MIT) и Xray-core (MPL-2.0).';

  @override
  String get settingsLicensesViewAll => 'Показать уведомления';

  @override
  String get settingsAboutTitle => 'О приложении';

  @override
  String get settingsAboutVersionLabel => 'Версия';

  @override
  String get settingsAboutDescription =>
      'Приватный VPN-клиент без логов для Android на базе Xray-core.';

  @override
  String get settingsDeviceIdTitle => 'ID устройства для подписок';

  @override
  String get settingsDeviceIdToggleTitle =>
      'Отправлять ID устройства приложения с подписками';

  @override
  String get settingsDeviceIdToggleSubtitle =>
      'Создаёт случайный зашифрованный идентификатор, хранящийся только в этом приложении, и отправляет его в заголовке x-hwid при загрузке подписок. Аппаратные и системные идентификаторы не используются.';

  @override
  String get settingsDeviceIdResetButton => 'Сбросить ID устройства';

  @override
  String get settingsDeviceIdResetTitle => 'Сбросить ID устройства?';

  @override
  String get settingsDeviceIdResetMessage =>
      'Текущий случайный ID устройства приложения будет заменён новым. Поставщик подписки может учесть его как новое устройство в лимите устройств.';

  @override
  String get settingsDeviceIdResetConfirm => 'Сбросить';

  @override
  String get settingsDeviceIdResetSuccess => 'ID устройства сброшен.';

  @override
  String get errorInvalidUri => 'Неверный формат ссылки.';

  @override
  String get errorInputTooLarge =>
      'Введённые данные слишком велики для обработки.';

  @override
  String get errorUnsupportedProtocol =>
      'Этот протокол не поддерживается текущим ядром VPN.';

  @override
  String get errorUnsupportedTransport =>
      'Этот тип транспорта не поддерживается.';

  @override
  String get errorUnsupportedSecurity =>
      'Этот режим безопасности не поддерживается.';

  @override
  String get errorUnsupportedFeature =>
      'В профиле используется неподдерживаемая функция.';

  @override
  String get errorMissingRequiredField =>
      'В профиле отсутствует обязательное поле.';

  @override
  String get errorInvalidHost => 'Некорректный адрес сервера.';

  @override
  String get errorInvalidPort => 'Некорректный порт сервера.';

  @override
  String get errorInvalidEncoding => 'Некорректная кодировка ссылки.';

  @override
  String get errorInvalidJson =>
      'Данные конфигурации не являются корректным JSON.';

  @override
  String get errorEmptySubscription =>
      'Подписка не содержит действительных профилей.';

  @override
  String get errorInvalidConfig =>
      'Сформированная конфигурация VPN некорректна.';

  @override
  String get errorLoggingNotDisabled =>
      'Запуск отклонён: не пройдена проверка полного отключения логов.';

  @override
  String get errorInvalidStorageKey =>
      'Некорректный ключ защищённого хранилища.';

  @override
  String get errorStorageDecryptionFailed =>
      'Не удалось расшифровать сохранённые профили.';

  @override
  String get errorStorageCorrupted =>
      'Хранилище сохранённых профилей повреждено.';

  @override
  String get errorStorageReadFailed =>
      'Не удалось прочитать сохранённые профили.';

  @override
  String get errorStorageWriteFailed =>
      'Не удалось сохранить изменения в зашифрованное хранилище.';

  @override
  String get errorRuntimeStartFailed => 'Не удалось запустить VPN-туннель.';

  @override
  String get errorRuntimeStopFailed =>
      'Не удалось корректно остановить VPN-туннель.';

  @override
  String get errorUnknown => 'Произошла непредвиденная ошибка.';

  @override
  String get errorSubscriptionInvalidUrl =>
      'Ссылки подписок должны использовать HTTPS.';

  @override
  String get errorSubscriptionFetchFailed =>
      'Не удалось подключиться к ссылке подписки в текущей сети. Проверьте интернет и попробуйте снова.';

  @override
  String get homeServersSectionTitle => 'Серверы';

  @override
  String get homeTestAllButton => 'Проверить все';

  @override
  String get homeStopTestButton => 'Стоп';

  @override
  String get homeRefreshSubscriptions => 'Обновить';

  @override
  String get homeSubscriptionDaysLeft => 'Осталось дней';

  @override
  String get homeSubscriptionExpired => 'Истекла';

  @override
  String get homeSubscriptionUsageUnavailable =>
      'Данные об использовании не предоставлены провайдером';

  @override
  String get homeSubscriptionUnlimited => 'Безлимит';

  @override
  String get windowsTunAdminTitle => 'Требуются права администратора';

  @override
  String get windowsTunAdminMessage =>
      'Режим TUN направляет весь трафик устройства и требует запуска ELARABY VPN от имени администратора. Перезапустить сейчас?';

  @override
  String get windowsTunRelaunchAction => 'Перезапустить';
}
