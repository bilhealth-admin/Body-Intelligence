import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'smart_plan_copy_sources.dart';

const _targets = <String, String>{
  'de': 'de',
  'it': 'it',
  'pt-BR': 'pt-BR',
  'pt-PT': 'pt-PT',
  'ur': 'ur',
  'fa': 'fa',
  'hi': 'hi',
  'id': 'id',
  'ms': 'ms',
  'ja': 'ja',
  'ko': 'ko',
  'zh-Hans': 'zh-CN',
  'zh-Hant': 'zh-TW',
  'ru': 'ru',
  'bn': 'bn',
  'vi': 'vi',
  'th': 'th',
  'pl': 'pl',
  'nl': 'nl',
  'uk': 'uk',
};

const _coachBaseTargets = <String, String>{
  'ar': 'ar',
  'fr': 'fr',
  'es': 'es',
  'tr': 'tr',
};

const _delimiter = 'ZXQPSEGMENT9X7ZXQP';
const _bilToken = 'ZXQPBILBRAND9X7ZXQP';
const _coachToken = 'ZXQPAICOACHBRAND9X7ZXQP';
const _premiumToken = 'ZXQPPREMIUMBRAND9X7ZXQP';
const _geminiToken = 'ZXQPGEMINIBRAND9X7ZXQP';

const _remoteNotificationDeliveryUnavailable =
    'Remote notification delivery is not configured in this build.';

// Reviewed exceptions where the generic translator preserved an English UI
// label even though the locale has a clearer native equivalent.
const _reviewedOverrides = <(String, String), String>{
  ("ar", "Loading recipes"): "جارٍ تحميل الوصفات",
  ("ar", "Could not load recipes."): "تعذّر تحميل الوصفات.",
  ("ar", "Search compatible recipes"): "ابحث في الوصفات المتوافقة",
  ("ar", "Browse recipes"): "تصفّح الوصفات",
  ("fr", "Loading recipes"): "Chargement des recettes",
  ("fr", "Could not load recipes."): "Impossible de charger les recettes.",
  ("fr", "Search compatible recipes"): "Rechercher des recettes compatibles",
  ("fr", "Browse recipes"): "Parcourir les recettes",
  ("es", "Loading recipes"): "Cargando recetas",
  ("es", "Could not load recipes."): "No se pudieron cargar las recetas.",
  ("es", "Search compatible recipes"): "Buscar recetas compatibles",
  ("es", "Browse recipes"): "Explorar recetas",
  ("tr", "Loading recipes"): "Tarifler yükleniyor",
  ("tr", "Could not load recipes."): "Tarifler yüklenemedi.",
  ("tr", "Search compatible recipes"): "Uygun tarifleri ara",
  ("tr", "Browse recipes"): "Tariflere göz at",
  ("de", "Loading recipes"): "Rezepte werden geladen",
  ("de", "Could not load recipes."): "Rezepte konnten nicht geladen werden.",
  ("de", "Search compatible recipes"): "Passende Rezepte suchen",
  ("de", "Browse recipes"): "Rezepte durchsuchen",
  ("it", "Loading recipes"): "Caricamento delle ricette",
  ("it", "Could not load recipes."): "Impossibile caricare le ricette.",
  ("it", "Search compatible recipes"): "Cerca ricette compatibili",
  ("it", "Browse recipes"): "Sfoglia le ricette",
  ("pt-BR", "Loading recipes"): "Carregando receitas",
  ("pt-BR", "Could not load recipes."):
      "Não foi possível carregar as receitas.",
  ("pt-BR", "Search compatible recipes"): "Buscar receitas compatíveis",
  ("pt-BR", "Browse recipes"): "Explorar receitas",
  ("pt-PT", "Loading recipes"): "A carregar receitas",
  ("pt-PT", "Could not load recipes."):
      "Não foi possível carregar as receitas.",
  ("pt-PT", "Search compatible recipes"): "Pesquisar receitas compatíveis",
  ("pt-PT", "Browse recipes"): "Explorar receitas",
  ("ur", "Loading recipes"): "ترکیبیں لوڈ ہو رہی ہیں",
  ("ur", "Could not load recipes."): "ترکیبیں لوڈ نہیں ہو سکیں۔",
  ("ur", "Search compatible recipes"): "موزوں ترکیبیں تلاش کریں",
  ("ur", "Browse recipes"): "ترکیبیں دیکھیں",
  ("fa", "Loading recipes"): "در حال بارگذاری دستورها",
  ("fa", "Could not load recipes."): "بارگذاری دستورها ممکن نشد.",
  ("fa", "Search compatible recipes"): "دستورهای سازگار را جست‌وجو کنید",
  ("fa", "Browse recipes"): "مرور دستورها",
  ("hi", "Loading recipes"): "रेसिपी लोड हो रही हैं",
  ("hi", "Could not load recipes."): "रेसिपी लोड नहीं हो सकीं।",
  ("hi", "Search compatible recipes"): "अनुकूल रेसिपी खोजें",
  ("hi", "Browse recipes"): "रेसिपी देखें",
  ("id", "Loading recipes"): "Memuat resep",
  ("id", "Could not load recipes."): "Resep tidak dapat dimuat.",
  ("id", "Search compatible recipes"): "Cari resep yang sesuai",
  ("id", "Browse recipes"): "Jelajahi resep",
  ("ms", "Loading recipes"): "Memuatkan resipi",
  ("ms", "Could not load recipes."): "Resipi tidak dapat dimuatkan.",
  ("ms", "Search compatible recipes"): "Cari resipi yang sesuai",
  ("ms", "Browse recipes"): "Layari resipi",
  ("ja", "Loading recipes"): "レシピを読み込み中",
  ("ja", "Could not load recipes."): "レシピを読み込めませんでした。",
  ("ja", "Search compatible recipes"): "条件に合うレシピを検索",
  ("ja", "Browse recipes"): "レシピを見る",
  ("ko", "Loading recipes"): "레시피를 불러오는 중",
  ("ko", "Could not load recipes."): "레시피를 불러올 수 없습니다.",
  ("ko", "Search compatible recipes"): "조건에 맞는 레시피 검색",
  ("ko", "Browse recipes"): "레시피 둘러보기",
  ("zh-Hans", "Loading recipes"): "正在加载食谱",
  ("zh-Hans", "Could not load recipes."): "无法加载食谱。",
  ("zh-Hans", "Search compatible recipes"): "搜索符合条件的食谱",
  ("zh-Hans", "Browse recipes"): "浏览食谱",
  ("zh-Hant", "Loading recipes"): "正在載入食譜",
  ("zh-Hant", "Could not load recipes."): "無法載入食譜。",
  ("zh-Hant", "Search compatible recipes"): "搜尋符合條件的食譜",
  ("zh-Hant", "Browse recipes"): "瀏覽食譜",
  ("ru", "Loading recipes"): "Загрузка рецептов",
  ("ru", "Could not load recipes."): "Не удалось загрузить рецепты.",
  ("ru", "Search compatible recipes"): "Поиск подходящих рецептов",
  ("ru", "Browse recipes"): "Просмотреть рецепты",
  ("bn", "Loading recipes"): "রেসিপি লোড হচ্ছে",
  ("bn", "Could not load recipes."): "রেসিপি লোড করা যায়নি।",
  ("bn", "Search compatible recipes"): "উপযুক্ত রেসিপি খুঁজুন",
  ("bn", "Browse recipes"): "রেসিপি দেখুন",
  ("vi", "Loading recipes"): "Đang tải công thức nấu ăn",
  ("vi", "Could not load recipes."): "Không thể tải công thức nấu ăn.",
  ("vi", "Search compatible recipes"): "Tìm công thức phù hợp",
  ("vi", "Browse recipes"): "Xem các công thức",
  ("th", "Loading recipes"): "กำลังโหลดสูตรอาหาร",
  ("th", "Could not load recipes."): "ไม่สามารถโหลดสูตรอาหารได้",
  ("th", "Search compatible recipes"): "ค้นหาสูตรอาหารที่ตรงเงื่อนไข",
  ("th", "Browse recipes"): "ดูสูตรอาหาร",
  ("pl", "Loading recipes"): "Wczytywanie przepisów",
  ("pl", "Could not load recipes."): "Nie udało się wczytać przepisów.",
  ("pl", "Search compatible recipes"): "Szukaj pasujących przepisów",
  ("pl", "Browse recipes"): "Przeglądaj przepisy",
  ("nl", "Loading recipes"): "Recepten worden geladen",
  ("nl", "Could not load recipes."): "Recepten konden niet worden geladen.",
  ("nl", "Search compatible recipes"): "Zoek passende recepten",
  ("nl", "Browse recipes"): "Bekijk recepten",
  ("uk", "Loading recipes"): "Завантаження рецептів",
  ("uk", "Could not load recipes."): "Не вдалося завантажити рецепти.",
  ("uk", "Search compatible recipes"): "Пошук відповідних рецептів",
  ("uk", "Browse recipes"): "Переглянути рецепти",
  ("de", "Share of daily nutrition goals"):
      "Anteil der täglichen Nährstoffziele",
  ("it", "Share of daily nutrition goals"):
      "Quota degli obiettivi nutrizionali giornalieri",
  ("pt-BR", "Share of daily nutrition goals"):
      "Percentual das metas nutricionais diárias",
  ("pt-PT", "Share of daily nutrition goals"):
      "Percentagem das metas nutricionais diárias",
  ("ur", "Share of daily nutrition goals"): "روزانہ غذائی اہداف کا حصہ",
  ("fa", "Share of daily nutrition goals"): "سهم از اهداف تغذیه‌ای روزانه",
  ("hi", "Share of daily nutrition goals"): "दैनिक पोषण लक्ष्यों का हिस्सा",
  ("id", "Share of daily nutrition goals"):
      "Persentase dari target gizi harian",
  ("ms", "Share of daily nutrition goals"): "Peratus sasaran pemakanan harian",
  ("ja", "Share of daily nutrition goals"): "1日の栄養目標に対する割合",
  ("ko", "Share of daily nutrition goals"): "일일 영양 목표 대비 비율",
  ("zh-Hans", "Share of daily nutrition goals"): "占每日营养目标的比例",
  ("zh-Hant", "Share of daily nutrition goals"): "占每日營養目標的比例",
  ("ru", "Share of daily nutrition goals"): "Доля от суточных целей по питанию",
  ("bn", "Share of daily nutrition goals"): "দৈনিক পুষ্টির লক্ষ্যমাত্রার অংশ",
  ("vi", "Share of daily nutrition goals"):
      "Tỷ lệ so với mục tiêu dinh dưỡng hằng ngày",
  ("th", "Share of daily nutrition goals"): "สัดส่วนของเป้าหมายโภชนาการรายวัน",
  ("pl", "Share of daily nutrition goals"):
      "Udział w dziennych celach żywieniowych",
  ("nl", "Share of daily nutrition goals"):
      "Aandeel van de dagelijkse voedingsdoelen",
  ("uk", "Share of daily nutrition goals"):
      "Частка від добових цілей харчування",
  ("de", "Preparing your reply…"): "Deine Antwort wird vorbereitet…",
  ("de", "Working on your question…"): "Deine Frage wird bearbeitet…",
  ("de", "Thanks for waiting…"): "Danke fürs Warten…",
  ("de", "Copy message"): "Nachricht kopieren",
  ("de", "Loading posts"): "Beiträge werden geladen",
  (
    "de",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach konnte die Antwort nicht abschließen. Deine Frage bleibt in diesem Chat; prüfe frühere Aktionen, bevor du es erneut versuchst.",
  ("it", "Preparing your reply…"): "Preparazione della risposta…",
  ("it", "Working on your question…"): "Sto elaborando la tua domanda…",
  ("it", "Thanks for waiting…"): "Grazie per l’attesa…",
  ("it", "Copy message"): "Copia messaggio",
  ("it", "Loading posts"): "Caricamento dei post",
  (
    "it",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach non ha potuto completare la risposta. La tua domanda rimane in questa chat; controlla le azioni precedenti prima di riprovare.",
  ("pt-BR", "Preparing your reply…"): "Preparando sua resposta…",
  ("pt-BR", "Working on your question…"): "Analisando sua pergunta…",
  ("pt-BR", "Thanks for waiting…"): "Obrigado por aguardar…",
  ("pt-BR", "Copy message"): "Copiar mensagem",
  ("pt-BR", "Loading posts"): "Carregando publicações",
  (
    "pt-BR",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "O AI Coach não conseguiu concluir a resposta. Sua pergunta permanece nesta conversa; revise as ações anteriores antes de tentar novamente.",
  ("pt-PT", "Preparing your reply…"): "A preparar a sua resposta…",
  ("pt-PT", "Working on your question…"): "A analisar a sua pergunta…",
  ("pt-PT", "Thanks for waiting…"): "Obrigado por aguardar…",
  ("pt-PT", "Copy message"): "Copiar mensagem",
  ("pt-PT", "Loading posts"): "A carregar publicações",
  (
    "pt-PT",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "O AI Coach não conseguiu concluir a resposta. A sua pergunta permanece nesta conversa; reveja as ações anteriores antes de tentar novamente.",
  ("ur", "Preparing your reply…"): "آپ کا جواب تیار کیا جا رہا ہے…",
  ("ur", "Working on your question…"): "آپ کے سوال پر کام جاری ہے…",
  ("ur", "Thanks for waiting…"): "انتظار کرنے کا شکریہ…",
  ("ur", "Copy message"): "پیغام کاپی کریں",
  ("ur", "Loading posts"): "پوسٹس لوڈ ہو رہی ہیں",
  (
    "ur",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach جواب مکمل نہیں کر سکا۔ آپ کا سوال اس چیٹ میں موجود ہے؛ دوبارہ کوشش سے پہلے پچھلے اقدامات کا جائزہ لیں۔",
  ("fa", "Preparing your reply…"): "در حال آماده‌سازی پاسخ شما…",
  ("fa", "Working on your question…"): "در حال بررسی پرسش شما…",
  ("fa", "Thanks for waiting…"): "از صبر شما سپاسگزاریم…",
  ("fa", "Copy message"): "کپی پیام",
  ("fa", "Loading posts"): "در حال بارگیری پست‌ها",
  (
    "fa",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach نتوانست پاسخ را کامل کند. پرسش شما در این گفتگو باقی می‌ماند؛ پیش از تلاش دوباره، اقدامات قبلی را بررسی کنید.",
  ("hi", "Preparing your reply…"): "आपका जवाब तैयार हो रहा है…",
  ("hi", "Working on your question…"): "आपके सवाल पर काम जारी है…",
  ("hi", "Thanks for waiting…"): "इंतज़ार करने के लिए धन्यवाद…",
  ("hi", "Copy message"): "संदेश कॉपी करें",
  ("hi", "Loading posts"): "पोस्ट लोड हो रही हैं",
  (
    "hi",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach जवाब पूरा नहीं कर सका। आपका सवाल इस चैट में मौजूद है; दोबारा कोशिश करने से पहले पिछली कार्रवाइयाँ जाँचें।",
  ("id", "Preparing your reply…"): "Menyiapkan jawaban Anda…",
  ("id", "Working on your question…"): "Memproses pertanyaan Anda…",
  ("id", "Thanks for waiting…"): "Terima kasih sudah menunggu…",
  ("id", "Copy message"): "Salin pesan",
  ("id", "Loading posts"): "Memuat postingan",
  (
    "id",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach tidak dapat menyelesaikan jawaban. Pertanyaan Anda tetap ada di obrolan ini; tinjau tindakan sebelumnya sebelum mencoba lagi.",
  ("ms", "Preparing your reply…"): "Menyediakan jawapan anda…",
  ("ms", "Working on your question…"): "Sedang meneliti soalan anda…",
  ("ms", "Thanks for waiting…"): "Terima kasih kerana menunggu…",
  ("ms", "Copy message"): "Salin mesej",
  ("ms", "Loading posts"): "Memuatkan siaran",
  (
    "ms",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach tidak dapat melengkapkan jawapan. Soalan anda kekal dalam sembang ini; semak tindakan terdahulu sebelum mencuba lagi.",
  ("ja", "Preparing your reply…"): "回答を準備しています…",
  ("ja", "Working on your question…"): "ご質問を処理しています…",
  ("ja", "Thanks for waiting…"): "お待ちいただきありがとうございます…",
  ("ja", "Copy message"): "メッセージをコピー",
  ("ja", "Loading posts"): "投稿を読み込み中",
  (
    "ja",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coachは回答を完了できませんでした。ご質問はこのチャットに残っています。再試行する前に、以前の操作を確認してください。",
  ("ko", "Preparing your reply…"): "답변을 준비하고 있어요…",
  ("ko", "Working on your question…"): "질문을 처리하고 있어요…",
  ("ko", "Thanks for waiting…"): "기다려 주셔서 감사합니다…",
  ("ko", "Copy message"): "메시지 복사",
  ("ko", "Loading posts"): "게시물 불러오는 중",
  (
    "ko",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach가 답변을 완료하지 못했습니다. 질문은 이 채팅에 남아 있습니다. 다시 시도하기 전에 이전 작업을 확인하세요.",
  ("zh-Hans", "Preparing your reply…"): "正在准备回复…",
  ("zh-Hans", "Working on your question…"): "正在处理你的问题…",
  ("zh-Hans", "Thanks for waiting…"): "感谢等待…",
  ("zh-Hans", "Copy message"): "复制消息",
  ("zh-Hans", "Loading posts"): "正在加载帖子",
  (
    "zh-Hans",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach 未能完成回复。你的问题仍保留在此聊天中；重试前请检查之前的操作。",
  ("zh-Hant", "Preparing your reply…"): "正在準備回覆…",
  ("zh-Hant", "Working on your question…"): "正在處理你的問題…",
  ("zh-Hant", "Thanks for waiting…"): "感謝等候…",
  ("zh-Hant", "Copy message"): "複製訊息",
  ("zh-Hant", "Loading posts"): "正在載入貼文",
  (
    "zh-Hant",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach 未能完成回覆。你的問題仍保留在此聊天中；重試前請檢查先前的操作。",
  ("ru", "Preparing your reply…"): "Готовлю ответ…",
  ("ru", "Working on your question…"): "Работаю над вашим вопросом…",
  ("ru", "Thanks for waiting…"): "Спасибо за ожидание…",
  ("ru", "Copy message"): "Копировать сообщение",
  ("ru", "Loading posts"): "Загрузка публикаций",
  (
    "ru",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach не смог завершить ответ. Ваш вопрос остаётся в этом чате; проверьте предыдущие действия перед повторной попыткой.",
  ("bn", "Preparing your reply…"): "আপনার উত্তর প্রস্তুত হচ্ছে…",
  ("bn", "Working on your question…"): "আপনার প্রশ্ন নিয়ে কাজ চলছে…",
  ("bn", "Thanks for waiting…"): "অপেক্ষা করার জন্য ধন্যবাদ…",
  ("bn", "Copy message"): "বার্তা কপি করুন",
  ("bn", "Loading posts"): "পোস্ট লোড হচ্ছে",
  (
    "bn",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach উত্তর সম্পূর্ণ করতে পারেনি। আপনার প্রশ্ন এই চ্যাটে রয়েছে; আবার চেষ্টা করার আগে আগের কাজগুলো পর্যালোচনা করুন।",
  ("vi", "Preparing your reply…"): "Đang chuẩn bị câu trả lời…",
  ("vi", "Working on your question…"): "Đang xử lý câu hỏi của bạn…",
  ("vi", "Thanks for waiting…"): "Cảm ơn bạn đã chờ…",
  ("vi", "Copy message"): "Sao chép tin nhắn",
  ("vi", "Loading posts"): "Đang tải bài viết",
  (
    "vi",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach không thể hoàn tất câu trả lời. Câu hỏi của bạn vẫn còn trong cuộc trò chuyện này; hãy kiểm tra các thao tác trước đó trước khi thử lại.",
  ("th", "Preparing your reply…"): "กำลังเตรียมคำตอบ…",
  ("th", "Working on your question…"): "กำลังประมวลผลคำถามของคุณ…",
  ("th", "Thanks for waiting…"): "ขอบคุณที่รอ…",
  ("th", "Copy message"): "คัดลอกข้อความ",
  ("th", "Loading posts"): "กำลังโหลดโพสต์",
  (
    "th",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach ไม่สามารถตอบให้เสร็จได้ คำถามของคุณยังอยู่ในแชตนี้ โปรดตรวจสอบการดำเนินการก่อนหน้าก่อนลองอีกครั้ง",
  ("pl", "Preparing your reply…"): "Przygotowuję odpowiedź…",
  ("pl", "Working on your question…"): "Pracuję nad Twoim pytaniem…",
  ("pl", "Thanks for waiting…"): "Dziękuję za cierpliwość…",
  ("pl", "Copy message"): "Kopiuj wiadomość",
  ("pl", "Loading posts"): "Ładowanie postów",
  (
    "pl",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach nie mógł dokończyć odpowiedzi. Twoje pytanie pozostaje na tym czacie; sprawdź wcześniejsze działania przed ponowną próbą.",
  ("nl", "Preparing your reply…"): "Je antwoord wordt voorbereid…",
  ("nl", "Working on your question…"): "Je vraag wordt verwerkt…",
  ("nl", "Thanks for waiting…"): "Bedankt voor het wachten…",
  ("nl", "Copy message"): "Bericht kopiëren",
  ("nl", "Loading posts"): "Berichten laden",
  (
    "nl",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach kon het antwoord niet afronden. Je vraag blijft in deze chat staan; controleer eerdere acties voordat je het opnieuw probeert.",
  ("uk", "Preparing your reply…"): "Готую відповідь…",
  ("uk", "Working on your question…"): "Працюю над вашим запитанням…",
  ("uk", "Thanks for waiting…"): "Дякуємо за очікування…",
  ("uk", "Copy message"): "Копіювати повідомлення",
  ("uk", "Loading posts"): "Завантаження дописів",
  (
    "uk",
    "AI Coach could not complete the reply. Your question remains in this chat; review any earlier actions before retrying.",
  ): "AI Coach не зміг завершити відповідь. Ваше запитання залишається в цьому чаті; перевірте попередні дії перед повторною спробою.",
  ('th', 'All cuisines'): 'อาหารทุกประเภท',
  ('vi', 'Low carb'): 'Ít carbohydrate',
  ('uk', 'Custom'): 'Користувацький',
  ('it', 'Add about {count} g protein'): 'Aggiungi circa {count} g di proteine',
  ('de', 'Needs changes'): 'Änderungen erforderlich',
  ('de', 'BIL Community'): 'BIL-Community',
  (
    'de',
    _remoteNotificationDeliveryUnavailable,
  ): 'Die Zustellung von Remote-Benachrichtigungen ist in diesem Build nicht konfiguriert.',
  ('it', _remoteNotificationDeliveryUnavailable):
      'La consegna delle notifiche remote non è configurata in questa build.',
  ('pt-BR', _remoteNotificationDeliveryUnavailable):
      'O envio de notificações remotas não está configurado nesta versão.',
  (
    'pt-PT',
    _remoteNotificationDeliveryUnavailable,
  ): 'A entrega de notificações remotas não está configurada nesta compilação.',
  ('ur', _remoteNotificationDeliveryUnavailable):
      'اس بلڈ میں ریموٹ اطلاعات کی ترسیل ترتیب نہیں دی گئی ہے۔',
  ('fa', _remoteNotificationDeliveryUnavailable):
      'ارسال اعلان‌های راه دور در این نسخه پیکربندی نشده است.',
  ('hi', _remoteNotificationDeliveryUnavailable):
      'इस बिल्ड में रिमोट नोटिफ़िकेशन डिलीवरी कॉन्फ़िगर नहीं है।',
  ('id', _remoteNotificationDeliveryUnavailable):
      'Pengiriman notifikasi jarak jauh belum dikonfigurasi dalam build ini.',
  (
    'ms',
    _remoteNotificationDeliveryUnavailable,
  ): 'Penghantaran pemberitahuan jauh belum dikonfigurasikan dalam binaan ini.',
  ('ja', _remoteNotificationDeliveryUnavailable): 'このビルドではリモート通知の配信が設定されていません。',
  ('ko', _remoteNotificationDeliveryUnavailable):
      '이 빌드에는 원격 알림 전송이 구성되어 있지 않습니다.',
  ('zh-Hans', _remoteNotificationDeliveryUnavailable): '此版本尚未配置远程通知推送。',
  ('zh-Hant', _remoteNotificationDeliveryUnavailable): '此版本尚未設定遠端通知推送。',
  ('ru', _remoteNotificationDeliveryUnavailable):
      'Доставка удалённых уведомлений не настроена в этой сборке.',
  ('bn', _remoteNotificationDeliveryUnavailable):
      'এই বিল্ডে রিমোট নোটিফিকেশন সরবরাহ কনফিগার করা নেই।',
  ('vi', _remoteNotificationDeliveryUnavailable):
      'Tính năng gửi thông báo từ xa chưa được cấu hình trong bản dựng này.',
  ('th', _remoteNotificationDeliveryUnavailable):
      'ยังไม่ได้กำหนดค่าการส่งการแจ้งเตือนระยะไกลในบิลด์นี้',
  (
    'pl',
    _remoteNotificationDeliveryUnavailable,
  ): 'Dostarczanie powiadomień zdalnych nie jest skonfigurowane w tej kompilacji.',
  ('nl', _remoteNotificationDeliveryUnavailable):
      'Externe meldingen zijn niet geconfigureerd in deze build.',
  ('uk', _remoteNotificationDeliveryUnavailable):
      'Доставку віддалених сповіщень не налаштовано в цій збірці.',
  (
    'de',
    _invalidLink,
  ): 'Dieser Link kann nicht sicher geöffnet werden. Kehren Sie zum Dashboard zurück und versuchen Sie es erneut.',
  (
    'it',
    _invalidLink,
  ): 'Questo link non può essere aperto in sicurezza. Torna alla dashboard e riprova.',
  (
    'pt-BR',
    _invalidLink,
  ): 'Não é possível abrir este link com segurança. Volte ao painel e tente novamente.',
  (
    'pt-PT',
    _invalidLink,
  ): 'Não é possível abrir esta ligação em segurança. Volte ao painel e tente novamente.',
  (
    'ur',
    _invalidLink,
  ): 'اس لنک کو محفوظ طریقے سے نہیں کھولا جا سکتا۔ ڈیش بورڈ پر واپس جائیں اور دوبارہ کوشش کریں۔',
  (
    'fa',
    _invalidLink,
  ): 'این پیوند را نمی‌توان با اطمینان باز کرد. به داشبورد برگردید و دوباره تلاش کنید.',
  (
    'hi',
    _invalidLink,
  ): 'इस लिंक को सुरक्षित रूप से नहीं खोला जा सकता। डैशबोर्ड पर लौटें और फिर कोशिश करें।',
  (
    'id',
    _invalidLink,
  ): 'Tautan ini tidak dapat dibuka dengan aman. Kembali ke dasbor dan coba lagi.',
  (
    'ms',
    _invalidLink,
  ): 'Pautan ini tidak dapat dibuka dengan selamat. Kembali ke papan pemuka dan cuba lagi.',
  ('ja', _invalidLink): 'このリンクは安全に開けません。ダッシュボードに戻って、もう一度お試しください。',
  ('ko', _invalidLink): '이 링크를 안전하게 열 수 없습니다. 대시보드로 돌아가 다시 시도하세요.',
  ('zh-Hans', _invalidLink): '无法安全打开此链接。请返回仪表板后重试。',
  ('zh-Hant', _invalidLink): '無法安全開啟此連結。請返回儀表板後再試一次。',
  (
    'ru',
    _invalidLink,
  ): 'Эту ссылку невозможно безопасно открыть. Вернитесь на панель и повторите попытку.',
  ('bn', _invalidLink):
      'এই লিংকটি নিরাপদভাবে খোলা যাচ্ছে না। ড্যাশবোর্ডে ফিরে আবার চেষ্টা করুন।',
  (
    'vi',
    _invalidLink,
  ): 'Không thể mở liên kết này một cách an toàn. Hãy quay lại bảng điều khiển và thử lại.',
  (
    'th',
    _invalidLink,
  ): 'ไม่สามารถเปิดลิงก์นี้ได้อย่างปลอดภัย โปรดกลับไปที่แดชบอร์ดแล้วลองอีกครั้ง',
  (
    'pl',
    _invalidLink,
  ): 'Nie można bezpiecznie otworzyć tego linku. Wróć do panelu i spróbuj ponownie.',
  (
    'nl',
    _invalidLink,
  ): 'Deze link kan niet veilig worden geopend. Ga terug naar het dashboard en probeer het opnieuw.',
  (
    'uk',
    _invalidLink,
  ): 'Це посилання неможливо безпечно відкрити. Поверніться на панель і спробуйте ще раз.',
};

const _invalidLink =
    'This link cannot be opened safely. Return to the dashboard and try again.';

const _legalMediaDisclosure =
    'A meal image is sent only when you choose analysis and the secure server gateway is configured. Apple or another platform speech service may process audio you initiate under its terms, but BIL’s backend and Gemini receive only the recognized transcript—not raw microphone audio. Device permissions can be withdrawn in system settings.';

const _coachVoicePrivacyDisclosure =
    'Your device or platform speech service may process microphone audio under its own terms. When you submit a Coach request, BIL sends Gemini only recognized text, never raw microphone audio.';

// Human-reviewed translations for the precise privacy boundary. These must not
// regress to the obsolete claim that voice is sent to BIL as raw audio.
const _privacyReviewedOverrides = <(String, String), String>{
  (
    'de',
    _legalMediaDisclosure,
  ): 'Ein Mahlzeitenbild wird nur gesendet, wenn Sie die Analyse auswählen und das sichere Server-Gateway konfiguriert ist. Apple oder ein anderer Plattform-Sprachdienst kann von Ihnen gestartetes Audio nach seinen Bedingungen verarbeiten; das BIL-Backend und Gemini erhalten jedoch nur das erkannte Transkript – kein rohes Mikrofonaudio. Geräteberechtigungen können in den Systemeinstellungen entzogen werden.',
  (
    'it',
    _legalMediaDisclosure,
  ): 'L’immagine di un pasto viene inviata solo quando scegli l’analisi e il gateway sicuro del server è configurato. Apple o un altro servizio vocale della piattaforma può elaborare l’audio che avvii secondo i propri termini, ma il backend di BIL e Gemini ricevono solo la trascrizione riconosciuta, non l’audio grezzo del microfono. Le autorizzazioni del dispositivo possono essere revocate nelle impostazioni di sistema.',
  (
    'pt-BR',
    _legalMediaDisclosure,
  ): 'Uma imagem de refeição só é enviada quando você escolhe a análise e o gateway seguro do servidor está configurado. A Apple ou outro serviço de fala da plataforma pode processar o áudio iniciado por você conforme seus termos, mas o backend do BIL e o Gemini recebem apenas a transcrição reconhecida, não o áudio bruto do microfone. As permissões do dispositivo podem ser revogadas nos ajustes do sistema.',
  (
    'pt-PT',
    _legalMediaDisclosure,
  ): 'Uma imagem de refeição só é enviada quando escolhe a análise e o gateway seguro do servidor está configurado. A Apple ou outro serviço de voz da plataforma pode processar o áudio iniciado por si segundo os respetivos termos, mas o backend do BIL e o Gemini recebem apenas a transcrição reconhecida, não o áudio bruto do microfone. As permissões do dispositivo podem ser revogadas nas definições do sistema.',
  (
    'ur',
    _legalMediaDisclosure,
  ): 'کھانے کی تصویر صرف اس وقت بھیجی جاتی ہے جب آپ تجزیہ منتخب کریں اور محفوظ سرور گیٹ وے ترتیب دیا گیا ہو۔ Apple یا پلیٹ فارم کی کوئی دوسری تقریر سروس آپ کی شروع کی ہوئی آڈیو کو اپنی شرائط کے تحت پراسیس کر سکتی ہے، لیکن BIL کا بیک اینڈ اور Gemini صرف شناخت شدہ متن وصول کرتے ہیں، خام مائیکروفون آڈیو نہیں۔ آلے کی اجازتیں سسٹم سیٹنگز میں واپس لی جا سکتی ہیں۔',
  (
    'fa',
    _legalMediaDisclosure,
  ): 'تصویر غذا فقط زمانی ارسال می‌شود که تحلیل را انتخاب کنید و درگاه امن سرور پیکربندی شده باشد. Apple یا سرویس گفتار دیگری در پلتفرم ممکن است صدایی را که شما آغاز می‌کنید طبق شرایط خود پردازش کند، اما سامانه پشتی BIL و Gemini فقط متن تشخیص‌داده‌شده را دریافت می‌کنند، نه صدای خام میکروفون. مجوزهای دستگاه را می‌توان در تنظیمات سیستم لغو کرد.',
  (
    'hi',
    _legalMediaDisclosure,
  ): 'भोजन की छवि केवल तब भेजी जाती है जब आप विश्लेषण चुनते हैं और सुरक्षित सर्वर गेटवे कॉन्फ़िगर होता है। Apple या कोई अन्य प्लेटफ़ॉर्म वाक् सेवा आपके द्वारा शुरू किए गए ऑडियो को अपनी शर्तों के तहत संसाधित कर सकती है, लेकिन BIL का बैकएंड और Gemini केवल पहचाना गया प्रतिलेख प्राप्त करते हैं, कच्चा माइक्रोफ़ोन ऑडियो नहीं। डिवाइस अनुमतियाँ सिस्टम सेटिंग में वापस ली जा सकती हैं।',
  (
    'id',
    _legalMediaDisclosure,
  ): 'Gambar makanan dikirim hanya saat Anda memilih analisis dan gateway server aman telah dikonfigurasi. Apple atau layanan ucapan platform lain dapat memproses audio yang Anda mulai sesuai ketentuannya, tetapi backend BIL dan Gemini hanya menerima transkrip yang dikenali, bukan audio mikrofon mentah. Izin perangkat dapat dicabut di pengaturan sistem.',
  (
    'ms',
    _legalMediaDisclosure,
  ): 'Imej hidangan dihantar hanya apabila anda memilih analisis dan gerbang pelayan selamat telah dikonfigurasikan. Apple atau perkhidmatan pertuturan platform lain boleh memproses audio yang anda mulakan mengikut terma mereka, tetapi bahagian belakang BIL dan Gemini hanya menerima transkrip yang dikenali, bukan audio mikrofon mentah. Kebenaran peranti boleh ditarik balik dalam tetapan sistem.',
  (
    'ja',
    _legalMediaDisclosure,
  ): '食事画像は、分析を選択し、安全なサーバーゲートウェイが構成されている場合にのみ送信されます。Apple またはその他のプラットフォーム音声サービスは、利用規約に従って開始した音声を処理する場合がありますが、BIL のバックエンドと Gemini が受け取るのは認識された文字起こしのみで、生のマイク音声ではありません。デバイスの権限はシステム設定で取り消せます。',
  (
    'ko',
    _legalMediaDisclosure,
  ): '식사 이미지는 사용자가 분석을 선택하고 보안 서버 게이트웨이가 구성된 경우에만 전송됩니다. Apple 또는 다른 플랫폼 음성 서비스는 사용자가 시작한 오디오를 해당 약관에 따라 처리할 수 있지만, BIL 백엔드와 Gemini는 인식된 텍스트만 수신하며 원본 마이크 오디오는 수신하지 않습니다. 기기 권한은 시스템 설정에서 철회할 수 있습니다.',
  (
    'zh-Hans',
    _legalMediaDisclosure,
  ): '只有当您选择分析且安全服务器网关已配置时，餐食图片才会发送。Apple 或其他平台语音服务可能会根据其条款处理您主动发起的音频，但 BIL 后端和 Gemini 只会收到识别后的文字稿，而不会收到原始麦克风音频。您可以在系统设置中撤销设备权限。',
  (
    'zh-Hant',
    _legalMediaDisclosure,
  ): '只有當您選擇分析且安全伺服器閘道已設定時，餐點圖片才會傳送。Apple 或其他平台語音服務可能會依其條款處理您主動發起的音訊，但 BIL 後端和 Gemini 只會收到辨識後的文字稿，而不會收到原始麥克風音訊。您可在系統設定中撤銷裝置權限。',
  (
    'ru',
    _legalMediaDisclosure,
  ): 'Изображение блюда отправляется только тогда, когда вы выбираете анализ и настроен защищённый серверный шлюз. Apple или другая речевая служба платформы может обрабатывать инициированное вами аудио по своим условиям, но сервер BIL и Gemini получают только распознанную расшифровку, а не исходный звук с микрофона. Разрешения устройства можно отозвать в системных настройках.',
  (
    'bn',
    _legalMediaDisclosure,
  ): 'আপনি বিশ্লেষণ বেছে নিলে এবং নিরাপদ সার্ভার গেটওয়ে কনফিগার করা থাকলেই খাবারের ছবি পাঠানো হয়। Apple বা অন্য কোনো প্ল্যাটফর্ম স্পিচ পরিষেবা তাদের শর্ত অনুযায়ী আপনার শুরু করা অডিও প্রক্রিয়া করতে পারে, তবে BIL-এর ব্যাকএন্ড ও Gemini শুধু শনাক্ত করা প্রতিলিপি পায়, কাঁচা মাইক্রোফোন অডিও নয়। সিস্টেম সেটিংসে ডিভাইসের অনুমতি প্রত্যাহার করা যায়।',
  (
    'vi',
    _legalMediaDisclosure,
  ): 'Hình ảnh bữa ăn chỉ được gửi khi bạn chọn phân tích và cổng máy chủ an toàn đã được cấu hình. Apple hoặc một dịch vụ nhận dạng giọng nói khác của nền tảng có thể xử lý âm thanh do bạn chủ động bắt đầu theo điều khoản của họ, nhưng hệ thống BIL và Gemini chỉ nhận bản chép lời đã nhận dạng, không nhận âm thanh thô từ micrô. Bạn có thể thu hồi quyền của thiết bị trong cài đặt hệ thống.',
  (
    'th',
    _legalMediaDisclosure,
  ): 'รูปภาพมื้ออาหารจะถูกส่งเฉพาะเมื่อคุณเลือกการวิเคราะห์และมีการกำหนดค่าเกตเวย์เซิร์ฟเวอร์ที่ปลอดภัยแล้ว Apple หรือบริการรู้จำเสียงอื่นของแพลตฟอร์มอาจประมวลผลเสียงที่คุณเป็นผู้เริ่มตามข้อกำหนดของบริการนั้น แต่ระบบเบื้องหลังของ BIL และ Gemini จะได้รับเฉพาะข้อความถอดเสียงที่รู้จำแล้ว ไม่ใช่เสียงดิบจากไมโครโฟน คุณสามารถเพิกถอนสิทธิ์ของอุปกรณ์ได้ในการตั้งค่าระบบ',
  (
    'pl',
    _legalMediaDisclosure,
  ): 'Zdjęcie posiłku jest wysyłane tylko wtedy, gdy wybierzesz analizę i skonfigurowano bezpieczną bramę serwera. Apple lub inna usługa rozpoznawania mowy platformy może przetwarzać zainicjowany przez Ciebie dźwięk zgodnie ze swoimi warunkami, ale zaplecze BIL i Gemini otrzymują wyłącznie rozpoznaną transkrypcję, a nie surowy dźwięk z mikrofonu. Uprawnienia urządzenia można wycofać w ustawieniach systemu.',
  (
    'nl',
    _legalMediaDisclosure,
  ): 'Een maaltijdafbeelding wordt alleen verzonden wanneer u analyse kiest en de beveiligde servergateway is geconfigureerd. Apple of een andere spraakdienst van het platform kan door u gestarte audio volgens de eigen voorwaarden verwerken, maar de backend van BIL en Gemini ontvangen alleen het herkende transcript, niet de onbewerkte microfoonaudio. Apparaatrechten kunnen in de systeeminstellingen worden ingetrokken.',
  (
    'uk',
    _legalMediaDisclosure,
  ): 'Зображення страви надсилається лише тоді, коли ви обираєте аналіз і налаштовано захищений серверний шлюз. Apple або інша мовна служба платформи може обробляти ініційоване вами аудіо за власними умовами, але сервер BIL і Gemini отримують лише розпізнану транскрипцію, а не необроблений звук із мікрофона. Дозволи пристрою можна відкликати в системних налаштуваннях.',
  (
    'de',
    _coachVoicePrivacyDisclosure,
  ): 'Der Sprachdienst Ihres Geräts oder Ihrer Plattform kann Mikrofon-Audio gemäß seinen eigenen Bedingungen verarbeiten. Wenn Sie eine Anfrage an den Coach senden, übermittelt BIL nur erkannten Text an Gemini, niemals rohes Mikrofon-Audio.',
  (
    'it',
    _coachVoicePrivacyDisclosure,
  ): 'Il servizio vocale del dispositivo o della piattaforma può elaborare l’audio del microfono secondo i propri termini. Quando invii una richiesta al Coach, BIL invia a Gemini solo il testo riconosciuto, mai l’audio grezzo del microfono.',
  (
    'pt-BR',
    _coachVoicePrivacyDisclosure,
  ): 'O serviço de fala do seu dispositivo ou plataforma pode processar o áudio do microfone conforme os próprios termos. Ao enviar uma solicitação ao Coach, o BIL envia ao Gemini apenas o texto reconhecido, nunca o áudio bruto do microfone.',
  (
    'pt-PT',
    _coachVoicePrivacyDisclosure,
  ): 'O serviço de voz do dispositivo ou da plataforma pode tratar o áudio do microfone segundo os respetivos termos. Ao submeter um pedido ao Coach, o BIL envia ao Gemini apenas o texto reconhecido, nunca o áudio bruto do microfone.',
  (
    'ur',
    _coachVoicePrivacyDisclosure,
  ): 'آپ کے آلے یا پلیٹ فارم کی تقریر سروس مائیکروفون آڈیو کو اپنی شرائط کے مطابق پراسیس کر سکتی ہے۔ Coach کی درخواست بھیجنے پر BIL Gemini کو صرف شناخت شدہ متن بھیجتا ہے، خام مائیکروفون آڈیو نہیں۔',
  (
    'fa',
    _coachVoicePrivacyDisclosure,
  ): 'سرویس گفتار دستگاه یا پلتفرم شما ممکن است صدای میکروفون را طبق شرایط خود پردازش کند. هنگام ارسال درخواست به Coach، BIL فقط متن تشخیص‌داده‌شده را برای Gemini می‌فرستد، نه صدای خام میکروفون را.',
  (
    'hi',
    _coachVoicePrivacyDisclosure,
  ): 'आपके डिवाइस या प्लेटफ़ॉर्म की वाक् सेवा अपनी शर्तों के अनुसार माइक्रोफ़ोन ऑडियो संसाधित कर सकती है। Coach अनुरोध भेजने पर BIL Gemini को केवल पहचाना गया पाठ भेजता है, कच्चा माइक्रोफ़ोन ऑडियो नहीं।',
  (
    'id',
    _coachVoicePrivacyDisclosure,
  ): 'Layanan ucapan di perangkat atau platform Anda dapat memproses audio mikrofon sesuai ketentuannya sendiri. Saat Anda mengirim permintaan Coach, BIL hanya mengirim teks yang dikenali ke Gemini, bukan audio mikrofon mentah.',
  (
    'ms',
    _coachVoicePrivacyDisclosure,
  ): 'Perkhidmatan pertuturan pada peranti atau platform anda boleh memproses audio mikrofon mengikut terma mereka sendiri. Apabila anda menghantar permintaan Coach, BIL hanya menghantar teks yang dikenal pasti kepada Gemini, bukan audio mikrofon mentah.',
  (
    'ja',
    _coachVoicePrivacyDisclosure,
  ): 'デバイスまたはプラットフォームの音声サービスは、独自の利用条件に従ってマイク音声を処理する場合があります。Coach へのリクエストを送信すると、BIL は認識されたテキストのみを Gemini に送信し、生のマイク音声は送信しません。',
  (
    'ko',
    _coachVoicePrivacyDisclosure,
  ): '기기 또는 플랫폼의 음성 서비스는 자체 약관에 따라 마이크 오디오를 처리할 수 있습니다. Coach 요청을 제출하면 BIL은 인식된 텍스트만 Gemini에 보내며 원본 마이크 오디오는 보내지 않습니다.',
  (
    'zh-Hans',
    _coachVoicePrivacyDisclosure,
  ): '您的设备或平台语音服务可能会根据其自身条款处理麦克风音频。提交 Coach 请求时，BIL 只会向 Gemini 发送识别后的文字，不会发送原始麦克风音频。',
  (
    'zh-Hant',
    _coachVoicePrivacyDisclosure,
  ): '您的裝置或平台語音服務可能會依其自身條款處理麥克風音訊。提交 Coach 請求時，BIL 只會將辨識後的文字傳送給 Gemini，不會傳送原始麥克風音訊。',
  (
    'ru',
    _coachVoicePrivacyDisclosure,
  ): 'Служба распознавания речи на устройстве или платформе может обрабатывать звук микрофона на своих условиях. При отправке запроса Coach BIL передает Gemini только распознанный текст, а не исходный звук микрофона.',
  (
    'bn',
    _coachVoicePrivacyDisclosure,
  ): 'আপনার ডিভাইস বা প্ল্যাটফর্মের স্পিচ পরিষেবা তাদের নিজস্ব শর্ত অনুযায়ী মাইক্রোফোনের অডিও প্রক্রিয়া করতে পারে। Coach অনুরোধ পাঠালে BIL Gemini-কে শুধু শনাক্ত করা লেখা পাঠায়, কাঁচা মাইক্রোফোন অডিও নয়।',
  (
    'vi',
    _coachVoicePrivacyDisclosure,
  ): 'Dịch vụ nhận dạng giọng nói trên thiết bị hoặc nền tảng của bạn có thể xử lý âm thanh micrô theo điều khoản riêng. Khi gửi yêu cầu cho Coach, BIL chỉ gửi văn bản đã nhận dạng đến Gemini, không gửi âm thanh micrô thô.',
  (
    'th',
    _coachVoicePrivacyDisclosure,
  ): 'บริการรู้จำเสียงของอุปกรณ์หรือแพลตฟอร์มอาจประมวลผลเสียงไมโครโฟนตามข้อกำหนดของตนเอง เมื่อส่งคำขอถึง Coach, BIL จะส่งให้ Gemini เฉพาะข้อความที่รู้จำได้ ไม่ส่งเสียงไมโครโฟนดิบ',
  (
    'pl',
    _coachVoicePrivacyDisclosure,
  ): 'Usługa rozpoznawania mowy na urządzeniu lub platformie może przetwarzać dźwięk z mikrofonu na własnych warunkach. Po wysłaniu prośby do Coach BIL przekazuje Gemini tylko rozpoznany tekst, nigdy surowy dźwięk z mikrofonu.',
  (
    'nl',
    _coachVoicePrivacyDisclosure,
  ): 'De spraakdienst van uw apparaat of platform kan microfoonaudio verwerken volgens de eigen voorwaarden. Wanneer u een Coach-verzoek verzendt, stuurt BIL alleen herkende tekst naar Gemini, nooit ruwe microfoonaudio.',
  (
    'uk',
    _coachVoicePrivacyDisclosure,
  ): 'Служба розпізнавання мовлення на вашому пристрої або платформі може обробляти звук мікрофона за власними умовами. Надсилаючи запит Coach, BIL передає Gemini лише розпізнаний текст, а не необроблений звук мікрофона.',
};

// Manual translations must preserve the same product tokens as the provider
// path; reviewed overrides are applied after automatic token restoration.
void _validateBrandOverrides() {
  for (final entry in {
    ..._reviewedOverrides,
    ..._privacyReviewedOverrides,
  }.entries) {
    for (final brand in ['BIL', 'AI Coach', 'Gemini']) {
      if (entry.key.$2.contains(brand) && !entry.value.contains(brand)) {
        throw StateError(
          'Override loses $brand: ${entry.key.$1}:${entry.key.$2}',
        );
      }
    }
  }
}

Future<void> main(List<String> args) async {
  _validateBrandOverrides();
  if (args.contains('--smart-plan-base') ||
      args.contains('--smart-plan-base-missing')) {
    final merge = args.contains('--smart-plan-base-missing');
    await _writeBaseCopy(
      sources: (await smartPlanCopySources()).difference(
        await _runtimeCopyBaseKeys(includeSmartPlan: merge),
      ),
      className: 'SmartPlanRuntimeCopy',
      outputPath: 'lib/app/localization/runtime_copy_smart_plan.dart',
      commandFlag: '--smart-plan-base',
      mergeExisting: merge,
    );
    return;
  }
  if (args.contains('--check-sources')) {
    final sources = <String>{
      ...await _runtimeCopyBaseKeys(),
      ...await _additionalSources(),
    };
    if (sources.isEmpty) {
      stderr.writeln('No runtime-copy sources were discovered.');
      exitCode = 1;
      return;
    }
    stdout.writeln('EXTENDED_RUNTIME_SOURCE_CHECK=PASS');
    stdout.writeln('SOURCES=${sources.length}');
    return;
  }
  if (args.contains('--core-pages-base')) {
    await _writeBaseCopy(
      sources: _corePageBaseSources,
      className: 'CorePagesRuntimeCopy',
      outputPath: 'lib/app/localization/runtime_copy_core_pages.dart',
      commandFlag: '--core-pages-base',
    );
    return;
  }
  if (args.contains('--coach-base')) {
    await _writeCoachBaseCopy(await _coachModernSources());
    return;
  }
  final mergeMissing = args.contains('--merge-missing');
  final only = args.where((value) => value != '--merge-missing').toSet();
  final targets = Map<String, String>.fromEntries(
    _targets.entries.where((entry) => only.isEmpty || only.contains(entry.key)),
  );
  if (targets.isEmpty) {
    stderr.writeln('No recognized locale tags: ${args.join(', ')}');
    exitCode = 64;
    return;
  }
  final sources = <String>{
    ...await _runtimeCopyBaseKeys(),
    ...await _additionalSources(),
  }.toList(growable: false);
  if (mergeMissing) {
    await _mergeMissingSources(sources);
    return;
  }
  final translatedByTag = <String, List<String>>{};
  final entries = targets.entries.toList(growable: false);
  for (var start = 0; start < entries.length; start += 4) {
    final group = entries.skip(start).take(4);
    final results = await Future.wait(
      group.map((entry) async {
        stdout.writeln('Translating ${entry.key} (${sources.length} entries)');
        return MapEntry(
          entry.key,
          await _translateCatalog(sources, entry.value),
        );
      }),
    );
    translatedByTag.addEntries(results);
  }
  if (only.isNotEmpty) {
    stderr.writeln(
      'Partial generation is intentionally not written. Run with no tags.',
    );
    return;
  }
  final output = StringBuffer()
    ..writeln('// GENERATED FILE. Regenerate with:')
    ..writeln(
      '// dart run tool/localization/generate_extended_runtime_copy.dart',
    )
    ..writeln('// Source keys are the canonical English RuntimeCopy keys.')
    ..writeln('abstract final class ExtendedRuntimeCopy {')
    ..writeln('  static const supported = <String>{');
  for (final tag in targets.keys) {
    output.writeln('    ${_dartString(tag)},');
  }
  output
    ..writeln('  };')
    ..writeln('  static const values = <String, Map<String, String>>{');
  for (var index = 0; index < sources.length; index += 1) {
    output.writeln('    ${_dartString(sources[index])}: {');
    for (final tag in targets.keys) {
      final translated =
          _privacyReviewedOverrides[(tag, sources[index])] ??
          _reviewedOverrides[(tag, sources[index])] ??
          translatedByTag[tag]![index];
      output.writeln('      ${_dartString(tag)}: ${_dartString(translated)},');
    }
    output.writeln('    },');
  }
  output
    ..writeln('  };')
    ..writeln('}');
  await File(
    'lib/app/localization/runtime_copy_extended.dart',
  ).writeAsString(output.toString());
}

const _corePageBaseSources = <String>{
  'Loading Today dashboard',
  'Complete your profile to calculate personalized targets.',
  'Complete profile',
  'No body trend data recorded yet.',
  'No nutrition data recorded yet.',
  'No trend data recorded yet.',
  'Meals',
  'Calories',
  'Steps',
  'Copy from',
  'Manual barcode · Premium',
  'Complete diary',
  'Review today’s entries, then complete the diary to preserve an authoritative snapshot.',
  'Save log',
  'Checking subscription',
  'Cholesterol',
  'AI Coach',
  'AI Coach settings',
  'Advertising privacy',
  'Delete account',
  'BIL Premium',
  'Good morning',
  'Good afternoon',
  'Good evening',
  'Global multilingual voice',
  'Close',
  'Serving unit',
  'Fiber',
  'Saturated fat',
  'Sodium',
  'I’m ready for your next useful decision.',
  'Vitamin A',
  'Coach controls',
  'Your BIL Coach',
  'Talk now',
  'BIL Coach',
  'FOR TODAY',
  'This feature needs access',
  'Access check unavailable',
  'You can continue using the app. View plans only if you wish to change your access.',
  'Your subscription was not classified as Free. Check your connection and retry; the rest of the app remains available.',
  'Continue',
  'Refresh access',
  'View plans',
  'Access is refreshing. Try the feature again.',
};

const _corePageReviewedOverrides = <(String, String), String>{
  ('ar', 'seconds'): 'ثانية',
  ('fr', 'seconds'): 'secondes',
  ('es', 'seconds'): 'segundos',
  ('tr', 'seconds'): 'saniye',
  ('ar', 'Cholesterol'): 'الكوليسترول',
  ('fr', 'Cholesterol'): 'Cholestérol',
  ('es', 'Cholesterol'): 'Colesterol',
  ('tr', 'Cholesterol'): 'Kolesterol',
  ('ar', 'Global multilingual voice'): 'صوت عالمي متعدد اللغات',
  ('fr', 'Global multilingual voice'): 'Voix mondiale multilingue',
  ('es', 'Global multilingual voice'): 'Voz global multilingüe',
  ('tr', 'Global multilingual voice'): 'Küresel çok dilli ses',
  ('ar', 'Saturated fat'): 'الدهون المشبعة',
  ('fr', 'Saturated fat'): 'Acides gras saturés',
  ('es', 'Saturated fat'): 'Grasas saturadas',
  ('tr', 'Saturated fat'): 'Doymuş yağ',
  ('ar', 'Vitamin A'): 'فيتامين أ',
  ('fr', 'Vitamin A'): 'Vitamine A',
  ('es', 'Vitamin A'): 'Vitamina A',
  ('tr', 'Vitamin A'): 'A vitamini',
  ('ar', 'This feature needs access'): 'هذه الميزة تحتاج إلى صلاحية',
  ('fr', 'This feature needs access'):
      'Cette fonctionnalité nécessite un accès',
  ('es', 'This feature needs access'): 'Esta función requiere acceso',
  ('tr', 'This feature needs access'): 'Bu özellik için erişim gerekiyor',
  ('ar', 'Access check unavailable'): 'تعذر التحقق من الصلاحية',
  ('fr', 'Access check unavailable'): 'Vérification de l’accès indisponible',
  ('es', 'Access check unavailable'): 'No se puede comprobar el acceso',
  ('tr', 'Access check unavailable'): 'Erişim kontrolü kullanılamıyor',
  (
    'ar',
    'You can continue using the app. View plans only if you wish to change your access.',
  ): 'يمكنك متابعة استخدام التطبيق. افتح الخطط فقط إن رغبت في تغيير صلاحية هذه الميزة.',
  (
    'fr',
    'You can continue using the app. View plans only if you wish to change your access.',
  ): 'Vous pouvez continuer à utiliser l’application. Consultez les offres uniquement si vous souhaitez modifier votre accès.',
  (
    'es',
    'You can continue using the app. View plans only if you wish to change your access.',
  ): 'Puedes seguir usando la aplicación. Consulta los planes solo si quieres cambiar tu acceso.',
  (
    'tr',
    'You can continue using the app. View plans only if you wish to change your access.',
  ): 'Uygulamayı kullanmaya devam edebilirsiniz. Erişiminizi değiştirmek isterseniz planları görüntüleyin.',
  (
    'ar',
    'Your subscription was not classified as Free. Check your connection and retry; the rest of the app remains available.',
  ): 'لم نصنف اشتراكك كمجاني. تحقق من الاتصال وأعد المحاولة؛ تظل بقية وظائف التطبيق متاحة.',
  (
    'fr',
    'Your subscription was not classified as Free. Check your connection and retry; the rest of the app remains available.',
  ): 'Votre abonnement n’a pas été identifié comme gratuit. Vérifiez votre connexion et réessayez ; le reste de l’application reste disponible.',
  (
    'es',
    'Your subscription was not classified as Free. Check your connection and retry; the rest of the app remains available.',
  ): 'No se pudo clasificar tu suscripción como gratuita. Comprueba tu conexión e inténtalo de nuevo; el resto de la aplicación seguirá disponible.',
  (
    'tr',
    'Your subscription was not classified as Free. Check your connection and retry; the rest of the app remains available.',
  ): 'Aboneliğiniz ücretsiz olarak sınıflandırılamadı. Bağlantınızı kontrol edip tekrar deneyin; uygulamanın geri kalanı kullanılabilir durumda.',
  ('ar', 'Continue'): 'متابعة',
  ('fr', 'Continue'): 'Continuer',
  ('es', 'Continue'): 'Continuar',
  ('tr', 'Continue'): 'Devam',
  ('ar', 'Refresh access'): 'تحديث الصلاحية',
  ('fr', 'Refresh access'): 'Actualiser l’accès',
  ('es', 'Refresh access'): 'Actualizar acceso',
  ('tr', 'Refresh access'): 'Erişimi yenile',
  ('ar', 'View plans'): 'عرض الخطط',
  ('fr', 'View plans'): 'Voir les offres',
  ('es', 'View plans'): 'Ver planes',
  ('tr', 'View plans'): 'Planları görüntüle',
  ('ar', 'Access is refreshing. Try the feature again.'):
      'جارٍ تحديث الصلاحية. أعد فتح الميزة.',
  ('fr', 'Access is refreshing. Try the feature again.'):
      'L’accès est en cours d’actualisation. Réessayez la fonctionnalité.',
  ('es', 'Access is refreshing. Try the feature again.'):
      'Se está actualizando el acceso. Vuelve a probar la función.',
  ('tr', 'Access is refreshing. Try the feature again.'):
      'Erişim yenileniyor. Özelliği yeniden deneyin.',
  ('ar', 'Good morning'): 'صباح الخير',
  ('fr', 'Good morning'): 'Bonjour',
  ('es', 'Good morning'): 'Buenos días',
  ('tr', 'Good morning'): 'Günaydın',
  ('ar', 'Good afternoon'): 'مساء الخير',
  ('fr', 'Good afternoon'): 'Bon après-midi',
  ('es', 'Good afternoon'): 'Buenas tardes',
  ('tr', 'Good afternoon'): 'İyi günler',
  ('ar', 'Close'): 'إغلاق',
  ('fr', 'Close'): 'Fermer',
  ('es', 'Close'): 'Cerrar',
  ('tr', 'Close'): 'Kapat',
  ('ar', 'Serving unit'): 'وحدة الحصة',
  ('fr', 'Serving unit'): 'Unité de portion',
  ('es', 'Serving unit'): 'Unidad de porción',
  ('tr', 'Serving unit'): 'Porsiyon birimi',
  ('ar', 'Fiber'): 'الألياف',
  ('fr', 'Fiber'): 'Fibres',
  ('es', 'Fiber'): 'Fibra',
  ('tr', 'Fiber'): 'Lif',
  ('ar', 'Sodium'): 'الصوديوم',
  ('fr', 'Sodium'): 'Sodium',
  ('es', 'Sodium'): 'Sodio',
  ('tr', 'Sodium'): 'Sodyum',
  ('ar', 'BIL Coach'): 'مدرب BIL',
  ('fr', 'BIL Coach'): 'Coach BIL',
  ('es', 'BIL Coach'): 'Coach BIL',
  ('tr', 'BIL Coach'): 'BIL Koçu',
  ('ar', 'Coach controls'): 'أدوات تحكم المدرب',
  ('fr', 'Coach controls'): 'Commandes du coach',
  ('es', 'Coach controls'): 'Controles del coach',
  ('tr', 'Coach controls'): 'Koç kontrolleri',
  ('ar', 'Complete diary'): 'إكمال اليوميات',
  ('fr', 'Complete diary'): 'Terminer le journal',
  ('es', 'Complete diary'): 'Completar el diario',
  ('ar', 'Complete profile'): 'إكمال الملف الشخصي',
  ('fr', 'Complete profile'): 'Compléter le profil',
  ('es', 'Complete profile'): 'Completar perfil',
  ('tr', 'Copy from'): 'Şuradan kopyala',
  ('ar', 'Loading Today dashboard'): 'جارٍ تحميل لوحة اليوم',
  ('fr', 'Loading Today dashboard'):
      'Chargement du tableau de bord Aujourd’hui',
  ('fr', 'Steps'): 'Pas',
  ('ar', 'Your BIL Coach'): 'مدرب BIL الخاص بك',
  ('fr', 'Your BIL Coach'): 'Votre coach BIL',
  ('es', 'Your BIL Coach'): 'Tu coach BIL',
  ('tr', 'Your BIL Coach'): 'BIL Koçunuz',
  (
    'fr',
    'Review today’s entries, then complete the diary to preserve an authoritative snapshot.',
  ): 'Passez en revue les entrées du jour, puis terminez le journal pour conserver un instantané de référence.',
  (
    'es',
    'Review today’s entries, then complete the diary to preserve an authoritative snapshot.',
  ): 'Revisa las entradas de hoy y completa el diario para conservar una instantánea fiable.',
  (
    'tr',
    'Review today’s entries, then complete the diary to preserve an authoritative snapshot.',
  ): 'Bugünün girişlerini gözden geçirip güvenilir bir kayıt oluşturmak için günlüğü tamamlayın.',
};

Future<void> _writeBaseCopy({
  required Set<String> sources,
  required String className,
  required String outputPath,
  required String commandFlag,
  bool mergeExisting = false,
}) async {
  final ordered = sources.toList(growable: false)..sort();
  if (mergeExisting && ordered.isEmpty) {
    stdout.writeln('NO_NEW_BASE_KEYS');
    return;
  }
  final translated = <String, List<String>>{};
  for (final entry in _coachBaseTargets.entries) {
    stdout.writeln(
      'Translating $className ${entry.key} (${ordered.length} entries)',
    );
    translated[entry.key] = await _translateCatalog(ordered, entry.value);
  }
  final output = StringBuffer()
    ..writeln('// GENERATED FILE. Regenerate with:')
    ..writeln(
      '// dart run tool/localization/generate_extended_runtime_copy.dart $commandFlag',
    )
    ..writeln('abstract final class $className {')
    ..writeln('  static const values = <String, Map<String, String>>{');
  for (var index = 0; index < ordered.length; index += 1) {
    output.writeln('    ${_dartString(ordered[index])}: {');
    output.writeln("      'en': ${_dartString(ordered[index])},");
    for (final tag in _coachBaseTargets.keys) {
      final value =
          _corePageReviewedOverrides[(tag, ordered[index])] ??
          translated[tag]![index];
      output.writeln('      ${_dartString(tag)}: ${_dartString(value)},');
    }
    output.writeln('    },');
  }
  output
    ..writeln('  };')
    ..writeln('}');
  final target = File(outputPath);
  if (mergeExisting) {
    final original = await target.readAsString();
    const marker = '  static const values = <String, Map<String, String>>{';
    final generated = output.toString();
    final entries = generated.substring(
      generated.indexOf(marker) + marker.length,
      generated.lastIndexOf('  };'),
    );
    final end = original.lastIndexOf('  };');
    if (end < 0) throw StateError('Existing base catalog shape changed');
    await target.writeAsString(
      original.substring(0, end) + entries + original.substring(end),
    );
  } else {
    await target.writeAsString(output.toString());
  }
}

Future<List<String>> _translateCatalog(
  List<String> sources,
  String target,
) async {
  final result = <String>[];
  for (var start = 0; start < sources.length; start += 24) {
    final chunk = sources.skip(start).take(24).toList(growable: false);
    final protected = chunk.map(_protectBrands).join('\n$_delimiter\n');
    List<String>? parts;
    for (var segmentAttempt = 1; segmentAttempt <= 3; segmentAttempt += 1) {
      final translated = await _requestWithRetry(protected, target);
      final candidate = translated
          .split(_delimiter)
          .map((value) => value.trim())
          .toList();
      if (candidate.length == chunk.length &&
          !candidate.any((value) => value.isEmpty)) {
        parts = candidate;
        break;
      }
      stderr.writeln(
        'Retrying segment $target/$start after mismatch '
        '${candidate.length}/${chunk.length} (attempt $segmentAttempt/3)',
      );
    }
    if (parts == null) {
      throw StateError('Segment mismatch for $target at $start after retries');
    }
    for (var index = 0; index < parts.length; index += 1) {
      result.add(_restoreProtectedBrands(chunk[index], parts[index]));
    }
    stdout.writeln('  $target ${result.length}/${sources.length}');
  }
  return result;
}

Future<String> _requestWithRetry(String text, String target) async {
  Object? lastError;
  for (var attempt = 1; attempt <= 4; attempt += 1) {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(
        Uri.parse('https://translate.google.com/translate_a/t?client=gtx'),
      );
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      request.write(
        Uri(
          queryParameters: {
            'client': 'gtx',
            'sl': 'en',
            'tl': target,
            'dt': 't',
            'q': text,
          },
        ).query,
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body) as List<dynamic>;
      if (decoded.every((value) => value is String)) {
        return decoded.cast<String>().join();
      }
      final segments = decoded.first as List<dynamic>;
      return segments
          .map((row) => (row as List<dynamic>).first.toString())
          .join();
    } catch (error) {
      lastError = error;
      if (attempt < 4) {
        await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
      }
    } finally {
      client.close(force: true);
    }
  }
  throw StateError('Translation failed for $target: $lastError');
}

String _protectBrands(String value) {
  var variableIndex = 0;
  return value
      .replaceAllMapped(
        RegExp(r'\{[^}]+\}'),
        (_) => 'ZXQPVAR${variableIndex++}X7ZXQP',
      )
      .replaceAll('AI Coach', _coachToken)
      .replaceAll('Gemini', _geminiToken)
      .replaceAll('Premium', _premiumToken)
      .replaceAll('BIL', _bilToken);
}

String _restoreBrands(String value) => value
    .replaceAll(_coachToken, 'AI Coach')
    .replaceAll(_geminiToken, 'Gemini')
    .replaceAll(_premiumToken, 'Premium')
    .replaceAll(_bilToken, 'BIL');

String _restoreProtectedBrands(String source, String translated) {
  var restored = _restoreBrands(translated).replaceAllMapped(
    RegExp(r'ZXQP[^\s]*9X7ZXQP'),
    (match) => match.group(0)!.contains('BIL') ? 'BIL' : 'AI Coach',
  );
  if (source.contains('AI Coach') && !restored.contains('AI Coach')) {
    restored = '$restored AI Coach';
  }
  if (source.contains('BIL') && !restored.contains('BIL')) {
    restored = '$restored BIL';
  }
  if (source.contains('Premium') && !restored.contains('Premium')) {
    restored = '$restored Premium';
  }
  if (source.contains('Gemini') && !restored.contains('Gemini')) {
    restored = '$restored Gemini';
  }
  final variables = RegExp(
    r'\{[^}]+\}',
  ).allMatches(source).map((match) => match.group(0)!).toList();
  for (var index = 0; index < variables.length; index += 1) {
    restored = restored.replaceAll('ZXQPVAR${index}X7ZXQP', variables[index]);
  }
  return restored;
}

String _dartString(String value) => jsonEncode(value).replaceAll(r'$', r'\$');

const _runtimeCopyBaseFiles = <String>[
  'lib/app/localization/runtime_copy_primary.dart',
  'lib/app/localization/runtime_copy_secondary.dart',
  'lib/app/localization/runtime_copy_workouts.dart',
  'lib/app/localization/runtime_copy_small_features_a.dart',
  'lib/app/localization/runtime_copy_small_features_b.dart',
  'lib/app/localization/runtime_copy_dashboard.dart',
  'lib/app/localization/runtime_copy_trial.dart',
  'lib/app/localization/runtime_copy_cuisines.dart',
  'lib/app/localization/runtime_copy_diets.dart',
  'lib/app/localization/runtime_copy_core_pages.dart',
  'lib/app/localization/runtime_copy_smart_plan.dart',
];

/// Reads the canonical five-locale catalogs directly instead of importing the
/// Flutter package. Keeping this generator a pure Dart command avoids running
/// unrelated Flutter/native build hooks during localization audits.
Future<Set<String>> _runtimeCopyBaseKeys({bool includeSmartPlan = true}) async {
  final values = <String>{};
  final singleQuotedKey = RegExp(
    r"^ {2,4}'((?:\\.|[^'])*)':\s*\{",
    multiLine: true,
  );
  final doubleQuotedKey = RegExp(
    r'^ {2,4}("(?:\\.|[^"])*"):\s*\{',
    multiLine: true,
  );
  for (final path in _runtimeCopyBaseFiles) {
    if (!includeSmartPlan && path.endsWith('runtime_copy_smart_plan.dart')) {
      continue;
    }
    final source = await File(path).readAsString();
    values.addAll(
      singleQuotedKey
          .allMatches(source)
          .map((match) => _unescapeDartSingle(match.group(1)!)),
    );
    values.addAll(
      doubleQuotedKey
          .allMatches(source)
          .map((match) => jsonDecode(match.group(1)!) as String),
    );
  }
  if (values.isEmpty) {
    throw StateError('No canonical RuntimeCopy keys were discovered.');
  }
  return values;
}

Future<Set<String>> _additionalSources() async {
  final app = await File(
    'lib/app/localization/app_localizations_base_catalog.dart',
  ).readAsString();
  final marker = 'const _appLocaleEn = {';
  final start = app.indexOf(marker);
  final end = app.indexOf('\n};', start);
  if (start < 0 || end < 0) throw StateError('English base catalog not found');
  final feature = await File(
    'lib/app/localization/feature_strings.dart',
  ).readAsString();
  final values = <String>{};
  final valuePattern = RegExp(r":\s*'((?:\\.|[^'])*)'");
  for (final match in valuePattern.allMatches(app.substring(start, end))) {
    values.add(_unescapeDartSingle(match.group(1)!));
  }
  final arabic = await File(
    'lib/app/localization/app_localizations_arabic_runtime.dart',
  ).readAsString();
  final arabicMarker = 'const _appLocaleArabicRuntime = {';
  final arabicStart = arabic.indexOf(arabicMarker);
  final arabicEnd = arabic.indexOf('\n};', arabicStart);
  if (arabicStart < 0 || arabicEnd < 0) {
    throw StateError('Arabic text catalog not found');
  }
  final keyPattern = RegExp(r"^\s*'((?:\\.|[^'])*)':", multiLine: true);
  for (final match in keyPattern.allMatches(
    arabic.substring(arabicStart, arabicEnd),
  )) {
    values.add(_unescapeDartSingle(match.group(1)!));
  }
  final englishPattern = RegExp(r"'en':\s*'((?:\\.|[^'])*)'");
  for (final match in englishPattern.allMatches(feature)) {
    values.add(_unescapeDartSingle(match.group(1)!));
  }
  values.addAll(
    await _authoredMapKeys(
      'lib/features/auth/auth_five_locale_copy.dart',
      'const _authAuthoredCopy',
    ),
  );
  values.add('Set calories and percentages totaling 100% to calculate grams.');
  values.addAll(await _onboardingEnglishValues());
  values.addAll(
    await _authoredMapKeys(
      'lib/features/intelligence_center/intelligence_service_locale_copy.dart',
      'const _serviceAuthored',
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/dashboard/dashboard_five_locale_copy.dart',
      'const _dashboardAuthoredCopy',
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/profile/profile_summary_locale_copy.dart',
      'const profileSummaryAuthoredCopy',
    ),
  );
  values.addAll(await _progressEnglishValues());
  values.addAll(await _fastingEnglishValues());
  values.addAll(await _notificationSettingsEnglishValues());
  values.addAll(await _nutritionPathwayEnglishValues());
  values.addAll(const {
    'Food names in connected health',
    'With your permission, BIL can export a meal name, calories, and macros to connected health. You can revoke access at any time.',
    'Sync food names and nutrition',
    'Food-name and nutrition sync is enabled',
    'Turn on to request connected-health nutrition access.',
    'Nutrition export is unavailable on this platform.',
    'This platform does not support BIL nutrition export. Your local meal records are unchanged.',
    'Distance',
    'Diastolic blood pressure',
    'Body fat',
    'Lean mass',
    'Heart-rate variability',
    'Respiratory rate',
    'Dietary energy',
    'Protein',
    'Carbohydrates',
    'Total fat',
    'Fiber',
    'Sugar',
    'Sodium',
    'Potassium',
  });
  values.addAll(
    await _englishMapKeys(
      'lib/features/connected_health/connected_health_copy.dart',
      "  'fr': {",
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/wellness/presentation/wellness_copy_catalog_a.dart',
      'const _wellnessSecondaryA',
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/wellness/presentation/wellness_copy_catalog_b.dart',
      'const _wellnessSecondaryB',
    ),
  );
  values.addAll(await _fallbackHelperEnglishValues());
  values.addAll(await _centralRuntimeLiteralSources());
  values.addAll(await _coachModernSources());
  values.addAll(await _dashboardIntelligenceEnglishValues());
  values.addAll(const {
    'Steps',
    'Choose a source',
    'Phone motion and health source',
    'Uses a source only after you authorize it on this device.',
    'Connected watch',
    'A connected watch source is available.',
    'No connected watch source is available.',
    'Add a device',
    'Open connected-health sources and permissions.',
    'Do not track steps',
    'Step goal',
    'Daily step goal',
    'Not set',
    'Cancel',
    'Save',
    'Retry',
    'Step settings could not be loaded.',
    'Could not save step settings. Try again.',
    'Enter a whole-number goal from 1000 to 100000.',
    'Loading step settings',
    'Checking connected sources…',
    'Connected sources could not be checked.',
    'Retry connected sources',
    'Nutrient goals',
    'Goal or nutrition evidence is unavailable',
    'Edit goal',
    'Nutrition goals',
    'Exercise settings',
    'Illustration only',
    'Review meals alongside sleep',
    'Open Daily Log to review meal timing alongside saved sleep. This does not establish causation.',
    'Diary sharing is not available yet. Your diary remains private.',
    'Customize the four supported meal names. Empty slots are hidden from the diary.',
  });
  values.addAll(await _communityConnectionsEnglishValues());
  values.addAll(await _communityMessagesEnglishValues());
  values.addAll(await _legalDocumentEnglishValues());
  values.addAll(await _trustSupportEnglishValues());
  values.addAll(await _helpCenterEnglishValues());
  values.addAll(await _accountDeletionEnglishValues());
  values.addAll(await _advertisingPrivacyEnglishValues());
  values.addAll(
    await _authoredMapKeys(
      'lib/features/settings/reference_preferences_macros.dart',
      'const _nutritionGoalCopy',
    ),
  );
  values.addAll(
    await _englishMapKeys(
      'lib/features/settings/sharing_privacy_settings_page.dart',
      "  'en': {",
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/settings/reference_goals_components.dart',
      'const _copy',
      indentation: 2,
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/exercise_calorie_controls/presentation/exercise_calorie_settings_page.dart',
      "  'en': _Copy(",
      endMarker: '\n  ),',
    ),
  );
  values.addAll(const {
    'Active',
    'Locked Pro feature',
    'Retry subscription check',
    'This is an independent Premium feature.',
    'Choose the nutrients you want to track as dashboard cards. This is an independent Premium feature.',
    'View Premium plans',
    'Add nutrient goal cards, Premium active',
    'Add nutrient goal cards, locked Premium feature',
    'Loading saved setting',
    'Choose what appears on Today. Your data stays saved and every card can be restored at any time.',
    'Choose the information that matters most to you',
    'Calorie focused',
    'Calories consumed, activity, and remaining energy.',
    'Macronutrients focused',
    'Carbs, protein, fat, and remaining calories.',
    'Heart and activity view',
    'Nutrition, activity, and connected health together.',
    'Low carb',
    'Macros, calories, quick logging, and evidence.',
    'Custom',
    'Choose each card below.',
    'Custom cards',
    'AI Coach',
    'Calories',
    'Macros',
    'Activity',
    'Quick log',
    'Discover',
    'Personal intelligence',
    'Daily intelligence',
    'Progress',
    'Connected health',
    'Body Twin',
    'Loading saved view',
    'Saved view could not be loaded.',
    'Saved setting could not be loaded. Tap to retry.',
    'Loading saved cards',
    'Cards could not be loaded. Tap to retry.',
    'Restore default view',
    'Done editing',
    'A private conversation with your health intelligence',
    'Goal, food, exercise, and remaining energy',
    'Protein and fat progress',
    'Steps and exercise status',
    'Food, water, and weight shortcuts',
    'Sleep, recipes, workouts, and community',
    'One Best Action, evidence, and Body Twin',
    'Explanations, confidence, and evidence',
    'Measured trends from your saved records',
    'Health sources and synchronization status',
    'Your explainable body model and its evidence',
    'Add nutrient goal cards',
    'Save cards',
    'Today preferences could not be saved. Please try again.',
    'Calorie goals by meal',
    'Set a separate calorie goal for each meal.',
    'No meal goal',
    'breakfast',
    'lunch',
    'dinner',
    'snack',
    'Clear',
    'Save',
    'Retry',
    'Enter 100 to 10000 kcal.',
    'Could not save changes.',
    'Macros by meal',
    'Show carbs, protein and fat by meal',
    'Grams',
    'Percent',
    'Exercise calorie settings could not be saved.',
  });
  values.addAll(
    await _englishMapKeys(
      'lib/features/analytics/nutrition_analytics_components.dart',
      "  'en': {",
      afterMarker: 'const _copy = <String, Map<String, String>>{',
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/app/router/bil_quick_add_locale_copy.dart',
      'const bilQuickAddAuthoredCopy',
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/intelligence_center/intelligence_ui_locale_copy.dart',
      'const _authored',
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/nutrition/presentation/nutrition_copy.dart',
      'const _copy',
      indentation: 4,
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/daily_log/presentation/daily_log_input_copy.dart',
      'const _dailyInputCopy',
    ),
  );
  values.addAll(await _bodyContextPageSources());
  values.addAll(
    await _allEnglishMapValues(
      'lib/features/nutrition/presentation/meals_recipes_foods_page.dart',
    ),
  );
  values.addAll(
    await _allEnglishMapValues(
      'lib/features/nutrition/presentation/meals_recipes_components.dart',
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/daily_log/daily_log_meal_search.dart',
      "  'en': {",
    ),
  );
  values.addAll(
    await _englishListValues(
      'lib/features/daily_log/daily_log_meal_search.dart',
      "  'en': [",
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/nutrition/presentation/meal_image_guide_page.dart',
      "  'en': {",
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/nutrition/presentation/meal_vision_ui_copy.dart',
      "    'en': MealVisionUiCopy({",
      endMarker: '\n    }),',
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/nutrition/presentation/meal_image_review_dialog.dart',
      "    'en': _VisionReviewCopy({",
      endMarker: '\n    }),',
    ),
  );
  values.addAll(const {
    'Previous day',
    'Today',
    'Next day',
    'Save log',
    'Copy from',
    'Manual barcode · Premium',
    'Complete diary',
    'Review today’s entries, then complete the diary to preserve an authoritative snapshot.',
  });
  values.addAll(await _releaseSurfaceEnglishValues());
  return values;
}

/// Mirrors the canonical source discovery used by
/// `generate_onboarding_runtime_copy.dart`. The old authored-map files were
/// removed when onboarding moved to one generated 25-locale runtime catalog.
Future<Set<String>> _onboardingEnglishValues() async {
  final page = await File(
    'lib/features/onboarding/onboarding_page.dart',
  ).readAsString();
  final scaffold = await File(
    'lib/features/onboarding/widgets/modern_onboarding_scaffold.dart',
  ).readAsString();
  final values = <String>{};
  values.addAll(
    RegExp(
      r"\bt\(\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ).allMatches(page).map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  values.addAll(
    RegExp(
      r"_copy\(context,\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ).allMatches(scaffold).map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  if (values.isEmpty) {
    throw StateError('No onboarding runtime-copy sources found.');
  }
  return values;
}

Future<Set<String>> _nutritionPathwayEnglishValues() async {
  final sources = await Future.wait(
    Directory('lib/features/nutrition_plans/domain/pathways')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .map((file) => file.readAsString()),
  );
  final source = sources.join('\n');
  final values = <String>{};
  for (final key in const ['enTitle', 'enSubtitle']) {
    final pattern = RegExp(
      '$key:\\s*'
      r"'((?:\\.|[^'])*)'",
      multiLine: true,
    );
    for (final match in pattern.allMatches(source)) {
      values.add(_unescapeDartSingle(match.group(1)!));
    }
  }
  for (final key in const ['enTags', 'enApproach', 'enTracking']) {
    final blocks = RegExp(
      '$key:\\s*\\[(.*?)\\]',
      multiLine: true,
      dotAll: true,
    );
    for (final block in blocks.allMatches(source)) {
      for (final match in RegExp(
        r"'((?:\\.|[^'])*)'",
      ).allMatches(block.group(1)!)) {
        values.add(_unescapeDartSingle(match.group(1)!));
      }
    }
  }
  return values;
}

Future<Set<String>> _coachModernSources() async {
  final values = <String>{};
  for (final path in const [
    'lib/features/commerce/presentation/premium_route_glass_gate.dart',
    'lib/features/intelligence_center/presentation/intelligence_center_page.dart',
    'lib/features/intelligence_center/presentation/intelligence_center_widgets.dart',
    'lib/features/intelligence_center/services/coach_daily_brief.dart',
    'lib/features/experiments/experiments_page.dart',
    'lib/features/life_context/decision_memory_page.dart',
  ]) {
    final source = await File(path).readAsString();
    values.addAll(
      RegExp(r"\b(?:tr|t|f)\(\s*'((?:\\.|[^'])*)'", multiLine: true)
          .allMatches(source)
          .map((match) => _unescapeDartSingle(match.group(1)!))
          .where((value) => !value.contains(r'$')),
    );
  }
  return values;
}

Future<void> _writeCoachBaseCopy(Set<String> sourceSet) async {
  final sources = sourceSet.toList(growable: false)..sort();
  final translated = <String, List<String>>{};
  for (final entry in _coachBaseTargets.entries) {
    stdout.writeln(
      'Translating modern Coach base copy ${entry.key} (${sources.length} entries)',
    );
    translated[entry.key] = await _translateCatalog(sources, entry.value);
  }
  final output = StringBuffer()
    ..writeln('// GENERATED FILE. Regenerate with:')
    ..writeln(
      '// dart run tool/localization/generate_extended_runtime_copy.dart --coach-base',
    )
    ..writeln('abstract final class CoachRuntimeCopy {')
    ..writeln('  static const values = <String, Map<String, String>>{');
  for (var index = 0; index < sources.length; index += 1) {
    output.writeln('    ${_dartString(sources[index])}: {');
    output.writeln("      'en': ${_dartString(sources[index])},");
    for (final tag in _coachBaseTargets.keys) {
      output.writeln(
        '      ${_dartString(tag)}: ${_dartString(translated[tag]![index])},',
      );
    }
    output.writeln('    },');
  }
  output
    ..writeln('  };')
    ..writeln('}');
  await File(
    'lib/app/localization/runtime_copy_coach.dart',
  ).writeAsString(output.toString());
}

/// English source strings passed through legacy five-locale helpers. These
/// helpers preserve their reviewed base-language copy while extended locales
/// resolve the same English source through [ExtendedRuntimeCopy].
Future<Set<String>> _fallbackHelperEnglishValues() async {
  final values = <String>{};
  values.addAll(
    await _authoredMapKeys(
      'lib/features/analytics/analytics_locale_copy.dart',
      'const _copy',
    ),
  );

  Future<String> read(String path) => File(path).readAsString();
  void addMatches(String source, RegExp pattern, {int group = 1}) {
    values.addAll(
      pattern
          .allMatches(source)
          .map((match) => _unescapeDartSingle(match.group(group)!)),
    );
  }

  addMatches(
    await read('lib/features/commerce/presentation/commerce_paywall.dart'),
    RegExp(
      r"_commerceLabel\(.*?\ben:\s*'((?:\\.|[^'])*)'",
      multiLine: true,
      dotAll: true,
    ),
  );
  addMatches(
    await read(
      'lib/features/wellness/presentation/professional_content_library_page.dart',
    ),
    RegExp(
      r"_localized\(\s*context,\s*'(?:\\.|[^'])*',\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ),
  );
  addMatches(
    await read(
      'lib/features/intelligence_center/presentation/ai_coach_settings_page.dart',
    ),
    RegExp(r"\bt\(\s*'((?:\\.|[^'])*)'\s*,", multiLine: true),
  );
  addMatches(
    await read(
      'lib/features/intelligence_center/services/intelligence_center_engine.dart',
    ),
    RegExp(r"\btr\(\s*'((?:\\.|[^'])*)'\s*,", multiLine: true),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/nutrition/presentation/barcode_runtime_copy.dart',
      "    'en': BarcodeRuntimeCopy(",
      endMarker: '\n    ),',
    ),
  );
  return values;
}

/// Keeps literal calls to the central localization APIs inside the generated
/// 25-locale catalog. Dynamic prose must use a named placeholder template.
Future<Set<String>> _centralRuntimeLiteralSources() async {
  final values = <String>{};
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'));
  final patterns = <RegExp>[
    RegExp(
      r"(?:strings\.text|RuntimeCopy\.resolve)\(\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ),
    RegExp(
      r"(?:analyticsText|wellnessCopy|connectedHealthText|communityText|nutritionText|intelligenceText|profileLocaleText|onboardingText|_bodyCanvasText|_trustText|_referenceText|_learnText)\(\s*context\s*,\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ),
    RegExp(
      r"(?:authFiveLocaleText|dashboardFiveLocaleText|_inputText)\(\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ),
  ];
  for (final file in files) {
    final source = await file.readAsString();
    for (final pattern in patterns) {
      values.addAll(
        pattern
            .allMatches(source)
            .map((match) => _unescapeDartSingle(match.group(1)!)),
      );
    }
  }
  values.addAll(const {
    'Recorded today: {value}',
    'Duration: {value}',
    'of {value} hours',
    '{count} recorded nights · {average} h average',
    '{minutes} min • {count} ingredients',
    '{minutes} minutes • guidance quantities',
    '{count} selected',
  });
  return values;
}

Future<Set<String>> _dashboardIntelligenceEnglishValues() async {
  final values = <String>{
    'Gender is not recorded',
    'Gender value is unsupported',
    'Age is not recorded',
    'Age value is invalid',
    'Height is not recorded',
    'Height value is invalid',
    'Current weight is not recorded',
    'Current weight is invalid',
    'Neck circumference is not recorded',
    'Neck circumference is invalid',
    'Waist circumference is not recorded',
    'Waist circumference is invalid',
    'Body fat estimate is invalid',
    'Protein below target',
    'Hydration opportunity',
    'Possible plateau',
    'Possible short-term water retention',
    'Build your baseline',
    'Add about {count} g protein',
    'Drink {count} ml gradually',
  };
  for (final path in const [
    'lib/engine/one_best_action_engine.dart',
    'lib/engine/what_changed_engine.dart',
  ]) {
    final source = await File(path).readAsString();
    values.addAll(
      RegExp(r"(?:title|reason|summary):\s*'((?:\\.|[^'])*)'", multiLine: true)
          .allMatches(source)
          .map((match) => _unescapeDartSingle(match.group(1)!))
          .where((value) => !value.contains(r'$')),
    );
  }
  return values;
}

Future<Set<String>> _releaseSurfaceEnglishValues() async {
  final values = <String>{};
  final weeklySource = await File(
    'lib/features/analytics/weekly_report_page.dart',
  ).readAsString();
  values.addAll(
    RegExp(r"'en':\s*'((?:\\.|[^'])*)'", multiLine: true)
        .allMatches(weeklySource)
        .map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/settings/reference_settings_copy.dart',
      'static const _copy',
      indentation: 6,
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/dashboard/widgets/dashboard_top_bar.dart',
      "  'en': {",
    ),
  );
  for (final path in const [
    'lib/features/dashboard/widgets/dashboard_reference_phone.dart',
    'lib/features/dashboard/widgets/dashboard_reference_phone_components.dart',
    'lib/features/dashboard/widgets/dashboard_reference_goal_components.dart',
  ]) {
    final dashboardPhoneSource = await File(path).readAsString();
    values.addAll(
      RegExp(
            r"_referenceText\(\s*context\s*,\s*'((?:\\.|[^'])*)'\s*,",
            multiLine: true,
          )
          .allMatches(dashboardPhoneSource)
          .map((match) => _unescapeDartSingle(match.group(1)!)),
    );
    values.addAll(
      RegExp(r"\btr\(\s*'((?:\\.|[^'])*)'\s*,", multiLine: true)
          .allMatches(dashboardPhoneSource)
          .map((match) => _unescapeDartSingle(match.group(1)!)),
    );
  }
  values.addAll(
    await _authoredMapKeys(
      'lib/features/dashboard/widgets/dashboard_reference_phone.dart',
      'const _referencePhoneCopy',
      indentation: 2,
    ),
  );
  values.addAll(
    await _authoredMapKeys(
      'lib/features/daily_log/daily_log_copy.dart',
      'const _dailyLogCopy',
      indentation: 2,
    ),
  );
  values.addAll(
    await _englishMapValues(
      'lib/features/daily_log/presentation/daily_log_meals_list.dart',
      "  'en': {",
    ),
  );
  for (final path in <String>[
    'lib/features/analytics/weekly_report_page.dart',
    'lib/features/analytics/weekly_report_body.dart',
    'lib/features/analytics/weekly_report_food.dart',
    'lib/features/analytics/weekly_report_components.dart',
  ]) {
    final source = await File(path).readAsString();
    values.addAll(
      RegExp(
        r"(?:localized|wellnessCopy)\(\s*'((?:\\.|[^'])*)'\s*,",
        multiLine: true,
      ).allMatches(source).map((match) => _unescapeDartSingle(match.group(1)!)),
    );
  }
  final recipeSource = await File(
    'lib/features/wellness/presentation/recipe_library_page.dart',
  ).readAsString();
  values.addAll(
    RegExp(
          r"wellnessCopy\(\s*context\s*,\s*'((?:\\.|[^'])*)'\s*,",
          multiLine: true,
        )
        .allMatches(recipeSource)
        .map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  values.addAll(const {
    'Choose report week',
    'Previous week',
    'Next week',
    'BIL INSIGHT',
    'Set a goal',
    '{visible} of {total} recipes',
    '{count} min',
    'Original · {language}',
    'Save recipe',
    'Remove saved recipe',
    'Free',
    'Premium',
    'Premium AI Coach',
    'BIL AI Boost',
    'Monthly',
    'Annual',
    'Free trial',
    'Restore purchases',
    'Manage subscription',
    'Loading price from the store…',
    'Price unavailable on this device',
    'The purchase was not completed. No access was granted.',
    'Choose whether BIL may show contextual ads.',
    'Complete profile',
    'Complete your profile to calculate personalized targets.',
    'No body trend data recorded yet.',
    'No nutrition data recorded yet.',
    'No trend data recorded yet.',
    'All cuisines',
    'Ingredients',
    'Method',
    'Per serving',
    'kcal',
    'Choose cuisine',
    'Global recipes',
    'Egyptian cuisine',
    'Levantine cuisine',
    'Palestinian cuisine',
    'Gulf cuisine',
    'Iraqi cuisine',
    'Maghrebi cuisine',
    'Algerian cuisine',
    'Moroccan cuisine',
    'Tunisian cuisine',
    'Spanish cuisine',
    'Mexican cuisine',
    'Central American cuisine',
    'Costa Rican cuisine',
    'Honduran cuisine',
    'South American cuisine',
    'Caribbean cuisine',
    'American cuisine',
    'Canadian cuisine',
    'British cuisine',
    'Irish cuisine',
    'Australian cuisine',
    'New Zealand cuisine',
    'French cuisine',
    'Québécois cuisine',
    'West African cuisine',
    'Turkish cuisine',
  });
  values.addAll(
    await _englishMapValues(
      'lib/features/commerce/presentation/bil_store_copy.dart',
      "    'en': {",
      endMarker: '\n    },',
    ),
  );
  values.addAll(const {
    'Display options',
    'Exercise sort order',
    'A to Z',
    'Z to A',
    'Create exercise',
    'Exercise name',
    'Category',
    'Could not save exercise. Review and retry.',
    'Delete exercise?',
    'This removes the custom exercise from My Exercises.',
    'Could not delete exercise.',
    'Could not save display options.',
    'Community profile',
    'Display name',
    'Bio',
    'Let people find me',
    'Members can find you and send a friend request.',
    'Save profile',
    'Community profile saved.',
    'Enter at least two characters.',
    'Could not load your community profile safely.',
    'Could not save your profile now. Try again.',
    'Your measurements and health logs stay private.',
    'Could not request account deletion. Try again.',
    'Community updates',
    'Community updates are unavailable',
    'BIL could not check your updates safely. Try again.',
    'Sign in required',
    'Sign in to check private community updates.',
    'No community updates',
    'Friend requests and unread messages will appear here.',
    'Find people',
    'Friend requests',
    'Unread messages',
    'Refresh',
    'Sign in',
  });
  return values;
}

Future<void> _mergeMissingSources(List<String> sources) async {
  final file = File('lib/app/localization/runtime_copy_extended.dart');
  final current = await file.readAsString();
  final existing = RegExp(r'^ {2,4}("(?:\\.|[^"])*"): \{$', multiLine: true)
      .allMatches(current)
      .map(
        (match) =>
            jsonDecode(match.group(1)!.replaceAll(r'\$', r'$')) as String,
      )
      .toSet();
  final missing = sources
      .where((source) => !existing.contains(source))
      .toList();
  if (missing.isEmpty) {
    stdout.writeln('Extended runtime copy already contains every source.');
    return;
  }
  stdout.writeln('Translating ${missing.length} missing release-surface keys.');
  final translatedByTag = <String, Map<String, String>>{};
  for (final entry in _targets.entries) {
    final unresolved = missing
        .where(
          (source) =>
              _privacyReviewedOverrides[(entry.key, source)] == null &&
              _reviewedOverrides[(entry.key, source)] == null,
        )
        .toList(growable: false);
    final translations = await _translateCatalog(unresolved, entry.value);
    translatedByTag[entry.key] = {
      for (var index = 0; index < unresolved.length; index += 1)
        unresolved[index]: translations[index],
    };
  }
  final addition = StringBuffer();
  for (var index = 0; index < missing.length; index += 1) {
    addition.writeln('    ${_dartString(missing[index])}: {');
    for (final tag in _targets.keys) {
      final translated =
          _privacyReviewedOverrides[(tag, missing[index])] ??
          _reviewedOverrides[(tag, missing[index])] ??
          translatedByTag[tag]![missing[index]]!;
      addition.writeln(
        '      ${_dartString(tag)}: ${_dartString(translated)},',
      );
    }
    addition.writeln('    },');
  }
  const marker = '  };\n}';
  final insertion = current.lastIndexOf(marker);
  if (insertion < 0) throw StateError('Extended catalog terminator not found');
  await file.writeAsString(
    current.replaceRange(insertion, insertion, addition.toString()),
  );
  stdout.writeln('Merged ${missing.length} keys into ${file.path}.');
}

Future<Set<String>> _bodyContextPageSources() async {
  return _englishMapValues(
    'lib/features/daily_log/daily_body_context_copy.dart',
    'dailyBodyContextEnglishCopy = <String, String>{',
    endMarker: '\n};',
  );
}

Future<Set<String>> _englishMapValues(
  String path,
  String marker, {
  String endMarker = '\n  },',
}) async {
  final source = await File(path).readAsString();
  final start = source.indexOf(marker);
  if (start < 0) return const <String>{};
  final end = source.indexOf(endMarker, start);
  if (end < 0) return const <String>{};
  return RegExp(r":\s*'((?:\\.|[^'])*)'", multiLine: true)
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _englishMapKeys(
  String path,
  String marker, {
  String? afterMarker,
}) async {
  final source = await File(path).readAsString();
  final offset = afterMarker == null ? 0 : source.indexOf(afterMarker);
  final start = source.indexOf(marker, offset < 0 ? 0 : offset);
  final end = source.indexOf('\n  },', start);
  if (start < 0 || end < 0) return const <String>{};
  return RegExp(r"^\s*'((?:\\.|[^'])*)':", multiLine: true)
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _allEnglishMapValues(String path) async {
  final source = await File(path).readAsString();
  final values = <String>{};
  var offset = 0;
  while (true) {
    final start = source.indexOf("'en': {", offset);
    if (start < 0) break;
    final end = source.indexOf('\n  },', start);
    if (end < 0) break;
    values.addAll(
      RegExp(r":\s*'((?:\\.|[^'])*)'", multiLine: true)
          .allMatches(source.substring(start, end))
          .map((match) => _unescapeDartSingle(match.group(1)!)),
    );
    offset = end + 4;
  }
  return values;
}

Future<Set<String>> _englishListValues(String path, String marker) async {
  final source = await File(path).readAsString();
  final start = source.indexOf(marker);
  if (start < 0) return const <String>{};
  final end = source.indexOf('\n  ],', start);
  if (end < 0) return const <String>{};
  return RegExp(r"'((?:\\.|[^'])*)'", multiLine: true)
      .allMatches(source.substring(start + marker.length, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _authoredMapKeys(
  String path,
  String marker, {
  int indentation = 2,
}) async {
  final source = await File(path).readAsString();
  final start = source.indexOf(marker);
  if (start < 0) throw StateError('Missing marker $marker in $path');
  final spaces = ' ' * indentation;
  return RegExp(
        '^$spaces'
        r"'((?:\\.|[^'])*)':",
        multiLine: true,
      )
      .allMatches(source.substring(start))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _progressEnglishValues() async {
  final source = await File(
    'lib/features/history/progress_page_copy.dart',
  ).readAsString();
  const marker = "  'en': {";
  final start = source.indexOf(marker);
  final end = source.indexOf('\n  },', start);
  if (start < 0 || end < 0) {
    throw StateError('Progress English copy block not found');
  }
  return RegExp(r":\s*'((?:\\.|[^'])*)'")
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _fastingEnglishValues() async {
  final source = await File(
    'lib/features/wellness/presentation/fasting_timer_page.dart',
  ).readAsString();
  return RegExp(r"tr\(\s*'((?:\\.|[^'])*)'\s*,", multiLine: true)
      .allMatches(source)
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _notificationSettingsEnglishValues() async {
  final values = <String>{};
  values.addAll(
    await _englishMapValues(
      'lib/features/notifications/presentation/notification_settings_copy.dart',
      "  'en': NotificationSettingsCopy(",
      endMarker: '\n  ),',
    ),
  );
  final source = await Future.wait(
    [
      'lib/features/notifications/presentation/notification_settings_page.dart',
      'lib/features/notifications/presentation/notification_settings_actions.dart',
      'lib/features/notifications/presentation/notification_settings_delivery_controls.dart',
    ].map((path) => File(path).readAsString()),
  ).then((parts) => parts.join('\n'));
  values.addAll(
    RegExp(
      r"_ui\(\s*'((?:\\.|[^'])*)'\s*,",
      multiLine: true,
    ).allMatches(source).map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  return values;
}

Future<Set<String>> _communityConnectionsEnglishValues() async {
  final source = await File(
    'lib/features/community/presentation/community_connections_copy.dart',
  ).readAsString();
  final marker = 'factory _ConnectionsCopy.extended';
  final start = source.indexOf(marker);
  final end = source.indexOf('\n  }', start);
  if (start < 0 || end < 0) {
    throw StateError('Community connections extended copy block not found');
  }
  return RegExp(r"t\(\s*'((?:\\.|[^'])*)'", multiLine: true)
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _communityMessagesEnglishValues() async {
  final source = await File(
    'lib/features/community/presentation/community_messages_copy.dart',
  ).readAsString();
  final marker = "    'en': {";
  final start = source.indexOf(marker);
  final end = source.indexOf('\n    },', start);
  if (start < 0 || end < 0) {
    throw StateError('Community messages English catalog not found');
  }
  return RegExp(r":\s*'((?:\\.|[^'])*)'", multiLine: true)
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _legalDocumentEnglishValues() async {
  final source = await File(
    'lib/features/settings/legal_document_page.dart',
  ).readAsString();
  final values = <String>{};
  for (final marker in const [
    'const _privacySections =',
    'const _termsSections =',
    'const _healthDisclaimerSections =',
  ]) {
    final start = source.indexOf(marker);
    final end = source.indexOf('\n];', start);
    if (start < 0 || end < 0) {
      throw StateError('Legal English block not found: $marker');
    }
    values.addAll(
      RegExp(r"'((?:\\.|[^'])*)'", multiLine: true)
          .allMatches(source.substring(start, end))
          .map((match) => _unescapeDartSingle(match.group(1)!)),
    );
  }
  const englishMarker = "  'en': _LegalPageCopy(";
  final start = source.indexOf(englishMarker);
  final end = source.indexOf("\n  'ar':", start);
  if (start < 0 || end < 0) {
    throw StateError('Legal English metadata not found');
  }
  values.addAll(
    RegExp(r"'((?:\\.|[^'])*)'", multiLine: true)
        .allMatches(source.substring(start, end))
        .map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  return values;
}

Future<Set<String>> _trustSupportEnglishValues() async {
  final source = await File(
    'lib/features/settings/trust_support_page.dart',
  ).readAsString();
  final marker = 'const _trustSecondary';
  final start = source.indexOf(marker);
  final end = source.indexOf('\n};', start);
  if (start < 0 || end < 0) {
    throw StateError('Trust support catalog not found');
  }
  return RegExp(r"^  '((?:\\.|[^'])*)':", multiLine: true)
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _helpCenterEnglishValues() async {
  final source = await File(
    'lib/features/settings/help_center_page.dart',
  ).readAsString();
  final values = <String>{};
  values.addAll(
    RegExp(
      r"'en':\s*'((?:\\.|[^'])*)'",
      multiLine: true,
    ).allMatches(source).map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  values.addAll(
    RegExp(
      r"\bt\(\s*'((?:\\.|[^'])*)'\s*,",
      multiLine: true,
    ).allMatches(source).map((match) => _unescapeDartSingle(match.group(1)!)),
  );
  if (values.isEmpty) throw StateError('Help center catalog not found');
  return values;
}

Future<Set<String>> _accountDeletionEnglishValues() async {
  final source = await File(
    'lib/features/settings/account_deletion_copy.dart',
  ).readAsString();
  final start = source.indexOf("    'en': {");
  final end = source.indexOf("\n    },\n    'ar': {", start);
  if (start < 0 || end < 0) {
    throw StateError('Account deletion English catalog not found');
  }
  return RegExp(r":\s*'((?:\\.|[^'])*)'", multiLine: true)
      .allMatches(source.substring(start, end))
      .map((match) => _unescapeDartSingle(match.group(1)!))
      .toSet();
}

Future<Set<String>> _advertisingPrivacyEnglishValues() async {
  final source = await Future.wait(
    [
      'lib/features/ads/advertising_privacy_page.dart',
      'lib/features/ads/advertising_privacy_page_copy.dart',
    ].map((path) => File(path).readAsString()),
  ).then((parts) => parts.join('\n'));
  final values = <String>{};

  void addEnglishBlock(
    String containerMarker,
    String englishMarker,
    String arabicMarker,
  ) {
    final container = source.indexOf(containerMarker);
    final start = container < 0 ? -1 : source.indexOf(englishMarker, container);
    final end = start < 0
        ? -1
        : source.indexOf(arabicMarker, start + englishMarker.length);
    if (container < 0 || start < 0 || end < 0) {
      throw StateError('Advertising copy block not found: $containerMarker');
    }
    final matches = RegExp(r"'((?:\\.|[^'])*)'", multiLine: true)
        .allMatches(source.substring(start, end))
        .map((match) => _unescapeDartSingle(match.group(1)!))
        .where((value) => value != 'en');
    values.addAll(matches);
  }

  addEnglishBlock('const _eligibilityCopy', "  'en': (", "\n  'ar':");
  addEnglishBlock(
    'const _eligibilityDetailCopy',
    "      'en': (",
    "\n      'ar':",
  );
  addEnglishBlock(
    'const _copy =',
    "  'en': _AdPrivacyCopy(",
    "\n  'ar': _AdPrivacyCopy(",
  );
  return values;
}

String _unescapeDartSingle(String value) => value
    .replaceAll(r"\'", "'")
    .replaceAll(r'\n', '\n')
    .replaceAllMapped(
      RegExp(r'\\u([0-9a-fA-F]{4})'),
      (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)),
    )
    .replaceAll(r'\\', r'\');
