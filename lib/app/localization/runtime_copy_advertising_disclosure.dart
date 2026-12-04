/// Advertising data disclosures. Keep app-recorded data separate from SDK data.
/// Agent-authored locale copy; human linguistic review is not recorded.
abstract final class AdvertisingDisclosureRuntimeCopy {
  static const values = <String, String>{
    'ar':
        'لا يرسل BIL بياناتك المسجلة عن الصحة أو التغذية أو الوزن أو الموقع أو الملف الشخصي أو المجتمع الخاص ضمن طلبات الإعلانات. قد تعالج حزمة إعلانات Google بيانات تقنية وبيانات التفاعل مع الإعلانات، ومنها موقع تقريبي يُستنتج من عنوان IP. اشتراك Premium بلا إعلانات.',
    'en':
        'BIL does not send your recorded health, nutrition, weight, location, profile, or private community data in ad requests. Google’s ad SDK may process technical and ad-interaction data, including approximate location inferred from your IP address. Premium is ad-free.',
    'fr':
        'BIL n’envoie pas vos données enregistrées de santé, de nutrition, de poids, de localisation ou de profil, ni vos données privées de la communauté, dans les demandes publicitaires. Le SDK publicitaire de Google peut traiter des données techniques et des données d’interaction avec les publicités, y compris une localisation approximative déduite de votre adresse IP. Premium est sans publicité.',
    'es':
        'BIL no envía tus datos registrados de salud, nutrición, peso, ubicación o perfil, ni tus datos privados de la comunidad, en las solicitudes de anuncios. El SDK de anuncios de Google puede procesar datos técnicos y de interacción con los anuncios, incluida una ubicación aproximada deducida de tu dirección IP. Premium no tiene anuncios.',
    'tr':
        'BIL, kaydettiğiniz sağlık, beslenme, kilo, konum veya profil verilerinizi ya da özel topluluk verilerinizi reklam isteklerinde göndermez. Google’ın reklam SDK’sı, IP adresinizden çıkarılan yaklaşık konum da dahil olmak üzere teknik verileri ve reklam etkileşimi verilerini işleyebilir. Premium reklamsızdır.',
    'de':
        'BIL sendet Ihre erfassten Gesundheits-, Ernährungs-, Gewichts-, Standort- oder Profildaten sowie Ihre privaten Community-Daten nicht in Anzeigenanfragen. Das Anzeigen-SDK von Google kann technische Daten und Daten zu Anzeigeninteraktionen verarbeiten, einschließlich eines aus Ihrer IP-Adresse abgeleiteten ungefähren Standorts. Premium ist werbefrei.',
    'it':
        'BIL non invia i tuoi dati registrati su salute, alimentazione, peso, posizione o profilo, né i tuoi dati privati della community, nelle richieste di annunci. L’SDK pubblicitario di Google può elaborare dati tecnici e dati sulle interazioni con gli annunci, inclusa una posizione approssimativa dedotta dal tuo indirizzo IP. Premium è senza pubblicità.',
    'pt-BR':
        'O BIL não envia seus dados registrados de saúde, nutrição, peso, localização ou perfil, nem seus dados privados da comunidade, nas solicitações de anúncios. O SDK de anúncios do Google pode processar dados técnicos e de interação com anúncios, incluindo uma localização aproximada inferida do seu endereço IP. O Premium não tem anúncios.',
    'pt-PT':
        'O BIL não envia os seus dados registados de saúde, nutrição, peso, localização ou perfil, nem os seus dados privados da comunidade, nos pedidos de anúncios. O SDK de anúncios da Google pode tratar dados técnicos e de interação com anúncios, incluindo uma localização aproximada inferida a partir do seu endereço IP. O Premium não tem anúncios.',
    'ur':
        'BIL اشتہاری درخواستوں میں آپ کے درج کردہ صحت، غذائیت، وزن، مقام یا پروفائل سے متعلق ڈیٹا، یا کمیونٹی کا آپ کا نجی ڈیٹا نہیں بھیجتا۔ Google کا اشتہاری SDK تکنیکی ڈیٹا اور اشتہارات کے ساتھ تعامل سے متعلق ڈیٹا پر کارروائی کر سکتا ہے، جس میں آپ کے IP پتے سے اخذ کیا گیا اندازاً مقام بھی شامل ہے۔ Premium اشتہارات سے پاک ہے۔',
    'fa':
        'BIL در درخواست‌های تبلیغاتی، داده‌های ثبت‌شدهٔ شما دربارهٔ سلامت، تغذیه، وزن، موقعیت مکانی یا نمایه، یا داده‌های خصوصی شما در انجمن را ارسال نمی‌کند. SDK تبلیغاتی Google ممکن است داده‌های فنی و داده‌های تعامل با تبلیغات، از جمله موقعیت مکانی تقریبی استنباط‌شده از نشانی IP شما را پردازش کند. Premium بدون تبلیغات است.',
    'hi':
        'BIL विज्ञापन अनुरोधों में आपके दर्ज किए गए स्वास्थ्य, पोषण, वज़न, स्थान या प्रोफ़ाइल से जुड़े डेटा या कम्युनिटी में मौजूद आपके निजी डेटा को नहीं भेजता है। Google का विज्ञापन SDK तकनीकी डेटा और विज्ञापनों के साथ इंटरैक्शन से जुड़े डेटा को प्रोसेस कर सकता है, जिसमें आपके IP पते से मोटे तौर पर अनुमानित स्थान भी शामिल है। Premium में विज्ञापन नहीं होते।',
    'id':
        'BIL tidak mengirimkan data kesehatan, nutrisi, berat badan, lokasi, atau profil yang Anda catat, maupun data komunitas pribadi Anda, dalam permintaan iklan. SDK iklan Google dapat memproses data teknis dan interaksi iklan, termasuk perkiraan lokasi yang disimpulkan dari alamat IP Anda. Premium bebas iklan.',
    'ms':
        'BIL tidak menghantar data kesihatan, pemakanan, berat badan, lokasi atau profil yang anda rekodkan, atau data komuniti peribadi anda, dalam permintaan iklan. SDK iklan Google mungkin memproses data teknikal dan interaksi iklan, termasuk anggaran lokasi yang disimpulkan daripada alamat IP anda. Premium bebas iklan.',
    'ja':
        'BILは、記録した健康、栄養、体重、位置情報、プロフィールのデータや、非公開のコミュニティデータを広告リクエストに含めて送信しません。Googleの広告SDKは、IPアドレスから推定されるおおよその位置情報を含む、技術データや広告の操作に関するデータを処理する場合があります。Premiumでは広告は表示されません。',
    'ko':
        'BIL은 광고 요청에 사용자가 기록한 건강, 영양, 체중, 위치, 프로필 데이터나 비공개 커뮤니티 데이터를 포함하여 전송하지 않습니다. Google의 광고 SDK는 IP 주소에서 추정한 대략적인 위치를 포함한 기술 데이터와 광고 상호작용 데이터를 처리할 수 있습니다. Premium에는 광고가 없습니다.',
    'zh-Hans':
        'BIL不会在广告请求中发送您记录的健康、营养、体重、位置、个人资料或私密社区数据。Google的广告SDK可能会处理技术数据和广告互动数据，包括根据您的IP地址推断的大致位置。Premium不显示广告。',
    'zh-Hant':
        'BIL不會在廣告請求中傳送您記錄的健康、營養、體重、位置、個人資料或私人社群資料。Google的廣告SDK可能會處理技術資料和廣告互動資料，包括根據您的IP位址推斷的大致位置。Premium不顯示廣告。',
    'ru':
        'BIL не отправляет в рекламных запросах записанные вами данные о здоровье, питании, весе, местоположении или профиле, а также ваши непубличные данные сообщества. Рекламный SDK Google может обрабатывать технические данные и данные о взаимодействии с рекламой, включая приблизительное местоположение, определённое по вашему IP-адресу. В Premium нет рекламы.',
    'bn':
        'BIL বিজ্ঞাপনের অনুরোধে আপনার নথিভুক্ত স্বাস্থ্য, পুষ্টি, ওজন, অবস্থান বা প্রোফাইলের তথ্য কিংবা কমিউনিটিতে থাকা আপনার ব্যক্তিগত তথ্য পাঠায় না। Google-এর বিজ্ঞাপন SDK প্রযুক্তিগত তথ্য এবং বিজ্ঞাপনের সঙ্গে মিথস্ক্রিয়ার তথ্য প্রক্রিয়া করতে পারে, যার মধ্যে আপনার IP ঠিকানা থেকে অনুমান করা আনুমানিক অবস্থানও রয়েছে। Premium-এ কোনো বিজ্ঞাপন নেই।',
    'vi':
        'BIL không gửi dữ liệu bạn đã ghi lại về sức khỏe, dinh dưỡng, cân nặng, vị trí hoặc hồ sơ, hay dữ liệu cộng đồng riêng tư của bạn, trong các yêu cầu quảng cáo. SDK quảng cáo của Google có thể xử lý dữ liệu kỹ thuật và dữ liệu tương tác với quảng cáo, bao gồm vị trí gần đúng được suy ra từ địa chỉ IP của bạn. Premium không có quảng cáo.',
    'th':
        'BIL ไม่ส่งข้อมูลสุขภาพ โภชนาการ น้ำหนัก ตำแหน่งที่ตั้ง หรือโปรไฟล์ที่คุณบันทึกไว้ หรือข้อมูลส่วนตัวของคุณในชุมชนไปกับคำขอโฆษณา SDK โฆษณาของ Google อาจประมวลผลข้อมูลทางเทคนิคและข้อมูลการโต้ตอบกับโฆษณา รวมถึงตำแหน่งที่ตั้งโดยประมาณที่อนุมานจากที่อยู่ IP ของคุณ Premium ไม่มีโฆษณา',
    'pl':
        'BIL nie wysyła w żądaniach reklam zapisanych przez Ciebie danych dotyczących zdrowia, odżywiania, masy ciała, lokalizacji ani profilu, ani Twoich prywatnych danych społecznościowych. Pakiet SDK reklam Google może przetwarzać dane techniczne i dane dotyczące interakcji z reklamami, w tym przybliżoną lokalizację ustaloną na podstawie Twojego adresu IP. Premium nie zawiera reklam.',
    'nl':
        'BIL verstuurt je vastgelegde gegevens over gezondheid, voeding, gewicht, locatie of profiel en je privégegevens binnen de community niet in advertentieverzoeken. De advertentie-SDK van Google kan technische gegevens en gegevens over interacties met advertenties verwerken, waaronder een geschatte locatie die uit je IP-adres wordt afgeleid. Premium is advertentievrij.',
    'uk':
        'BIL не надсилає в рекламних запитах записані вами дані про здоров’я, харчування, вагу, місцеперебування чи профіль, а також ваші приватні дані спільноти. Рекламний SDK Google може обробляти технічні дані та дані про взаємодію з рекламою, зокрема приблизне місцеперебування, визначене за вашою IP-адресою. У Premium немає реклами.',
  };

  static const _iosTrackingConsent = <String, String>{
    'en':
        'On iOS, ads require Apple’s tracking permission and Google’s advertising consent checks. If you decline tracking, ads stay off and you can keep using your plan.',
    'ar':
        'على iOS، يتطلب عرض الإعلانات إذن التتبّع من Apple والتحقق من الموافقة الإعلانية لدى Google. إذا رفضت التتبّع، تظل الإعلانات متوقفة ويمكنك مواصلة استخدام خطتك.',
    'bn':
        'iOS-এ বিজ্ঞাপন দেখাতে Apple-এর ট্র্যাকিং অনুমতি ও Google-এর বিজ্ঞাপন সম্মতি যাচাই প্রয়োজন। ট্র্যাকিংয়ের অনুমতি না দিলে বিজ্ঞাপন বন্ধ থাকবে এবং আপনি আপনার প্ল্যান ব্যবহার চালিয়ে যেতে পারবেন।',
    'de':
        'Unter iOS setzen Anzeigen die Tracking-Erlaubnis von Apple und die Prüfung Ihrer Werbeeinwilligung durch Google voraus. Lehnen Sie Tracking ab, bleiben Anzeigen aus und Sie können Ihren Tarif weiter nutzen.',
    'es':
        'En iOS, los anuncios requieren el permiso de rastreo de Apple y la verificación del consentimiento publicitario de Google. Si rechazas el rastreo, los anuncios seguirán desactivados y podrás seguir usando tu plan.',
    'fa':
        'در iOS، نمایش تبلیغات به مجوز ردیابی Apple و بررسی رضایت تبلیغاتی Google نیاز دارد. اگر ردیابی را نپذیرید، تبلیغات غیرفعال می‌ماند و می‌توانید طرح خود را همچنان استفاده کنید.',
    'fr':
        'Sur iOS, la publicité nécessite l’autorisation de suivi d’Apple et la vérification de votre consentement publicitaire par Google. Si vous refusez le suivi, les publicités restent désactivées et vous pouvez continuer à utiliser votre forfait.',
    'hi':
        'iOS पर विज्ञापनों के लिए Apple की ट्रैकिंग अनुमति और Google की विज्ञापन सहमति की जाँच ज़रूरी है। अगर आप ट्रैकिंग की अनुमति नहीं देते, तो विज्ञापन बंद रहेंगे और आप अपना प्लान इस्तेमाल करते रह सकते हैं।',
    'id':
        'Di iOS, iklan memerlukan izin pelacakan dari Apple serta pemeriksaan persetujuan iklan oleh Google. Jika Anda menolak pelacakan, iklan tetap nonaktif dan Anda dapat terus menggunakan paket Anda.',
    'it':
        'Su iOS, gli annunci richiedono l’autorizzazione al tracciamento di Apple e la verifica del consenso pubblicitario da parte di Google. Se neghi il tracciamento, gli annunci restano disattivati e puoi continuare a usare il tuo piano.',
    'ja':
        'iOSで広告を表示するには、Appleのトラッキング許可とGoogleの広告同意の確認が必要です。トラッキングを許可しない場合、広告は表示されず、ご利用中のプランは引き続き使えます。',
    'ko':
        'iOS에서 광고를 표시하려면 Apple의 추적 허용과 Google의 광고 동의 확인이 필요합니다. 추적을 허용하지 않으면 광고가 표시되지 않으며 현재 요금제를 계속 이용할 수 있습니다.',
    'ms':
        'Pada iOS, iklan memerlukan kebenaran penjejakan Apple dan semakan persetujuan iklan oleh Google. Jika anda menolak penjejakan, iklan kekal dimatikan dan anda boleh terus menggunakan pelan anda.',
    'nl':
        'Op iOS vereisen advertenties trackingtoestemming van Apple en controle van je advertentietoestemming door Google. Als je tracking weigert, blijven advertenties uit en kun je je abonnement blijven gebruiken.',
    'pl':
        'Na iOS wyświetlanie reklam wymaga zgody na śledzenie w systemie Apple i sprawdzenia zgody reklamowej przez Google. Jeśli odmówisz śledzenia, reklamy pozostaną wyłączone, a Ty nadal możesz korzystać ze swojego planu.',
    'pt-BR':
        'No iOS, os anúncios exigem a permissão de rastreamento da Apple e a verificação do consentimento para publicidade pelo Google. Se você recusar o rastreamento, os anúncios continuam desativados e você pode seguir usando seu plano.',
    'pt-PT':
        'No iOS, os anúncios exigem a autorização de seguimento da Apple e a verificação do consentimento para publicidade pela Google. Se recusar o seguimento, os anúncios permanecem desativados e pode continuar a utilizar o seu plano.',
    'ru':
        'На iOS для показа рекламы требуются разрешение Apple на отслеживание и проверка согласия на рекламу со стороны Google. Если вы запретите отслеживание, реклама останется выключенной, а вы сможете продолжать пользоваться своим тарифом.',
    'th':
        'บน iOS การแสดงโฆษณาต้องได้รับอนุญาตให้ติดตามจาก Apple และผ่านการตรวจสอบความยินยอมด้านโฆษณาของ Google หากคุณไม่อนุญาตให้ติดตาม ระบบจะไม่แสดงโฆษณา และคุณยังใช้แผนของคุณต่อได้',
    'tr':
        'iOS’ta reklam göstermek için Apple’ın takip izni ve Google’ın reklam onayı kontrolleri gerekir. Takibe izin vermezseniz reklamlar kapalı kalır ve planınızı kullanmaya devam edebilirsiniz.',
    'uk':
        'На iOS для показу реклами потрібні дозвіл Apple на відстеження та перевірка рекламної згоди з боку Google. Якщо ви відмовитеся від відстеження, реклама залишиться вимкненою, а ви зможете й надалі користуватися своїм планом.',
    'ur':
        'iOS پر اشتہارات کے لیے Apple کی ٹریکنگ کی اجازت اور Google کی اشتہاری رضامندی کی جانچ ضروری ہے۔ اگر آپ ٹریکنگ سے انکار کریں تو اشتہارات بند رہیں گے اور آپ اپنا پلان استعمال کرتے رہ سکتے ہیں۔',
    'vi':
        'Trên iOS, quảng cáo cần có quyền theo dõi của Apple và phải qua bước xác minh sự đồng ý cho quảng cáo của Google. Nếu từ chối theo dõi, quảng cáo vẫn tắt và bạn vẫn có thể tiếp tục sử dụng gói của mình.',
    'zh-Hans':
        '在 iOS 上，展示广告需要获得 Apple 的跟踪许可，并通过 Google 的广告同意检查。如果您拒绝跟踪，广告将保持关闭，您仍可继续使用当前套餐。',
    'zh-Hant':
        '在 iOS 上，顯示廣告需要取得 Apple 的追蹤許可，並通過 Google 的廣告同意檢查。如果您拒絕追蹤，廣告將保持關閉，您仍可繼續使用目前的方案。',
  };

  static String forLocale(String localeTag) => _forLocale(values, localeTag);

  static String iosTrackingConsentForLocale(String localeTag) =>
      _forLocale(_iosTrackingConsent, localeTag);

  static String _forLocale(Map<String, String> copy, String localeTag) {
    final normalized = localeTag.replaceAll('_', '-').toLowerCase();
    for (final entry in copy.entries) {
      if (entry.key.toLowerCase() == normalized) return entry.value;
    }
    return copy[normalized.split('-').first] ?? copy['en']!;
  }
}
