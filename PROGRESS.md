# Flawless — التقدّم (يتحدّث آخر كل مرحلة)

- المرحلة الحالية: 2 (build الـ APK و Windows zip)
- المراحل المكتملة: 1
- نظام اللابتوب: Windows
- اسم الحزمة: com.appdam.flawless
- الريبو: appdamdeveloper/flawless (Private)

## خريطة الملفات
- .github/workflows/bootstrap.yml: ينشئ مشروع Flutter في app/ ويعمل commit
- app/: مشروع Flutter (android, windows, lib, test)

## الواجهات المهمة
لا يوجد

## إصدارات مثبتة
- Flutter 3.50.3
- actions/checkout@v7 ، subosito/flutter-action@v2

## مشاكل مفتوحة وملاحظات
- Android 17 (API 37): إذن ACCESS_LOCAL_NETWORK وإقراره في Play.
- Flutter 3.50: مكتبات Material المدمجة deprecated، البديل material_ui (يتقرر قبل شغل الواجهة).
