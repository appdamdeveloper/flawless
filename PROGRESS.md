# Flawless — التقدّم (يتحدّث آخر كل مرحلة)

- المرحلة الحالية: 5 (السيرفر وعرض QR) — الكود اتسلّم، مستني نجاح test و build وظهور الـ QR. بعد التأكيد: المرحلة 6
- المراحل المكتملة: 1، 2، 3 (و4 تتأكد بنجاح test.yml)
- نظام اللابتوب: Windows
- اسم الحزمة: com.appdam.flawless
- الريبو: appdamdeveloper/flawless (Private)

## خريطة الملفات
- .github/workflows/bootstrap.yml: ينشئ مشروع Flutter في app/ ويعمل commit
- app/: مشروع Flutter (android, windows, lib, test)
- app/lib/protocol/frame_codec.dart: تقسيم الإطارات (Frame, FrameDecoder)
- app/lib/protocol/messages.dart: الرسائل (Hello, Welcome, Reject, Ping, Pong, TextUpdate)
- app/test/protocol_test.dart: اختبارات البروتوكول
- .github/workflows/build.yml: يبني APK و Windows، ويختبر فتح البرنامج ويصوره، ويوقّع الـ APK (Secrets: KEYSTORE_BASE64 و KEYSTORE_PASSWORD، alias: upload)
- .github/workflows/keystore.yml: ولّد مفتاح التوقيع (اتنفذ مرة واحدة)

## الواجهات المهمة
- Message.toFrame().encode() للإرسال
- FrameDecoder().add(bytes) ثم Message.fromFrame(frame) للاستقبال
- ProtocolException: لازم نقفل الاتصال
- الإطار: u32 طول، u8 نوع، u32 طول meta، JSON، بيانات (أقصى حجم 4MB)
- السيرفر يتحقق من Hello.version والتوكن (مراحل 5 و7)

## إصدارات مثبتة
- Flutter 3.50.3
- actions/checkout@v7 ، subosito/flutter-action@v2
- actions/setup-java@v5 (Java 17) ، actions/upload-artifact@v7

## مشاكل مفتوحة وملاحظات
- Android 17 (API 37): إذن ACCESS_LOCAL_NETWORK وإقراره في Play.
- Flutter 3.50: مكتبات Material المدمجة deprecated، البديل material_ui (يتقرر قبل شغل الواجهة).

## المرحلة 5
- app/lib/server/pairing.dart: PairingInfo (محتوى QR: JSON فيه v, ips, port, fp, token) و newToken()
- app/lib/server/desktop_server.dart: DesktopServer (بورت 45454) و localIps()
- app/lib/ui/server_page.dart و pairing_view.dart: شاشة الديسكتوب
- app/test/server_test.dart: اختبارات السيرفر
- .github/workflows/test.yml: يشغّل flutter test
- مكتبة qr 4.0.1
- المرحلة 6: محتاجة إذن INTERNET في AndroidManifest الأساسي
