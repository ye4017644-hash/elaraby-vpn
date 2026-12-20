# ملاحظات وتراخيص الطرف الثالث (Third-Party Notices)

يعتمد مشروع **ELARABY VPN** على مكونات ومكتبات مفتوحة المصدر. يوضح هذا الملف إسناد الحقوق وتراخيص المكونات المستخدمة في المشروع، ويتم تحديثه مع كل مكتبة تُضاف خلال مراحل التطوير.

---

## 1. النواة الأساسية (Core Engine)

### sing-box (`libbox`)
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
| `sing-box` (`libbox` `v1.14.10` / `arm64-v8a`) | نواة اتصال VPN | `GPL-3.0-or-later` | مربوط محلياً (الخطوة 4c) |
| `cryptography` | تشفير التخزين المحلي (`AES-256-GCM`) | `Apache-2.0` | مُدمج (الخطوة 3a) |
| مكتبة مسح QR | استيراد البروفايلات عبر الكاميرا | يُضاف عند الاعتماد | قيد التحديد (الخطوة 6) |

---

## 4. الإتاحة داخل التطبيق
سيتم عرض نص رخصة المشروع (`LICENSE`) ومحتوى هذا الملف داخل شاشة **الإعدادات ← التراخيص وملاحظات الطرف الثالث** في الإصدار الأول (V1).