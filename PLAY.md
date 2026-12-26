# النشر على Google Play

- [ ] حساب مطوّر. الحساب الشخصي الجديد ممكن يتطلب منه اختبار مغلق قبل النشر (شوف المطلوب في Play Console).
- [ ] ارفع `app-release.aab` (من workflow اسمه release) على Internal testing الأول.
- [ ] Privacy policy: لينك `PRIVACY.md` اللي في ريبو flawless-releases.
- [ ] Data safety: التطبيق مش بيجمع بيانات؛ النقل بين أجهزة المستخدم بس.
- [ ] وصف التطبيق في المتجر لازم يذكر استخدام Accessibility.
- [ ] Accessibility declaration، ومعاها فيديو فيه الإفصاح والموافقة والرفض.
- [ ] All files access declaration.
- [ ] Foreground service declaration (connectedDevice و mediaProjection).

## نصوص جاهزة

**Accessibility:** Flawless lets the user control their own phone from their own computer while they share the screen. The service only performs taps, swipes, Back, Home and Recents sent by that computer. It does not read window content or collect data. It is not an accessibility tool.

**All files access:** A core feature lets the user browse the phone's folders from their paired computer and copy files to and from any folder they choose. The system file picker cannot provide remote browsing of the whole storage.

لو Google رفضت إذن الملفات: نشيله ونلغي تصفح الملفات من الكمبيوتر في نسخة المتجر (الإرسال والاستقبال العادي يفضل شغال).
