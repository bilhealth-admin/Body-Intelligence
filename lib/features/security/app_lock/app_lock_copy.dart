import 'package:flutter/widgets.dart';

import '../../../app/localization/bil_locale_policy.dart';
import 'app_lock_controller.dart';

enum AppLockText {
  title,
  description,
  recents,
  unlock,
  credential,
  help,
  restore,
  denied,
  storage,
}

AppLockCopy appLockCopy(BuildContext context) =>
    AppLockCopy.forLocale(Localizations.localeOf(context));

class AppLockCopy {
  AppLockCopy.forLocale(Locale locale)
    : _tag = BilLocalePolicy.canonicalTag(locale);

  final String _tag;

  String text(AppLockText key) =>
      (_copyByTag[_tag] ?? _copyByTag['en']!)[key.index];

  String get androidRecentsNote =>
      _androidRecentsNote[_tag] ?? _androidRecentsNote['en']!;

  AppLockPrompt get prompt => AppLockPrompt(
    title: text(AppLockText.unlock),
    reason: text(AppLockText.description),
    credentialLabel: text(AppLockText.credential),
  );

  String notice(AppLockNotice notice) => text(switch (notice) {
    AppLockNotice.unavailable => AppLockText.restore,
    AppLockNotice.denied => AppLockText.denied,
    AppLockNotice.storage => AppLockText.storage,
  });
}

const _copyByTag = <String, List<String>>{
  'en': [
    'App lock',
    'Unlock BIL with your device’s biometrics or passcode. Biometric data stays on this device. BIL sign-in and purchases are separate.',
    'Hide app preview in the app switcher',
    'Unlock BIL',
    'Use device passcode',
    'Help',
    'Restore a secure screen lock in your device settings, then return to BIL and try again.',
    'Authentication did not complete. Try again.',
    'Could not access app lock settings. Try again.',
  ],
  'ar': [
    'قفل التطبيق',
    'افتح BIL ببصمة جهازك أو رمز قفله. تبقى بيانات البصمة على جهازك. تسجيل الدخول إلى BIL والشراء منفصلان عن القفل.',
    'إخفاء معاينة التطبيق في مبدّل التطبيقات',
    'فتح BIL',
    'استخدام رمز قفل الجهاز',
    'مساعدة',
    'استعِد قفل شاشة آمنًا من إعدادات الجهاز، ثم عُد إلى BIL وحاول مرة أخرى.',
    'لم تكتمل المصادقة. حاول مرة أخرى.',
    'تعذّر الوصول إلى إعدادات قفل التطبيق. حاول مرة أخرى.',
  ],
  'fr': [
    'Verrouillage de l’application',
    'Déverrouillez BIL avec la biométrie ou le code de votre appareil. Les données biométriques restent sur cet appareil. La connexion à BIL et les achats sont distincts.',
    'Masquer l’aperçu dans le sélecteur d’applications',
    'Déverrouiller BIL',
    'Utiliser le code de l’appareil',
    'Aide',
    'Rétablissez un verrouillage sécurisé de l’écran dans les réglages de votre appareil, puis revenez à BIL et réessayez.',
    'L’authentification n’a pas abouti. Réessayez.',
    'Impossible d’accéder aux réglages du verrouillage. Réessayez.',
  ],
  'es': [
    'Bloqueo de la aplicación',
    'Desbloquea BIL con la biometría o el código de tu dispositivo. Los datos biométricos permanecen en este dispositivo. El inicio de sesión en BIL y las compras son independientes.',
    'Ocultar la vista previa en el selector de aplicaciones',
    'Desbloquear BIL',
    'Usar el código del dispositivo',
    'Ayuda',
    'Restablece un bloqueo de pantalla seguro en los ajustes del dispositivo, vuelve a BIL e inténtalo de nuevo.',
    'No se completó la autenticación. Inténtalo de nuevo.',
    'No se pudo acceder a los ajustes de bloqueo. Inténtalo de nuevo.',
  ],
  'tr': [
    'Uygulama kilidi',
    'BIL’in kilidini cihazınızın biyometrisi veya parolasıyla açın. Biyometrik veriler bu cihazda kalır. BIL oturumu ve satın almalar ayrıdır.',
    'Uygulama değiştiricide önizlemeyi gizle',
    'BIL’in kilidini aç',
    'Cihaz parolasını kullan',
    'Yardım',
    'Cihaz ayarlarında güvenli bir ekran kilidini yeniden etkinleştirin. Ardından BIL’e dönüp tekrar deneyin.',
    'Kimlik doğrulama tamamlanmadı. Tekrar deneyin.',
    'Uygulama kilidi ayarlarına erişilemedi. Tekrar deneyin.',
  ],
  'de': [
    'App-Sperre',
    'Entsperre BIL mit Biometrie oder dem Gerätecode. Biometrische Daten bleiben auf diesem Gerät. Die BIL-Anmeldung und Käufe sind davon getrennt.',
    'Vorschau in der App-Übersicht ausblenden',
    'BIL entsperren',
    'Gerätecode verwenden',
    'Hilfe',
    'Richte in den Geräteeinstellungen wieder eine sichere Displaysperre ein. Kehre dann zu BIL zurück und versuche es erneut.',
    'Die Authentifizierung wurde nicht abgeschlossen. Versuche es erneut.',
    'Die Einstellungen für die App-Sperre sind nicht verfügbar. Versuche es erneut.',
  ],
  'it': [
    'Blocco dell’app',
    'Sblocca BIL con i dati biometrici o il codice del dispositivo. I dati biometrici rimangono sul dispositivo. L’accesso a BIL e gli acquisti sono separati.',
    'Nascondi l’anteprima nel selettore app',
    'Sblocca BIL',
    'Usa il codice del dispositivo',
    'Aiuto',
    'Ripristina un blocco schermo sicuro nelle impostazioni del dispositivo, poi torna a BIL e riprova.',
    'Autenticazione non completata. Riprova.',
    'Impossibile accedere alle impostazioni del blocco. Riprova.',
  ],
  'pt-BR': [
    'Bloqueio do app',
    'Desbloqueie o BIL com a biometria ou a senha do dispositivo. Os dados biométricos ficam neste dispositivo. O login no BIL e as compras são independentes.',
    'Ocultar a prévia no seletor de apps',
    'Desbloquear o BIL',
    'Usar a senha do dispositivo',
    'Ajuda',
    'Reative um bloqueio de tela seguro nas configurações do dispositivo, volte ao BIL e tente novamente.',
    'A autenticação não foi concluída. Tente novamente.',
    'Não foi possível acessar as configurações de bloqueio. Tente novamente.',
  ],
  'pt-PT': [
    'Bloqueio da aplicação',
    'Desbloqueie o BIL com a biometria ou o código do dispositivo. Os dados biométricos ficam neste dispositivo. O início de sessão no BIL e as compras são independentes.',
    'Ocultar a pré-visualização no seletor de aplicações',
    'Desbloquear o BIL',
    'Usar o código do dispositivo',
    'Ajuda',
    'Reponha um bloqueio de ecrã seguro nas definições do dispositivo, volte ao BIL e tente novamente.',
    'A autenticação não foi concluída. Tente novamente.',
    'Não foi possível aceder às definições de bloqueio. Tente novamente.',
  ],
  'ur': [
    'ایپ لاک',
    'اپنے آلے کی بایومیٹرک تصدیق یا پاس کوڈ سے BIL کھولیں۔ بایومیٹرک ڈیٹا اسی آلے پر رہتا ہے۔ BIL میں سائن ان اور خریداریاں الگ ہیں۔',
    'ایپ سوئچر میں ایپ کا پیش منظر چھپائیں',
    'BIL کھولیں',
    'آلے کا پاس کوڈ استعمال کریں',
    'مدد',
    'آلے کی ترتیبات میں محفوظ اسکرین لاک بحال کریں، پھر BIL میں واپس آ کر دوبارہ کوشش کریں۔',
    'تصدیق مکمل نہیں ہوئی۔ دوبارہ کوشش کریں۔',
    'ایپ لاک کی ترتیبات تک رسائی نہیں ہوئی۔ دوبارہ کوشش کریں۔',
  ],
  'fa': [
    'قفل برنامه',
    'با زیست‌سنجی یا رمز دستگاه، قفل BIL را باز کنید. داده‌های زیست‌سنجی روی همین دستگاه می‌مانند. ورود به BIL و خریدها جدا هستند.',
    'پنهان کردن پیش‌نمایش در جابه‌جاکننده برنامه‌ها',
    'باز کردن قفل BIL',
    'استفاده از رمز دستگاه',
    'راهنما',
    'قفل امن صفحه را در تنظیمات دستگاه دوباره فعال کنید، سپس به BIL برگردید و دوباره تلاش کنید.',
    'احراز هویت کامل نشد. دوباره تلاش کنید.',
    'دسترسی به تنظیمات قفل برنامه ممکن نبود. دوباره تلاش کنید.',
  ],
  'hi': [
    'ऐप लॉक',
    'डिवाइस की बायोमेट्रिक पहचान या पासकोड से BIL खोलें। बायोमेट्रिक डेटा इसी डिवाइस पर रहता है। BIL में साइन इन और खरीदारी अलग हैं।',
    'ऐप स्विचर में ऐप का पूर्वावलोकन छिपाएँ',
    'BIL अनलॉक करें',
    'डिवाइस का पासकोड इस्तेमाल करें',
    'मदद',
    'डिवाइस की सेटिंग में सुरक्षित स्क्रीन लॉक फिर से चालू करें। फिर BIL पर लौटें और दोबारा कोशिश करें।',
    'पहचान की पुष्टि पूरी नहीं हुई। फिर कोशिश करें।',
    'ऐप लॉक की सेटिंग नहीं खुल सकीं। फिर कोशिश करें।',
  ],
  'id': [
    'Kunci aplikasi',
    'Buka BIL dengan biometrik atau kode sandi perangkat. Data biometrik tetap di perangkat ini. Login BIL dan pembelian tetap terpisah.',
    'Sembunyikan pratinjau di pengalih aplikasi',
    'Buka kunci BIL',
    'Gunakan kode sandi perangkat',
    'Bantuan',
    'Pulihkan kunci layar yang aman di setelan perangkat, lalu kembali ke BIL dan coba lagi.',
    'Autentikasi tidak selesai. Coba lagi.',
    'Setelan kunci aplikasi tidak dapat diakses. Coba lagi.',
  ],
  'ms': [
    'Kunci aplikasi',
    'Buka BIL dengan biometrik atau kod laluan peranti. Data biometrik kekal pada peranti ini. Log masuk BIL dan pembelian adalah berasingan.',
    'Sembunyikan pratonton dalam penukar aplikasi',
    'Buka kunci BIL',
    'Gunakan kod laluan peranti',
    'Bantuan',
    'Pulihkan kunci skrin yang selamat dalam tetapan peranti, kemudian kembali ke BIL dan cuba lagi.',
    'Pengesahan tidak selesai. Cuba lagi.',
    'Tetapan kunci aplikasi tidak dapat diakses. Cuba lagi.',
  ],
  'ja': [
    'アプリロック',
    '端末の生体認証またはパスコードでBILのロックを解除します。生体情報はこの端末に保存されます。BILへのサインインや購入とは別の機能です。',
    'アプリ切り替え画面でプレビューを非表示',
    'BILのロックを解除',
    '端末のパスコードを使用',
    'ヘルプ',
    '端末の設定で安全な画面ロックを再設定してから、BILに戻って再試行してください。',
    '認証が完了しませんでした。もう一度お試しください。',
    'アプリロックの設定にアクセスできませんでした。もう一度お試しください。',
  ],
  'ko': [
    '앱 잠금',
    '기기의 생체 인증이나 암호로 BIL을 잠금 해제하세요. 생체 정보는 이 기기에만 남습니다. BIL 로그인 및 구매와는 별개입니다.',
    '앱 전환기에서 미리보기 숨기기',
    'BIL 잠금 해제',
    '기기 암호 사용',
    '도움말',
    '기기 설정에서 보안 화면 잠금을 다시 설정한 뒤 BIL로 돌아와 다시 시도하세요.',
    '인증이 완료되지 않았습니다. 다시 시도하세요.',
    '앱 잠금 설정에 접근할 수 없습니다. 다시 시도하세요.',
  ],
  'zh-Hans': [
    '应用锁',
    '使用设备的生物识别或密码解锁 BIL。生物识别数据保留在本设备上。登录 BIL 和购买是独立操作。',
    '在应用切换器中隐藏预览',
    '解锁 BIL',
    '使用设备密码',
    '帮助',
    '请在设备设置中恢复安全的屏幕锁定，然后返回 BIL 重试。',
    '验证未完成。请重试。',
    '无法访问应用锁设置。请重试。',
  ],
  'zh-Hant': [
    '應用程式鎖定',
    '使用裝置的生物辨識或密碼解鎖 BIL。生物辨識資料會留在這部裝置。登入 BIL 和購買是各自獨立的操作。',
    '在應用程式切換器中隱藏預覽',
    '解鎖 BIL',
    '使用裝置密碼',
    '說明',
    '請在裝置設定中重新啟用安全的螢幕鎖定，再返回 BIL 並重試。',
    '未完成驗證。請重試。',
    '無法存取應用程式鎖定設定。請重試。',
  ],
  'ru': [
    'Блокировка приложения',
    'Разблокируйте BIL с помощью биометрии или кода устройства. Биометрические данные остаются на устройстве. Вход в BIL и покупки выполняются отдельно.',
    'Скрывать предпросмотр в списке приложений',
    'Разблокировать BIL',
    'Использовать код устройства',
    'Справка',
    'Восстановите защищённую блокировку экрана в настройках устройства, вернитесь в BIL и повторите попытку.',
    'Аутентификация не завершена. Повторите попытку.',
    'Не удалось открыть настройки блокировки. Повторите попытку.',
  ],
  'bn': [
    'অ্যাপ লক',
    'ডিভাইসের বায়োমেট্রিক বা পাসকোড দিয়ে BIL আনলক করুন। বায়োমেট্রিক ডেটা এই ডিভাইসেই থাকে। BIL-এ সাইন ইন ও কেনাকাটা আলাদা।',
    'অ্যাপ সুইচারে প্রিভিউ লুকান',
    'BIL আনলক করুন',
    'ডিভাইসের পাসকোড ব্যবহার করুন',
    'সহায়তা',
    'ডিভাইসের সেটিংসে নিরাপদ স্ক্রিন লক আবার চালু করুন। তারপর BIL-এ ফিরে আবার চেষ্টা করুন।',
    'যাচাইকরণ সম্পন্ন হয়নি। আবার চেষ্টা করুন।',
    'অ্যাপ লকের সেটিংস খোলা যায়নি। আবার চেষ্টা করুন।',
  ],
  'vi': [
    'Khóa ứng dụng',
    'Mở khóa BIL bằng sinh trắc học hoặc mật mã thiết bị. Dữ liệu sinh trắc học chỉ lưu trên thiết bị này. Đăng nhập BIL và giao dịch mua là các thao tác riêng.',
    'Ẩn bản xem trước trong trình chuyển ứng dụng',
    'Mở khóa BIL',
    'Dùng mật mã thiết bị',
    'Trợ giúp',
    'Thiết lập lại khóa màn hình an toàn trong phần cài đặt thiết bị, sau đó quay lại BIL và thử lại.',
    'Chưa hoàn tất xác thực. Hãy thử lại.',
    'Không thể truy cập cài đặt khóa ứng dụng. Hãy thử lại.',
  ],
  'th': [
    'ล็อกแอป',
    'ปลดล็อก BIL ด้วยข้อมูลไบโอเมตริกหรือรหัสของอุปกรณ์ ข้อมูลไบโอเมตริกจะยังอยู่บนอุปกรณ์นี้ การลงชื่อเข้าใช้ BIL และการซื้อแยกจากการล็อกแอป',
    'ซ่อนภาพตัวอย่างในตัวสลับแอป',
    'ปลดล็อก BIL',
    'ใช้รหัสของอุปกรณ์',
    'ความช่วยเหลือ',
    'เปิดใช้การล็อกหน้าจอที่ปลอดภัยอีกครั้งในการตั้งค่าอุปกรณ์ แล้วกลับมาที่ BIL และลองใหม่',
    'การยืนยันตัวตนยังไม่เสร็จ ลองอีกครั้ง',
    'ไม่สามารถเข้าถึงการตั้งค่าล็อกแอป ลองอีกครั้ง',
  ],
  'pl': [
    'Blokada aplikacji',
    'Odblokuj BIL biometrią lub kodem urządzenia. Dane biometryczne pozostają na urządzeniu. Logowanie do BIL i zakupy to oddzielne czynności.',
    'Ukryj podgląd w przełączniku aplikacji',
    'Odblokuj BIL',
    'Użyj kodu urządzenia',
    'Pomoc',
    'Przywróć bezpieczną blokadę ekranu w ustawieniach urządzenia, wróć do BIL i spróbuj ponownie.',
    'Nie ukończono uwierzytelniania. Spróbuj ponownie.',
    'Nie można uzyskać dostępu do ustawień blokady. Spróbuj ponownie.',
  ],
  'nl': [
    'Appvergrendeling',
    'Ontgrendel BIL met biometrie of de toegangscode van je apparaat. Biometrische gegevens blijven op dit apparaat. Inloggen bij BIL en aankopen staan hiervan los.',
    'Verberg het voorbeeld in de appkiezer',
    'BIL ontgrendelen',
    'Gebruik de toegangscode van het apparaat',
    'Help',
    'Herstel een beveiligde schermvergrendeling in de apparaatinstellingen. Ga daarna terug naar BIL en probeer het opnieuw.',
    'De verificatie is niet voltooid. Probeer het opnieuw.',
    'De instellingen voor appvergrendeling zijn niet toegankelijk. Probeer het opnieuw.',
  ],
  'uk': [
    'Блокування застосунку',
    'Розблокуйте BIL за допомогою біометрії або коду пристрою. Біометричні дані залишаються на пристрої. Вхід у BIL та покупки є окремими діями.',
    'Приховати попередній перегляд у перемикачі застосунків',
    'Розблокувати BIL',
    'Скористатися кодом пристрою',
    'Довідка',
    'Відновіть безпечне блокування екрана в налаштуваннях пристрою, поверніться до BIL і спробуйте ще раз.',
    'Не вдалося завершити автентифікацію. Спробуйте ще раз.',
    'Не вдалося відкрити налаштування блокування. Спробуйте ще раз.',
  ],
};

const _androidRecentsNote = <String, String>{
  'ar':
      'في إصدارات Android الأقدم، قد يؤدي إخفاء المعاينة إلى منع التقاط لقطات الشاشة أيضًا.',
  'en':
      'On older Android versions, hiding the preview may also block screenshots.',
  'fr':
      'Sur les anciennes versions d’Android, masquer l’aperçu peut aussi bloquer les captures d’écran.',
  'es':
      'En versiones antiguas de Android, ocultar la vista previa también puede bloquear las capturas de pantalla.',
  'tr':
      'Eski Android sürümlerinde önizlemeyi gizlemek ekran görüntülerini de engelleyebilir.',
  'de':
      'Auf älteren Android-Versionen kann das Ausblenden der Vorschau auch Screenshots blockieren.',
  'it':
      'Nelle versioni meno recenti di Android, nascondere l’anteprima può anche bloccare gli screenshot.',
  'pt-BR':
      'Em versões antigas do Android, ocultar a prévia também pode bloquear capturas de tela.',
  'pt-PT':
      'Em versões antigas do Android, ocultar a pré-visualização também pode bloquear capturas de ecrã.',
  'ur':
      'Android کے پرانے ورژنز میں پیش منظر چھپانے سے اسکرین شاٹس بھی رک سکتے ہیں۔',
  'fa':
      'در نسخه‌های قدیمی Android، پنهان کردن پیش‌نمایش ممکن است گرفتن عکس از صفحه را هم مسدود کند.',
  'hi':
      'Android के पुराने वर्शन में पूर्वावलोकन छिपाने से स्क्रीनशॉट भी रुक सकते हैं।',
  'id':
      'Di Android versi lama, menyembunyikan pratinjau juga dapat memblokir tangkapan layar.',
  'ms':
      'Pada versi Android yang lebih lama, menyembunyikan pratonton juga mungkin menyekat tangkapan skrin.',
  'ja': '古いバージョンのAndroidでは、プレビューを非表示にするとスクリーンショットも撮れなくなる場合があります。',
  'ko': '이전 Android 버전에서는 미리보기를 숨기면 스크린샷도 차단될 수 있습니다.',
  'zh-Hans': '在较早版本的 Android 上，隐藏预览也可能阻止截屏。',
  'zh-Hant': '在較舊版本的 Android 上，隱藏預覽也可能無法擷取螢幕畫面。',
  'ru':
      'В старых версиях Android скрытие предпросмотра может также блокировать снимки экрана.',
  'bn':
      'Android-এর পুরোনো সংস্করণে প্রিভিউ লুকালে স্ক্রিনশট নেওয়াও বন্ধ হতে পারে।',
  'vi':
      'Trên các phiên bản Android cũ, việc ẩn bản xem trước cũng có thể chặn ảnh chụp màn hình.',
  'th':
      'ใน Android เวอร์ชันเก่า การซ่อนภาพตัวอย่างอาจปิดกั้นการจับภาพหน้าจอด้วย',
  'pl':
      'Na starszych wersjach Androida ukrycie podglądu może również blokować zrzuty ekranu.',
  'nl':
      'Op oudere Android-versies kan het verbergen van het voorbeeld ook schermafbeeldingen blokkeren.',
  'uk':
      'У старіших версіях Android приховування попереднього перегляду може також блокувати знімки екрана.',
};
