# Flawless — التقدّم (يتحدّث آخر كل مرحلة)

- المرحلة الحالية: 20 (التحديث التلقائي) اتسلّمت ومستنية تأكيد التجربة (18 و19 لسه ما اتأكدوش)
- دي آخر مرحلة؛ الباقي النشر على Play (PLAY.md)
- إجمالي المراحل بقى 20 (اتدمج الباقي، التفاصيل في HANDOFF.md)
- المراحل المكتملة: 1، 2، 3، 4، 5، 6، 7، 8، 9، 10، 11، 12، 13، 14، 15، 16، 17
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
- واجهة التطبيق كلها إنجليزي (طلب المستخدم)؛ المرحلة 19 من غير عربي

## المرحلة 6

- app/lib/client/mobile_client.dart: MobileConnection.connect() و closed و close()
- app/lib/ui/scan_page.dart: شاشة المسح على الموبايل
- app/test/client_test.dart: اختبارات الاتصال
- PairingInfo.decode() لقراءة الـ QR
- مكتبة mobile_scanner 7.5.1، وأذونات INTERNET و CAMERA

## المرحلة 7
- app/lib/security/server_certificate.dart: ServerCertificate.generate() (ECDSA P-256، جديدة كل تشغيل) و context()
- app/lib/security/fingerprint.dart: certificateFingerprint(der) = SHA-256 hex
- DesktopServer بقى SecureServerSocket وبياخد certificate
- MobileConnection بيقبل بس الشهادة اللي بصمتها في الـ QR
- PairingInfo.fingerprint إجباري (64 حرف)
- مكتبات: basic_utils 5.8.2 ، crypto 3.0.7 (pubspec.lock بيتحدّث في الـ CI بس)
- أي قناة جديدة (files, video) لازم تتفتح بنفس الاتصال المثبّت (_secureConnect)

## المرحلة 8
- app/lib/client/connection_session.dart: ConnectionSession (start, retryNow, stop, state, connection, onChanged)
- LinkState: connecting, connected, reconnecting, failed
- نبض: الموبايل Ping كل ثانيتين ويقفل بعد 3 من غير رد؛ الديسكتوب يقفل قناة التحكم بعد 8 ثواني سكوت
- إعادة المحاولة بعد 1، 2، 4، 5 ثواني، وفوراً لما التطبيق يرجع للشاشة
- بعد كل إعادة اتصال connection كائن جديد
- قفل برنامج الديسكتوب = توكن وشهادة جداد = لازم مسح QR من تاني
- app/test/reconnect_test.dart: اختبارات إعادة الاتصال

## المرحلة 9
- app/lib/protocol/shared_text.dart: SharedText (edit, accept, send, onRemote، أقصى 200000 حرف). الـ revision الأعلى يكسب، ولو متساوي الكمبيوتر يكسب
- app/lib/ui/text_box.dart: TextBox (المربع وزر Copy) مستخدم في الناحيتين
- DesktopServer.text و ConnectionSession.text ؛ MobileConnection.send() و onText
- التعديل وقت الانقطاع بيتبعت بعد إعادة الاتصال
- app/test/text_sync_test.dart

## المرحلة 10
- app/lib/files/file_source.dart: FileSource و PickedFile (قناة flawless/files، من غير نسخة في الكاش)
- app/lib/files/transfer_progress.dart: TransferProgress
- app/lib/client/file_sender.dart: FileSender (اتصال files لكل ملف، أجزاء 1MB)
- app/lib/server/file_receiver.dart: FileReceiver و safeName و defaultReceiveFolder (Downloads\Flawless، ملف .part لحد ما يكمل)
- app/lib/ui/send_panel.dart و transfer_tile.dart
- MainActivity.kt: pick و read و close (ACTION_OPEN_DOCUMENT)
- رسائل جديدة: FileOffer(7) و FileChunk(8) و FileResult(9)
- DesktopServer: receiveFolder و onTransfer ؛ MobileConnection.ip و secureSocket()
- app/test/file_transfer_test.dart

## المرحلة 11أ
- الديسكتوب يبعت FileReady(10) على قناة التحكم، والموبايل يفتح اتصال files ويبعت FileRequest(11)
- app/lib/server/outgoing_file.dart: OutgoingFile
- app/lib/client/file_downloader.dart: FileDownloader
- app/lib/files/disk_file.dart: DiskFile ؛ file_sink.dart: FileSink و DownloadFile
- app/lib/ui/receive_panel.dart، وزر الإرسال في server_page.dart
- DesktopServer.sendFile و cancelSend و onOutgoing (ملف واحد، لأول موبايل متوصل)
- MainActivity.kt: create و write و finish و discard (Downloads/Flawless؛ قبل أندرويد 10 فولدر التطبيق)
- مكتبة file_selector 1.1.0 (فيها getDirectoryPath لباقي مرحلة 11)
- app/test/download_test.dart

## المرحلة 11ب
- app/lib/server/settings.dart: Settings (فولدر الاستقبال في %APPDATA%\Flawless\receive_folder.txt)
- app/lib/server/outbox.dart: Outbox (طابور الإرسال ديسكتوب ← موبايل، add و cancel)
- DesktopServer.receiveFolder بقى قابل للتغيير
- PickedFile.choose() و open()؛ MainActivity.kt: pick بيرجع قايمة، و open(uri)
- الموبايل بيرتب الملفات الجاية في طابور (receive_panel.dart)
- مكتبة desktop_drop 0.8.4
- app/test/outbox_test.dart

## المرحلة 11ج
- اسم الملف في FileOffer بقى ممكن يكون مسار نسبي بـ "/" (Trip/Day 1/a.jpg)؛ لازم النسختين يتحدّثوا مع بعض
- app/lib/server/folder_files.dart: listFiles و LocalFile
- Outbox.add بياخد ملفات وفولدرات، ولو ملف فشل بيلغي الباقي (sendFile بيرجع bool)
- file_receiver.dart: safeParts
- app/lib/ui/send_to_phone.dart: أزرار الإرسال على الديسكتوب
- PickedFile.chooseFolder() و FolderFiles.kt (ACTION_OPEN_DOCUMENT_TREE)
- الفولدرات الفاضية مش بتتنقل، ولو الفولدر موجود بيتدمج من غير استبدال ملفات
- app/test/folder_test.dart
- إصلاح: APK 11ب ما اتبناش؛ desktop_drop 0.8.3 مش بتفعّل Kotlin مع android.builtInKotlin=false، فاترفعت لـ 0.8.4 (مستني تأكيد البناء)

## المرحلة 12أ
- protocolVersion = 2 (لازم النسختين يتحدّثوا مع بعض)
- رسالة FileDigest(12) بعد آخر FileChunk، في الاتجاهين
- app/lib/files/file_hash.dart: FileHash (SHA-256 على أجزاء بالترتيب)
- لو الهاش مختلف: الملف بيتمسح و FileResult(false)
- app/test/hash_test.dart

## المرحلة 12ب
- protocolVersion = 3 (لازم النسختين يتحدّثوا مع بعض)
- FileOffer فيه id (ثابت في المحاولات)، FileRequest فيه offset، ورسالة FileResume(13)
- app/lib/files/resume.dart: stallTimeout (10ث)، defaultResumeWindow (دقيقتين)، skipSent
- app/lib/server/uploads.dart: Uploads (الملف الناقص بيستنى الموبايل)
- FileSource.rewind() جديدة؛ TransferProgress.waiting
- الاستكمال طول ما التطبيقين مفتوحين بس (مش بعد قفل أي واحد فيهم)
- app/test/resume_test.dart

## المرحلة 12ج
- protocolVersion = 4
- FileChunk فيه offset؛ رسائل FileJoin(14) و FileGo(15)
- الملف الأكبر من 4MB بيتوزع على 4 اتصالات؛ القراءة والكتابة والهاش لسه بالترتيب
- app/lib/files/lanes.dart (LaneWriter, Reorder)، app/lib/client/lanes_client.dart (openLanes, Inbox)، app/lib/server/lane_room.dart

## المرحلة 13أ
- KeepAliveService.kt (foreground service نوع connectedDevice، مع WakeLock و WifiLock)
- قناة flawless/service (start و stop) و app/lib/client/keep_alive.dart
- شغالة طول ما الموبايل متوصل أو بيعيد الاتصال، وبتقف مع Disconnect أو مسح التطبيق من Recents
- البروتوكول ما اتغيرش (4)

## المرحلة 13ب
- protocolVersion = 5 (لازم النسختين يتحدّثوا مع بعض)
- رسائل ListRequest(16) و ListResult(17) على قناة التحكم
- app/lib/client/folder_list.dart و app/lib/ui/access_button.dart (الموبايل)
- DesktopServer.listPhone و app/lib/ui/phone_files.dart (عرض مبدئي، المرحلة 14 تطوره)
- MANAGE_EXTERNAL_STORAGE: Google Play ممكن يرفضه من غير مبرر مقبول (يتراجع قبل المرحلة 20)
- app/test/folder_list_test.dart
- سرعات 12ج لسه ما اتسجلتش

## المرحلة 14أ
- protocolVersion = 6 (لازم النسختين يتحدّثوا مع بعض)
- رسالة PullRequest(18)، و app/lib/client/pull_queue.dart (بيرفع بـ FileSender العادي)
- DesktopServer.pullFromPhone، وزر Download للملفات والفولدرات في phone_files.dart
- لسه مفيش زر إلغاء للتنزيل (Disconnect من الموبايل بيوقفه)، ومفيش شريط تقدم على الموبايل

## المرحلة 14ب
- Outbox.add(paths, into:) ؛ الاسم اللي بيبدأ بـ "/" معناه مسار من جذر تخزين الموبايل
- MainActivity.create بيكتب في الفولدر ده (محتاج إذن الملفات) وبيعمل media scan
- phone_files.dart فيها DropTarget، وبتاع server_page بيتقفل وهي مفتوحة
- البروتوكول 6، بس لازم النسختين يتحدّثوا

## المرحلة 14ج
- protocolVersion = 7 (لازم النسختين يتحدّثوا مع بعض)
- رسائل ThumbRequest(19) و ThumbResult(20) على قناة التحكم
- Thumbnails.kt (قناة flawless/thumbs)، و app/lib/client/thumbnails.dart
- app/lib/server/thumb_requests.dart و DesktopServer.phoneThumb و app/lib/ui/phone_thumb.dart
- app/test/thumbnail_test.dart

## المرحلة 14د
- protocolVersion = 8 (لازم النسختين يتحدّثوا مع بعض)
- PullRequest فيه id و FileOffer فيه pull، عشان الملف ينزل في الفولدر اللي اتسحب عليه
- windows/runner/drop_folder.cpp (قناة flawless/drop): فولدر Explorer أو سطح المكتب تحت الماوس
- من غير مكتبة جديدة: super_drag_and_drop اترفضت (مشاكل بناء أندرويد مع Gradle 9 / AGP 9)
- شكل الماوس برة البرنامج مش بيتغير، والسحب على برامج تانية غير Explorer مش مدعوم

## المرحلة 15
- البروتوكول 8 زي ما هو؛ الـ APK القديم شغال (محتوى الـ QR ما اتغيرش)
- app/lib/server/computer_code.dart: newServerToken و computerCode و computerPairing (الكود 20 حرف: 10 من بصمة الشهادة + 10 توكن)
- PairingInfo.trusts(): بصمة كاملة من الـ QR أو أول 50 بت من الكود المكتوب
- app/lib/client/computer_link.dart: ComputerLink (اللابتوب التاني كـ client)
- app/lib/files/desktop_sink.dart: DesktopSink؛ و freeFile بقت دالة عامة في file_receiver.dart
- app/lib/ui/connect_page.dart و connect_form.dart و status_line.dart و server_transfers.dart
- app/test/computer_link_test.dart
- لو موبايل ولابتوب متوصلين مع بعض، الإرسال بيروح لأول واحد اتوصل
- للمرحلة 19: رسائل نقل الملفات لسه بتقول phone حتى لو الطرف التاني لابتوب
- ملف unzip.yml بيعمل push بتوكن GitHub، فلازم build و test يتشغلوا يدوي بعده

## المرحلة 16
- protocolVersion = 9 (لازم النسختين يتحدّثوا مع بعض)
- رسالة VideoFrame(21) على قناة video (H.264 Annex B، و SPS/PPS قبل كل key frame)
- ScreenService.kt (foreground نوع mediaProjection): 720p، حتى 60fps، 8Mbps، من غير B-frames
- قنوات flawless/screen و flawless/screen_frames
- app/lib/client/screen_share.dart و video_queue.dart (بيرمي الفريمات القديمة)
- app/lib/ui/screen_button.dart (موبايل) 
- app/test/screen_test.dart

## المرحلة 17
- البروتوكول 9 زي ما هو
- windows/runner/video_view.cpp (قناة flawless/video): فك H.264 بـ Media Foundation (low latency) على thread لوحده، و PixelBuffer texture
- app/lib/server/screen_monitor.dart (أرقام) و app/lib/ui/screen_player.dart و screen_view.dart
- التسجيل في ملف اتشال
- قياس التأخير: stopwatch على الموبايل وصورة للشاشتين (الهدف أقل من 150ms)؛ النتيجة لسه ما اتسجلتش
- لسه: أولوية الفيديو على الملفات (تتظبط بعد القياس)

## المرحلة 18
- protocolVersion = 10 (لازم النسختين يتحدّثوا مع بعض)
- رسالة RemoteInput(22) على قناة التحكم: gesture / back / home / recents
- ControlService.kt (AccessibilityService): بيشتغل بس أثناء مشاركة الشاشة، ومن غير قراءة محتواها
- قناة flawless/control؛ app/lib/client/remote_control.dart و ui/control_button.dart و ui/screen_input.dart
- الإيماءة بتتنفذ بعد ما زرار الماوس يتساب (مش لحظية أثناء السحب)؛ كليك يمين = رجوع
- إفلات الملفات على نافذة الشاشة شغال بنفس DropTarget بتاع الصفحة
- APK من برة المتجر: لازم Allow restricted settings (أندرويد 13+)
- قبل المرحلة 20: Google Play بيطلب إقرار ومبرر لاستخدام Accessibility

## المرحلة 19
- أيقونة جديدة (أندرويد adaptive + Windows ico) وأيقونة إشعار، والاسم Flawless
- ثيم فاتح وغامق حسب النظام؛ مربع النص بيستخبى لو النافذة أصغر من 1000 وفيه شاشة معروضة
- رسائل الديسكتوب بقت "device" بدل "phone" في نقل الملفات
- app/lib/error_log.dart: أخطاء Windows في %APPDATA%\Flawless\errors.log
- TESTING.md: قايمة الاختبار النهائي
- لسه: أولوية الفيديو على الملفات، وأرقام التأخير والسرعة ما اتسجلتش
- قبل المرحلة 20: قرار MANAGE_EXTERNAL_STORAGE و Accessibility في Play، و ACCESS_LOCAL_NETWORK (أندرويد 17)
- محتاج للمرحلة 20: ريبو Releases عام، ومعرفة هل التطبيق هينزل على Google Play

## المرحلة 20
- التطبيق هينزل على Google Play؛ ريبو الإصدارات: appdamdeveloper/flawless-releases
- .github/workflows/release.yml (يدوي): AAB للـ Play، و Flawless-Setup.exe في ريبو الإصدارات (Secret: RELEASES_TOKEN)
- رقم الإصدار = رقم تشغيل release.yml
- Windows: app/lib/update/updater.dart و ui/update_prompt.dart (SHA-256 من GitHub، وبموافقة المستخدم)
- أندرويد: PlayUpdate.kt (app-update 2.1.0، immediate)؛ targetSdk = 36
- إفصاح Accessibility قبل فتح الإعدادات
- app/windows/installer.iss و app/test/update_test.dart و PLAY.md
- حدود: الـ Installer مش موقّع (SmartScreen هيحذّر)، واللي معاه توكن ريبو الإصدارات يقدر ينشر تحديث

## الدفعة الجديدة (HANDOFF 26 ديسمبر 2026)
- المرحلة 1 (الاتصال في الخلفية) اتسلّمت في flawless-16.zip، لسه ما اتعملهاش compile ولا تجربة
- FlawlessEngine.kt (engine واحد) و Channels.kt و PhoneFiles.kt و Access.kt، و MainActivity.kt بقى للـ Activity بس
- app/lib/client/app_link.dart: الـ session على مستوى التطبيق
- القطع: زرار Disconnect في الإشعار أو في التطبيق
- التالي بعد التأكيد: المرحلة 2 (Share)
- المرحلة 3 (شكل صفحة الـ Scan: ui/scan_frame.dart و assets/wordmark.png) والمرحلة 4 (خلفية الأيقونة #D6D9DE) اتسلّموا في flawless-18.zip، لسه ما اتجربوش
- المرحلة 2 (Share) متأجلة لحد تأكيد تجربة المرحلة 1
- أولوية النقل على الفيديو: جودة العرض 2Mbps طول ما فيه ملف بيتنقل (files/transfers.dart)، flawless-19.zip، لسه ما اتجربتش
- المراحل 2 (Share: Share.kt و client/send_queue.dart) و5 (نهاية النقل) و6 (واجهة الموبايل) في flawless-19b.zip، لسه ما اتجربوش
- flawless-19c.zip: حالة الإشعار الصحيحة، والديسكتوب بيفضل في الـ tray (windows/runner). لسه ما اتجربش
- flawless-19d.zip: الاقتران محفوظ على الديسكتوب (server/identity.dart + test/identity_test.dart). لسه ما اتجربش
- flawless-19e.zip: خريطة اللابات والاقتران برقم (nearby, pair_exchange, radar_view, pair_dialogs + test/pair_test.dart). لسه ما اتجربش
- flawless-19f.zip: مربع النص أصغر، واجهة الديسكتوب كروت، wordmark في الشريط العلوي، والتطبيق دايماً داكن. لسه ما اتجربش
- flawless-19g.zip: سوايب بصبعين من التاتش باد على صورة الموبايل (ui/screen_input.dart). لسه ما اتجربش
- flawless-19h.zip: مكان الموبايل دايماً على يمين الديسكتوب (ui/phone_panel.dart)، Tap to connect بيطلب مشاركة الشاشة والموبايل يوافق. لسه ما اتجربش
- flawless-19i.zip: بحث و Quick access في ملفات الموبايل على الديسكتوب (server/quick_access.dart). لسه ما اتجربش
- flawless-19j.zip: دوسة على ملف في ملفات الموبايل تفتحه ببرنامج الويندوز (ui/open_file.dart). لسه ما اتجربش
- flawless-19k.zip: قائمة Received files على الموبايل والديسكتوب (files/received.dart, ui/received_list.dart). لسه ما اتجربش
- flawless-19l.zip: خلفية أيقونة الموبايل رمادي غامق #1F232B
- flawless-19m.zip: تصليح اتجاه سوايب التاتش باد (كان بيستخدم localPan)، وسحبة من فوق للإشعارات ومن تحت للهوم. لسه ما اتجربش
- flawless-19n.zip: تصليح أول Build (تعارض اسم openFile مع file_selector)
- flawless-19o.zip: إشعار ويندوز عند الاستلام، وComputer files على الموبايل (server/computer_files.dart, ui/computer_files_page.dart). لسه ما اتجربش
- flawless-19p.zip: إشعار على الموبايل لما ملف يوصل، والدوسة تفتحه (ReceivedNotice.kt). لسه ما اتجربش
- flawless-19q.zip: التحكم في الكمبيوتر من الموبايل (pc_control.cpp, computer_screen_page.dart). لسه ما اتجربش
- flawless-19r.zip: شاشة الكمبيوتر على الموبايل بقت H.264 (هدف 30fps): pc_control.cpp و ComputerVideo.kt و computer_screen_page.dart. لازم تحديث النسختين مع بعض. لسه ما اتعملهاش compile ولا تجربة
- flawless-19s.zip: منع التحكم في الاتجاهين معاً، شاشة الكمبيوتر على الموبايل full screen ووضع touchpad، التصوير في thread لوحده و TCP_NODELAY وعداد fps. لسه ما اتعملهاش compile ولا تجربة
- flawless-19t.zip: التصوير والضغط على كارت الشاشة (gpu_screen.h: DXGI + hardware H.264 حتى 1920) مع رجوع للمعالج لو فشل، ووضع Touch/Touchpad. لسه ما اتعملهاش compile ولا تجربة
- flawless-19u.zip: مربع الكتابة في التحكم بالكمبيوتر بقى فوق، وأيقونة الإشعارات مرسومة من سهمين اللوجو. لسه ما اتجربش
- flawless-19v.zip: شكل جديد (theme.dart: ألوان وخط Poppins وكروت وحركة دخول و ActionTile). لسه ما اتعملهاش compile ولا تجربة
- flawless-19x.zip: أزرار التحكم عمود صغير، hold and drag، مربع النص تحت كارت الاتصال وأيقونة copy صغيرة، سجل Sent/Received بالوقت والتاريخ. 19w اتبنت وكارت الشاشة شغال 20fps؛ 19x لسه ما اتجربتش
- flawless-19y.zip: صفحة رادار في الأندرويد (phone_radar.dart و Device.kt) وربط بالرقم المتغير اللي بيظهر تحت الـ QR على الكمبيوتر. لسه ما اتعملهاش compile ولا تجربة
- flawless-19z.zip: الموبايل بيسأل كل عنوان في الشبكة واللاب بيرد مباشرة (nearby.dart)، لأن الـ broadcast مكانش بيوصل. لسه ما اتجربش
- flawless-20a.zip: اكتشاف بالبلوتوث (BLE) واتصال Wi-Fi Direct من غير شبكة (radio.cpp و Radio.kt). 19z المستخدم قال إنها شغالة عادي؛ 20a لسه ما اتعملهاش compile ولا تجربة
