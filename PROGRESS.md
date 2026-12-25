# ملف متابعة مشروع: تطبيق حفظ الفواتير والحسابات (invoice_keeper)

## 1. تعليمات العمل الأساسية (يجب الالتزام بها دائماً)
* إرسال الكود كاملاً لكل ملف بدون أي اختصار أو أجزاء ناقصة.
* العمل خطوة بخطوة: لا تنتقل إلى الخطوة التالية حتى أكتب لك **تم** أو أعطيك الأمر بالمتابعة.
* لا داعي لطلب تشغيل `flutter analyze` ما لم يظهر خطأ في VS Code.
* الواجهة الأساسية باللغة العربية (RTL) مع دعم التبديل إلى الإنجليزية (LTR)، والتطبيق يعمل بدون إنترنت (Offline-First) باستخدام SQLite مع نسخ احتياطي سحابي اختياري عبر Google Drive.
* الالتزام بالهوية البصرية الموحدة المعتمدة في `lib/theme/app_theme.dart` (الأزرق الكحلي `#1E3A8A` للوضع الفاتح + كحلي داكن متناسق للوضع الليلي + خط `Cairo` المحلي).

## 2. معلومات المشروع والبيئة
* **مسار المشروع:** `D:\ali\invoice_keeper`
* **إصدار التطبيق:** `1.0.0+1` (`publish_to: 'none'`)
* **جهاز الاختبار:** `SM N986B`
* **مشروع Google Cloud:** `InvoiceKeeper` (تفعيل Google Drive API، وإنشاء `Web Client ID` و`Android Client ID`)
* **متطلبات البيئة والـ SDK:**
  * `pubspec.yaml`: `sdk: '>=3.4.0 <4.0.0'`
  * `pubspec.lock`: `dart: ">=3.14.0 <4.0.0"` و`flutter: ">=3.47.0"`
* **الخطوط المحلية (`assets/fonts`):**
  * `Cairo-Regular.ttf` (400)
  * `Cairo-SemiBold.ttf` (600)
  * `Cairo-Bold.ttf` (700)
* **الحزم الرئيسية (`dependencies` — المصرَّح بها في `pubspec.yaml` / المثبّتة في `pubspec.lock`):**
  * `flutter` (`sdk: flutter`)
  * `flutter_localizations` (`sdk: flutter`)
  * `sqflite: ^2.3.3+1` (مثبّت: `2.4.8`)
  * `path: ^1.9.0` (مثبّت: `1.9.1`)
  * `path_provider: ^2.1.4` (مثبّت: `2.1.7`)
  * `intl: ^0.20.3` (مثبّت: `0.20.3`)
  * `shared_preferences: ^2.2.3` (مثبّت: `2.5.6`)
  * `pdf: ^3.11.1` (مثبّت: `3.14.0`)
  * `printing: ^5.13.3` (مثبّت: `5.16.0`)
  * `image_picker: ^1.1.2` (مثبّت: `1.2.4`) — اختيار الصور والشعار
  * `local_auth: ^2.3.0` (مثبّت: `2.3.0`) — قفل التطبيق وعمليات الحذف بقفل الهاتف
  * `google_sign_in: ^7.2.0` (مثبّت: `7.2.0`) — تسجيل الدخول بحساب Google للنسخ الاحتياطي
  * `googleapis: ^18.0.0` (مثبّت: `18.0.0`) — Google Drive API
  * `http: ^1.2.2` (مثبّت: `1.7.0`) — طلبات HTTP المرتبطة بخدمات Google
* **حزم التطوير (`dev_dependencies`):**
  * `flutter_test` (`sdk: flutter`)
  * `flutter_lints: ^4.0.0` (مثبّت: `4.0.0`)
* **تقييد الإصدارات (`dependency_overrides`):**
  * `path_provider_android: "<2.3.0"` (مثبّت: `2.2.23`)
  * `shared_preferences_android: "<2.5.0"` (مثبّت: `2.4.28`)
  * الغرض: حل تعارض `jni 1.3.0` و`androidx.datastore` (مع إبقاء الـ VPN مفعّلاً عند أول تنزيل لمكتبات Gradle/AndroidX مثل `androidx.biometric` عند الحاجة).
* **أبرز إضافات أندرويد الفرعية المثبّتة في `pubspec.lock`:**
  * `google_sign_in_android: 7.2.20`
  * `image_picker_android: 0.8.13+25`
  * `local_auth_android: 1.0.56`
  * `sqflite_android: 2.4.8`

## 3. ما تم إنجازه حتى الآن

### أ. النواة والإعدادات والأمان والمظهر وبناء الإصدار
* **`pubspec.yaml` و`pubspec.lock`** — تعريف خط `Cairo` محلياً وحزم SQLite وPDF والطباعة والملفات واختيار الصور والقفل والنسخ السحابي مع تقييدات أندرويد المذكورة أعلاه.
* **`android/app/src/main/kotlin/com/example/invoice_keeper/MainActivity.kt`** — تعديل الوراثة من `FlutterActivity` إلى `FlutterFragmentActivity` لتشغيل نافذة قفل الهاتف عبر `local_auth`.
* **`android/app/build.gradle.kts`** — إضافة قسم `lint { checkReleaseBuilds = false; abortOnError = false }` لتجاوز خطأ `lintVitalAnalyzeRelease` في مكتبة `image_picker_android` أثناء بناء الـ Release باستخدام Java 17.
* **`lib/theme/app_theme.dart`** — الهوية البصرية الكحلية للوضع الفاتح والوضع الليلي (`darkTheme`) مع دوال مساعدة (`isDark`, `backgroundOf`, `surfaceOf`, `borderOf`, `textPrimaryOf`, `textSecondaryOf`, `cardDecorationOf`) مع الإبقاء على الثوابت القديمة لتوافق باقي الملفات.
* **`lib/services/app_settings_service.dart`** — خدمة الإعدادات المركزية (`ChangeNotifier`): العملة الأساسية، اقتراح السعر (`آخر سعر` / `بدون اقتراح`)، تفعيل عرض الليرة السورية (`show_syp`)، سعر التصريف (`exchange_rate_syp`، افتراضي `13000.0`)، عرض الورق الحراري (`mm80` / `mm58`)، اللغة (`ar` / `en`)، الوضع الليلي (`dark_mode`)، إعادة الضبط الافتراضي `resetToDefaults()`، تنسيق المعادل `formatSypEquivalent()`، وقراءة الأرقام العربية والفارسية والفواصل `parseFlexibleDouble()`.
* **`lib/services/device_auth_service.dart`** — خدمة التحقق بقفل الهاتف (PIN / نمط / كلمة مرور / بصمة) عبر `local_auth`، مع `isLockEnabled()`، `setLockEnabled()`، `authenticate()`، `confirmDeleteWithDeviceLock()`، و`skipLockOnce()`.
* **`lib/widgets/app_lock_gate.dart`** — بوابة قفل التطبيق عند الفتح وعند العودة من الخلفية (تراعي `skipLockOnce()`).
* **`lib/main.dart`** — تحميل `AppSettingsService` قبل تشغيل التطبيق، ربط `ListenableBuilder` مع `lightTheme` / `darkTheme` / `themeMode`، اللغتين `ar_AE` و`en_US`، وبوابة `AppLockGate`.

### ب. النماذج وقاعدة البيانات
* **`lib/models/trader.dart`** — نموذج `Trader` (`id`, `name`, `type`, `phone`, `balance`).
* **`lib/models/item.dart`** — نموذج `ItemModel` (`id`, `name`, `lastPrice`).
* **`lib/models/invoice.dart`** — نماذج `Invoice`, `InvoiceItem`, `TransactionModel`.
* **`lib/database/db_helper.dart`** — قاعدة بيانات `invoice_keeper.db` بخمسة جداول (`traders`, `items`, `invoices`, `invoice_items`, `transactions`) مع `ItemMovement` ودالتَي `closeDatabase()` و`factoryReset()` (يمسح ويعيد إنشاء القاعدة المحلية دون التأثير على النسخ المرفوعة على Google Drive).

### ج. الشاشات الرئيسية والمربوطة حديثاً
* **`lib/screens/settings_screen.dart`** — صفحة إعدادات موحّدة تضم:
  * الأمان: تفعيل/إلغاء قفل التطبيق بقفل الهاتف (مع تحقق قبل التغيير).
  * العملة وسعر التصريف: أزرار سريعة (`$`, `ل.س`, `ل.ت`) وحقل رمز مخصص، مفتاح عرض الليرة السورية، وحقل سعر تصريف بعنوان ثابت **`سعر التصريف (1 دولار = ؟ ل.س)`** مع معاينة حية، مع تعطيل زري **حفظ** تلقائياً طالما لم تتغير القيمة المدخلة عن المحفوظة، واقتراح السعر عند إضافة صنف.
  * النسخ الاحتياطي والطباعة: روابط مباشرة إلى `BackupScreen` و`ThermalPrintScreen` واختيار عرض الورق الافتراضي (`80 mm` / `58 mm`).
  * المظهر واللغة: الوضع الليلي، وتبديل اللغة (العربية / English).
  * منطقة الخطر: إعادة ضبط المصنع (مع تحقق قفل الهاتف إن كان مفعّلاً، وخيار إنشاء نسخة احتياطية محلية قبل المسح).
* **`lib/screens/home_screen.dart`** — لوحة التحكم المربوطة بباقي الشاشات: تحويل بطاقتَي **حسابات العملاء (لنا)** و**حسابات الموردين (علينا)** إلى أزرار تفتح `TransactionsScreen` مفلترة على نوع التاجر وتبويب الفواتير الآجلة، إضافة شريط تنبيه للفواتير الآجلة المفتوحة، ربط إحصائيات الترويسة ببحث الفواتير والإعدادات، فتح `SettingsScreen` مباشرة، معالجة `-0`، ودعم الوضع الليلي واللغة الإنجليزية والليرة السورية.
* **`lib/screens/new_invoice_screen.dart`** — إنشاء فاتورة جديدة **ودعم تعديل فاتورة موجودة بالكامل** (`existingInvoice` و`existingItems`):
  * عند تمرير فاتورة موجودة، تُحمّل الشاشة كامل بياناتها وأصنافها (النوع، التاجر، التاريخ، الأصناف، الخصم، المدفوع، المتبقي) لإضافة أو تعديل أو حذف أي بند بحرية.
  * حفظ/تحديث ذري كامل داخل `db.transaction` (عكس الأثر المالي القديم عند التعديل ← التاجر ← الأصناف ← الفاتورة والبنود ← تطبيق الرصيد الجديد).
  * معاينة دقيقة للرصيد الجديد، استبدال `Autocomplete` بـ `RawAutocomplete` مع `LayoutBuilder` لحل مشكلة المؤشر العربي، تحقق حسابي ودعم الأرقام العربية، حماية الخروج (`PopScope`)، نافذة ما بعد الحفظ/التحديث (PDF مشاركة/طباعة، طباعة حرارية، انتقال مباشر للتحصيل والمديونية عند وجود متبقٍ)، ودعم الوضع الليلي واللغة والليرة السورية.
* **`lib/screens/invoices_search_screen.dart`** — إضافة زر **تعديل الفاتورة** (أيقونة القلم) داخل نافذة تفاصيل الفاتورة لفتحها كاملة في `NewInvoiceScreen` وتحديث البيانات تلقائياً بعد الحفظ، إلى جانب زر **تسديد** مباشر ضمن `db.transaction`، شارات حالة واضحة، حماية الحذف بقفل الهاتف مع خيار خصم المتبقي من رصيد التاجر، ودعم الوضع الليلي واللغة والليرة السورية.
* **`lib/screens/traders_screen.dart`** — إضافة زر **تعديل الفاتورة** داخل كشف حساب التاجر (تبويبَي الآجلة وكل الفواتير) لفتح الفاتورة كاملة في `NewInvoiceScreen` وتحديث كشف الحساب تلقائياً، عرض عدد ومجموع الفواتير الآجلة المفتوحة لكل تاجر، نافذة تحصيل/مديونية ذكية داخل `db.transaction`، حماية الحذف بقفل الهاتف، ودعم الوضع الليلي واللغة والليرة السورية و`parseFlexibleDouble`.
* **`lib/screens/transactions_screen.dart`** — إضافة زر **تعديل الفاتورة** داخل بطاقات تبويب **الفواتير الآجلة** لفتح الفاتورة كاملة في `NewInvoiceScreen` وتحديث البيانات والأرصدة تلقائياً، تبويبان (**الفواتير الآجلة** و**سجل العمليات**)، دعم `initialTraderType` و`initialTab`، تنفيذ السداد داخل `db.transaction`، ودعم الوضع الليلي واللغة والليرة السورية.
* **`lib/screens/backup_screen.dart`** — محدّث بالكامل لدعم:
  * الوضع الليلي واللغة العربية/الإنجليزية عبر `AppSettingsService` و`AppTheme`.
  * استدعاء `DeviceAuthService.instance.skipLockOnce()` قبل تسجيل الدخول أو تبديل حساب Google ومشاركة ملفات النسخ الاحتياطية لتجنب إعادة القفل غير المقصودة.
  * حماية عمليات حذف النسخ المحلية والسحابية (Google Drive) بقفل الهاتف مع نوافذ تأكيد واضحة.
* **`lib/screens/thermal_print_screen.dart`** — قراءة عرض الورق الافتراضي والعملة والمعادل بالليرة السورية من `AppSettingsService`، ودعم الوضع الليلي واللغة الإنجليزية.
* **`lib/screens/items_screen.dart`** — إدارة الأصناف (جاهز ومحدّث بحسب التأكيد).
* **`lib/screens/items_search_screen.dart`** — بحث الأصناف (جاهز ومحدّث بحسب التأكيد).
* **`lib/screens/my_info_screen.dart`** — معلوماتي والشعار (جاهز ومحدّث بحسب التأكيد).

### د. الخدمات والشاشات الأخرى
* **`lib/services/google_drive_service.dart`** — خدمة Google Drive مع حفظ الجلسة (`connectedEmail`) لتجنب طلب اختيار الحساب عند كل دخول.
* **`lib/services/backup_service.dart`** — النسخ الاحتياطي المحلي والسحابي والاستعادة والمشاركة.
* **`lib/services/pdf_service.dart`** — توليد ومشاركة وطباعة فواتير PDF.
* **`lib/services/thermal_print_service.dart`** — خدمة الطباعة الحرارية (`80mm` / `58mm`).
* **`test/widget_test.dart`** — متوافق مع `InvoiceKeeperApp`.

### هـ. بناء نسخة الإصدار (Release APK)
* تم بناء نسخة الإصدار النهائية بنجاح عبر `flutter build apk --release`:
  * **المسار:** `D:\ali\invoice_keeper\build\app\outputs\flutter-apk\app-release.apk`
  * **الحجم:** `60.9MB` (زمن البناء: `76.8s`).

## 4. ملاحظات فنية مهمة للمتابعة
* **سعر التصريف والليرة التركية:** حقل سعر التصريف مضبوط بصيغة `1 دولار = ؟ ل.س`؛ عند اختيار الدولار (`$`) يعمل التحويل إلى الليرة السورية مباشرة، لكن إذا اختيرت الليرة التركية (`ل.ت`) كعملة أساسية فستحتاج دالة التحويل لاحقاً إلى معامل تصريف منفصل (`TRY -> SYP`) بدلاً من استخدام سعر الدولار.
* **تجنب إعادة القفل غير المقصودة:** تم تفعيل `DeviceAuthService.instance.skipLockOnce()` في `backup_screen.dart`؛ ويُستحسن التحقق من إضافته قبل فتح معرض الصور عبر `image_picker` في `my_info_screen.dart` إذا لوحظت إعادة قفل عند اختيار الشعار.
* **الحماية عند الحذف:** مربوطة حالياً في `settings_screen.dart` (إعادة ضبط المصنع)، و`traders_screen.dart`، و`invoices_search_screen.dart`، و`backup_screen.dart`.
* **الاحتفاظ بالحزم واستعادتها:** ملفا `pubspec.yaml` و`pubspec.lock` هما المرجعان الفعليان للحزم؛ عند نقل المشروع أو إعادة تهيئته يكفي الاحتفاظ بهما وتشغيل `flutter pub get` لاستعادة جميع الحزم الرئيسية والفرعية بالإصدارات المثبّتة.

## 5. نقطة التوقف الحالية والخطوات القادمة (اختيارية)
* **الحالة الحالية:** التطبيق مكتمل ومبني بنجاح كنسخة إصدار (`app-release.apk` بحجم `60.9MB`) مع اكتمال ميزة تعديل الفواتير الكاملة في الشاشات الثلاث، وتحديث `backup_screen.dart`، وحل مشكلة Android Lint.
* **تحسينات مستقبلية اختيارية:**
  1. التحقق من استدعاء `skipLockOnce()` عند اختيار الشعار في `lib/screens/my_info_screen.dart`.
  2. ربط `pdf_service.dart` و`thermal_print_service.dart` بعرض المعادل بالليرة السورية ولغة التطبيق في المطبوعات.
  3. إضافة معامل تصريف منفصل لليرة التركية (`TRY -> SYP`) عند اختيارها كعملة أساسية.