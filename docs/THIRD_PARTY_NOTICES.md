# ملاحظات وتراخيص الطرف الثالث (Third-Party Notices)

يعتمد مشروع **ELARABY VPN** على مكونات ومكتبات مفتوحة المصدر. يوضح هذا الملف إسناد الحقوق وتراخيص المكونات المستخدمة في المشروع، ويتم تحديثه مع كل مكتبة تُضاف خلال مراحل التطوير.

---

## 1. النواة الأساسية (Core Engine)

### Xray-core (`v26.11.9`) — Android & Windows
- **الوصف:** النواة المسؤولة عن تنفيذ بروتوكولات الاتصال (VLESS / VMess / Trojan / Shadowsocks / Hysteria2) على أندرويد (عبر `libXray`) وعلى ويندوز (الثنائي الرسمي `xray.exe` فقط بدون ملفات بيانات إضافية).
- **المصدر الرسمي:** https://github.com/XTLS/Xray-core
- **الإصدار المعتمد:** `v26.11.9`
- **بصمة التحقق الرسمية لنسخة ويندوز (`Xray-windows-64.zip` — `SHA-256`):**
  `1262522266337b824f07beb8e1375786b437683b3890105469088f8e17e0a69d`
- **بصمة التحقق لملف `xray.exe` المستخرج (`SHA-256`):**
  `1ca7a2cf61ba2c5d20b21a80d405b57933939751081cb289f07bd8ddf7cc3185`
- **الترخيص:** Mozilla Public License Version 2.0 (`MPL-2.0`)
- **حقوق النشر:** Copyright (C) XTLS Contributors

### libXray (`v26.11.9`) — Android
- **الوصف:** طبقة الربط الأصلية لتشغيل `Xray-core` على أندرويد (`arm64-v8a`).
- **المصدر الرسمي:** https://github.com/XTLS/libXray
- **الترخيص:** MIT License (`MIT`)

### Wintun (`v0.14.1`) — Windows TUN
- **الوصف:** درايفر واجهة TUN الخفيف والرسمي من WireGuard المستخدم لوضع TUN على ويندوز (`amd64/wintun.dll` فقط).
- **المصدر الرسمي:** https://www.wintun.net/
- **الإصدار المعتمد:** `v0.14.1`
- **بصمة التحقق الرسمية للأرشيف (`wintun-0.14.1.zip` — `SHA-256`):**
  `07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51`
- **بصمة التحقق لملف `wintun.dll` المستخرج (`amd64` — `SHA-256`):**
  `e5da8447dc2c320edc0fc52fa01885c103de8c118481f683643cacc3220dafce`
- **التوقيع الرقمي:** موقّع رقمياً بواسطة `WireGuard LLC` (`Authenticode: Valid`).
- **الترخيص:** GNU General Public License v2.0 (`GPL-2.0`)
- **حقوق النشر:** Copyright (C) WireGuard LLC

### sing-box (`libbox`) — إرث المرحلة الأولى (غير مستخدم في التشغيل الحالي)
- **الوصف:** منصة البروكسي والنواة المسؤولة عن إنشاء وإدارة نفق الاتصال الفعلي (`libbox` / `sing-box`).
- **المصدر الرسمي:** https://github.com/SagerNet/sing-box
- **الإصدار المثبّت:** `v1.14.10`
- **رقم الـ Commit المثبّت:** `b6687472371b340a3eb800beeba34d899c5df659`
- **طريقة البناء:** مبنية مباشرةً من المصدر الرسمي عبر GitHub Actions (`.github/workflows/build-libbox.yml`) دون أي ملفات جاهزة من طرف ثالث.
- **المعمارية ومستوى API:** `arm64-v8a` فقط (Android API 24+).
- **أمر البناء المعتمد محلياً (لحصر مكتبات Flutter و`libbox` على `arm64-v8a` فقط):**
  `flutter build apk --debug --target-platform android-arm64`
  *(أمر `flutter build apk --debug` بدون `--target-platform` يضمّن مكتبات Flutter لكل المعماريات، لذا يُستخدم الخيار `--target-platform android-arm64` عند بناء والتحقق من نسخة `arm64-v8a` فقط.)*
- **بصمة التحقق (`SHA-256` لملف `libbox.aar`):**
  `f0ffa9b746c234169dff4aeebc52d13418aef57add5b93ec1f5ad0f0bc633bdc`
- **الترخيص:** GNU General Public License v3.0 or later (`GPL-3.0-or-later`)
- **حقوق النشر:** Copyright (C) SagerNet Contributors

> يتوافق ترخيص مشروع ELARABY VPN (`GPL-3.0`) بالكامل مع متطلبات ترخيص `sing-box`.

---

## 2. مكتبات التشفير والتخزين (Engine Dependencies)

### cryptography (Dart)
- **الوصف:** مكتبة التشفير المستخدمة لتوفير تشفير `AES-256-GCM` الموثّق (AEAD) لطبقة التخزين المحلي المشفر داخل `engine/lib/storage/`.
- **المصدر الرسمي:** https://github.com/dint-dev/cryptography
- **الترخيص:** Apache License 2.0 (`Apache-2.0`)
- **حقوق النشر:** Copyright (C) Dint-dev Contributors

---

## 3. ملخص مكتبات التطبيق والنواة

| المكون / المكتبة | الاستخدام | الترخيص | الحالة |
| :--- | :--- | :--- | :--- |
| `Xray-core` (`v26.11.9`) | نواة اتصال VPN (أندرويد وويندوز) | `MPL-2.0` | مُعتمد وموثّق البصمة |
| `libXray` (`v26.11.9`) | ربط Xray-core على أندرويد | `MIT` | مُدمج على أندرويد |
| `Wintun` (`v0.14.1` / `amd64`) | درايفر TUN على ويندوز | `GPL-2.0` | مُعتمد وموثّق البصمة والتوقيع |
| `sing-box` (`libbox` `v1.14.10` / `arm64-v8a`) | نواة المرحلة الأولى | `GPL-3.0-or-later` | غير مستخدم حالياً |
| `cryptography` | تشفير التخزين المحلي (`AES-256-GCM`) | `Apache-2.0` | مُدمج (الخطوة 3a) |
| مكتبة مسح QR | استيراد البروفايلات عبر الكاميرا | يُضاف عند الاعتماد | قيد التحديد (الخطوة 6) |

---

## 4. الإتاحة داخل التطبيق
سيتم عرض نص رخصة المشروع (`LICENSE`) ومحتوى هذا الملف داخل شاشة **الإعدادات ← التراخيص وملاحظات الطرف الثالث** في الإصدار الأول (V1).