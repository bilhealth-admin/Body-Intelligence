import 'package:flutter/widgets.dart';

import '../../app/localization/bil_locale_policy.dart';

typedef TodayWidgetPrivacyCopy = ({
  String title,
  String description,
  String saveError,
});

TodayWidgetPrivacyCopy todayWidgetPrivacyCopy(Locale locale) {
  final (title, description, saveError) =
      todayWidgetPrivacyStrings[BilLocalePolicy.canonicalTag(locale)] ??
      todayWidgetPrivacyStrings['en']!;
  return (title: title, description: description, saveError: saveError);
}

const todayWidgetPrivacyStrings = <String, (String, String, String)>{
  'ar': (
    'إظهار ملخص اليوم على الشاشة الرئيسية',
    'يمكن لمن يرى شاشتك الرئيسية رؤية السعرات والمغذيات والماء. يسري هذا الخيار على هذا الحساب على هذا الجهاز.',
    'تعذّر حفظ هذا الخيار.',
  ),
  'en': (
    'Show Today on the Home Screen',
    'Anyone who sees your Home Screen may see your calories, macros, and water. This choice applies to this account on this device.',
    'Couldn’t save this choice.',
  ),
  'fr': (
    'Afficher le résumé du jour sur l’écran d’accueil',
    'Les calories, les macronutriments et l’eau peuvent être visibles par toute personne qui voit votre écran d’accueil. Ce choix vaut pour ce compte sur cet appareil.',
    'Impossible d’enregistrer ce choix.',
  ),
  'es': (
    'Mostrar el resumen de hoy en la pantalla de inicio',
    'Cualquiera que vea tu pantalla de inicio puede ver las calorías, los macronutrientes y el agua. Esta opción se aplica a esta cuenta en este dispositivo.',
    'No se pudo guardar esta opción.',
  ),
  'tr': (
    'Günün özetini ana ekranda göster',
    'Ana ekranınızı görenler kalori, makro besin ve su bilgilerinizi görebilir. Bu seçim yalnızca bu cihazdaki bu hesap için geçerlidir.',
    'Bu seçim kaydedilemedi.',
  ),
  'de': (
    'Tagesübersicht auf dem Startbildschirm anzeigen',
    'Wer deinen Startbildschirm sieht, kann deine Kalorien, Makronährstoffe und Trinkmenge sehen. Diese Einstellung gilt für dieses Konto auf diesem Gerät.',
    'Diese Einstellung konnte nicht gespeichert werden.',
  ),
  'it': (
    'Mostra il riepilogo di oggi nella schermata Home',
    'Chiunque veda la schermata Home può vedere calorie, macronutrienti e acqua. Questa scelta vale per questo account su questo dispositivo.',
    'Impossibile salvare questa scelta.',
  ),
  'pt-BR': (
    'Mostrar o resumo de hoje na tela inicial',
    'Quem vir sua tela inicial poderá ver suas calorias, seus macronutrientes e seu consumo de água. Esta opção vale para esta conta neste dispositivo.',
    'Não foi possível salvar esta opção.',
  ),
  'pt-PT': (
    'Mostrar o resumo de hoje no ecrã principal',
    'Quem vir o teu ecrã principal pode ver as calorias, os macronutrientes e a quantidade de água que registaste. Esta opção aplica-se a esta conta neste dispositivo.',
    'Não foi possível guardar esta opção.',
  ),
  'ur': (
    'ہوم اسکرین پر آج کا خلاصہ دکھائیں',
    'جو کوئی آپ کی ہوم اسکرین دیکھے وہ آپ کی کیلوریز، بڑے غذائی اجزا اور پانی کی مقدار دیکھ سکتا ہے۔ یہ انتخاب اس ڈیوائس پر اسی اکاؤنٹ کے لیے ہے۔',
    'یہ انتخاب محفوظ نہیں ہو سکا۔',
  ),
  'fa': (
    'نمایش خلاصهٔ امروز در صفحهٔ اصلی',
    'هرکس صفحهٔ اصلی‌تان را ببیند، ممکن است کالری، درشت‌مغذی‌ها و مقدار آب مصرفی شما را ببیند. این انتخاب برای همین حساب در همین دستگاه اعمال می‌شود.',
    'این انتخاب ذخیره نشد.',
  ),
  'hi': (
    'होम स्क्रीन पर आज का सारांश दिखाएँ',
    'आपकी होम स्क्रीन देखने वाला कोई भी व्यक्ति आपकी कैलोरी, प्रमुख पोषक तत्व और पानी की मात्रा देख सकता है। यह विकल्प इसी डिवाइस पर इसी खाते के लिए है।',
    'यह विकल्प सेव नहीं हो सका।',
  ),
  'id': (
    'Tampilkan ringkasan hari ini di layar utama',
    'Siapa pun yang melihat layar utama Anda dapat melihat kalori, makronutrien, dan jumlah air minum Anda. Pilihan ini berlaku untuk akun ini di perangkat ini.',
    'Pilihan ini tidak dapat disimpan.',
  ),
  'ms': (
    'Paparkan ringkasan hari ini pada skrin utama',
    'Sesiapa yang melihat skrin utama anda boleh melihat kalori, makronutrien dan jumlah air yang anda minum. Pilihan ini hanya terpakai pada akaun ini dalam peranti ini.',
    'Pilihan ini tidak dapat disimpan.',
  ),
  'ja': (
    'ホーム画面に今日の概要を表示',
    'ホーム画面を見た人に、カロリー、三大栄養素、水分摂取量が見える場合があります。この設定は、この端末のこのアカウントに適用されます。',
    'この設定を保存できませんでした。',
  ),
  'ko': (
    '홈 화면에 오늘 요약 표시',
    '홈 화면을 보는 사람은 칼로리, 3대 영양소, 물 섭취량을 볼 수 있습니다. 이 설정은 이 기기의 현재 계정에 적용됩니다.',
    '이 설정을 저장할 수 없습니다.',
  ),
  'zh-Hans': (
    '在主屏幕上显示今日摘要',
    '能看到你主屏幕的人可能会看到你的热量、宏量营养素和饮水量。此选项适用于此设备上的当前账号。',
    '无法保存此选项。',
  ),
  'zh-Hant': (
    '在主畫面顯示今日摘要',
    '看得到你主畫面的人可能會看到你的熱量、巨量營養素和飲水量。此選項適用於這部裝置上的目前帳號。',
    '無法儲存此選項。',
  ),
  'ru': (
    'Показывать сводку дня на главном экране',
    'Любой, кто видит ваш главный экран, может увидеть данные о калориях, макронутриентах и воде. Настройка действует для этого аккаунта на этом устройстве.',
    'Не удалось сохранить настройку.',
  ),
  'bn': (
    'হোম স্ক্রিনে আজকের সারাংশ দেখান',
    'আপনার হোম স্ক্রিন যিনি দেখবেন, তিনি আপনার ক্যালরি, প্রধান পুষ্টি উপাদান ও পানির পরিমাণ দেখতে পারেন। এই পছন্দ শুধু এই ডিভাইসের এই অ্যাকাউন্টে প্রযোজ্য।',
    'এই পছন্দটি সেভ করা যায়নি।',
  ),
  'vi': (
    'Hiện tóm tắt hôm nay trên màn hình chính',
    'Bất kỳ ai nhìn thấy màn hình chính đều có thể thấy lượng calo, các chất dinh dưỡng đa lượng và lượng nước của bạn. Lựa chọn này áp dụng cho tài khoản này trên thiết bị này.',
    'Không thể lưu lựa chọn này.',
  ),
  'th': (
    'แสดงสรุปวันนี้บนหน้าจอโฮม',
    'ผู้ที่เห็นหน้าจอโฮมของคุณอาจเห็นข้อมูลแคลอรี สารอาหารหลัก และปริมาณน้ำที่ดื่ม การตั้งค่านี้ใช้กับบัญชีนี้บนอุปกรณ์นี้',
    'บันทึกการตั้งค่านี้ไม่ได้',
  ),
  'pl': (
    'Pokaż podsumowanie dnia na ekranie głównym',
    'Każdy, kto zobaczy Twój ekran główny, może zobaczyć informacje o kaloriach, makroskładnikach i wypitej wodzie. To ustawienie dotyczy tego konta na tym urządzeniu.',
    'Nie udało się zapisać tego ustawienia.',
  ),
  'nl': (
    'Dagoverzicht op het beginscherm tonen',
    'Iedereen die je beginscherm ziet, kan je calorieën, macronutriënten en waterinname zien. Deze keuze geldt voor dit account op dit apparaat.',
    'Deze keuze kon niet worden opgeslagen.',
  ),
  'uk': (
    'Показувати підсумок дня на початковому екрані',
    'Ті, хто бачить ваш початковий екран, можуть побачити дані про калорії, макронутрієнти й воду. Налаштування діє для цього облікового запису на цьому пристрої.',
    'Не вдалося зберегти це налаштування.',
  ),
};
