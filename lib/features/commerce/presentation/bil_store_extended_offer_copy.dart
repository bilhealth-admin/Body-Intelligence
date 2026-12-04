part of 'bil_store_copy.dart';

/// Store trial copy for the 20 extended locales. The five primary
/// locales live in [BilStoreCopy.catalogs]. `{price}` must remain untouched so the
/// device-store localized price can be inserted at render time.
const _extendedTrialCopy = <String, Map<String, String>>{
  'start_7_day_trial': {
    'de': '7-tägiges kostenloses Probeabo starten',
    'it': 'Inizia la prova gratuita di 7 giorni',
    'pt-br': 'Iniciar teste grátis de 7 dias',
    'pt-pt': 'Iniciar período experimental gratuito de 7 dias',
    'ur': '7 دن کی مفت آزمائش شروع کریں',
    'fa': 'دورهٔ آزمایشی رایگان ۷ روزه را شروع کنید',
    'hi': '7 दिन का मुफ़्त ट्रायल शुरू करें',
    'id': 'Mulai uji coba gratis 7 hari',
    'ms': 'Mulakan percubaan percuma 7 hari',
    'ja': '7日間の無料トライアルを開始',
    'ko': '7일 무료 체험 시작',
    'zh-hans': '开始 7 天免费试用',
    'zh-hant': '開始 7 天免費試用',
    'ru': 'Начать бесплатный пробный период на 7 дней',
    'bn': '৭ দিনের বিনামূল্যের ট্রায়াল শুরু করুন',
    'vi': 'Bắt đầu dùng thử miễn phí 7 ngày',
    'th': 'เริ่มทดลองใช้ฟรี 7 วัน',
    'pl': 'Rozpocznij bezpłatny 7-dniowy okres próbny',
    'nl': 'Start de gratis proefperiode van 7 dagen',
    'uk': 'Почати безкоштовний пробний період на 7 днів',
  },
  'trial_renews_monthly': {
    'de':
        'Danach {price} pro Monat. Verlängert sich automatisch bis zur Kündigung.',
    'it': 'Poi {price} al mese. Si rinnova automaticamente fino alla disdetta.',
    'pt-br':
        'Depois, {price} por mês. Renovação automática até o cancelamento.',
    'pt-pt':
        'Depois, {price} por mês. Renova automaticamente até ser cancelada.',
    'ur': 'پھر {price} فی ماہ۔ منسوخ کرنے تک خودکار تجدید ہوتی ہے۔',
    'fa': 'سپس {price} در ماه. تا زمان لغو به‌صورت خودکار تمدید می‌شود.',
    'hi': 'फिर {price} प्रति माह। रद्द करने तक अपने आप नवीनीकृत होता है।',
    'id': 'Lalu {price} per bulan. Diperpanjang otomatis hingga dibatalkan.',
    'ms':
        'Kemudian {price} sebulan. Diperbaharui secara automatik sehingga dibatalkan.',
    'ja': 'その後は月額{price}。キャンセルするまで自動更新されます。',
    'ko': '이후 월 {price}. 취소할 때까지 자동 갱신됩니다.',
    'zh-hans': '之后每月 {price}。自动续订，直至取消。',
    'zh-hant': '之後每月 {price}。自動續訂，直到取消。',
    'ru': 'Затем {price} в месяц. Автоматически продлевается до отмены.',
    'bn':
        'এরপর প্রতি মাসে {price}। বাতিল না করা পর্যন্ত স্বয়ংক্রিয়ভাবে নবায়ন হবে।',
    'vi': 'Sau đó {price} mỗi tháng. Tự động gia hạn cho đến khi hủy.',
    'th': 'จากนั้น {price} ต่อเดือน ต่ออายุอัตโนมัติจนกว่าจะยกเลิก',
    'pl':
        'Następnie {price} miesięcznie. Odnawia się automatycznie do anulowania.',
    'nl': 'Daarna {price} per maand. Wordt automatisch verlengd tot opzegging.',
    'uk': 'Потім {price} на місяць. Автоматично поновлюється до скасування.',
  },
  'trial_renews_annually': {
    'de':
        'Danach {price} pro Jahr. Verlängert sich automatisch bis zur Kündigung.',
    'it':
        "Poi {price} all'anno. Si rinnova automaticamente fino alla disdetta.",
    'pt-br':
        'Depois, {price} por ano. Renovação automática até o cancelamento.',
    'pt-pt':
        'Depois, {price} por ano. Renova automaticamente até ser cancelada.',
    'ur': 'پھر {price} فی سال۔ منسوخ کرنے تک خودکار تجدید ہوتی ہے۔',
    'fa': 'سپس {price} در سال. تا زمان لغو به‌صورت خودکار تمدید می‌شود.',
    'hi': 'फिर {price} प्रति वर्ष। रद्द करने तक अपने आप नवीनीकृत होता है।',
    'id': 'Lalu {price} per tahun. Diperpanjang otomatis hingga dibatalkan.',
    'ms':
        'Kemudian {price} setahun. Diperbaharui secara automatik sehingga dibatalkan.',
    'ja': 'その後は年額{price}。キャンセルするまで自動更新されます。',
    'ko': '이후 연 {price}. 취소할 때까지 자동 갱신됩니다.',
    'zh-hans': '之后每年 {price}。自动续订，直至取消。',
    'zh-hant': '之後每年 {price}。自動續訂，直到取消。',
    'ru': 'Затем {price} в год. Автоматически продлевается до отмены.',
    'bn':
        'এরপর প্রতি বছরে {price}। বাতিল না করা পর্যন্ত স্বয়ংক্রিয়ভাবে নবায়ন হবে।',
    'vi': 'Sau đó {price} mỗi năm. Tự động gia hạn cho đến khi hủy.',
    'th': 'จากนั้น {price} ต่อปี ต่ออายุอัตโนมัติจนกว่าจะยกเลิก',
    'pl': 'Następnie {price} rocznie. Odnawia się automatycznie do anulowania.',
    'nl': 'Daarna {price} per jaar. Wordt automatisch verlengd tot opzegging.',
    'uk': 'Потім {price} на рік. Автоматично поновлюється до скасування.',
  },
};

const _catalogChangedCopy = <String, String>{
  'de':
      'Das Angebot hat sich geändert oder ist nicht verfügbar. Prüfe die aktualisierten Tarife vor einem neuen Versuch. Es wurde kein Kauf gestartet.',
  'it':
      'L’offerta è cambiata o non è disponibile. Controlla i piani aggiornati prima di riprovare. Nessun acquisto è stato avviato.',
  'pt-br':
      'A oferta mudou ou está indisponível. Confira os planos atualizados antes de tentar novamente. Nenhuma compra foi iniciada.',
  'pt-pt':
      'A oferta mudou ou está indisponível. Verifique os planos atualizados antes de tentar novamente. Nenhuma compra foi iniciada.',
  'ur':
      'اسٹور کی پیشکش بدل گئی ہے یا دستیاب نہیں۔ دوبارہ کوشش سے پہلے تازہ منصوبے دیکھیں۔ کوئی خریداری شروع نہیں ہوئی۔',
  'fa':
      'پیشنهاد فروشگاه تغییر کرده یا در دسترس نیست. پیش از تلاش دوباره طرح‌های به‌روز را بررسی کنید. هیچ خریدی آغاز نشد.',
  'hi':
      'स्टोर का ऑफ़र बदल गया है या उपलब्ध नहीं है। फिर कोशिश करने से पहले अपडेट किए गए प्लान देखें। कोई खरीद शुरू नहीं हुई।',
  'id':
      'Penawaran berubah atau tidak tersedia. Periksa paket terbaru sebelum mencoba lagi. Tidak ada pembelian yang dimulai.',
  'ms':
      'Tawaran berubah atau tidak tersedia. Semak pelan terkini sebelum mencuba lagi. Tiada pembelian dimulakan.',
  'ja': 'ストアのオファーが変更されたか、利用できなくなりました。再試行する前に更新されたプランをご確認ください。購入は開始されていません。',
  'ko':
      '스토어 혜택이 변경되었거나 이용할 수 없습니다. 다시 시도하기 전에 업데이트된 요금제를 확인하세요. 구매는 시작되지 않았습니다.',
  'zh-hans': '商店优惠已更改或不可用。请先查看更新后的方案再重试。尚未发起购买。',
  'zh-hant': '商店優惠已變更或無法使用。請先查看更新後的方案再重試。尚未開始購買。',
  'ru':
      'Предложение изменилось или недоступно. Проверьте обновлённые планы перед повторной попыткой. Покупка не начата.',
  'bn':
      'স্টোরের অফার বদলেছে বা উপলব্ধ নেই। আবার চেষ্টা করার আগে আপডেট করা প্ল্যান দেখুন। কোনো কেনাকাটা শুরু হয়নি।',
  'vi':
      'Ưu đãi đã thay đổi hoặc không còn khả dụng. Hãy xem các gói đã cập nhật trước khi thử lại. Chưa bắt đầu giao dịch mua nào.',
  'th':
      'ข้อเสนอเปลี่ยนแปลงหรือไม่พร้อมใช้งาน โปรดตรวจสอบแผนที่อัปเดตก่อนลองอีกครั้ง ยังไม่ได้เริ่มการซื้อ',
  'pl':
      'Oferta uległa zmianie lub jest niedostępna. Sprawdź zaktualizowane plany przed ponowną próbą. Zakup nie został rozpoczęty.',
  'nl':
      'De aanbieding is gewijzigd of niet beschikbaar. Bekijk de bijgewerkte abonnementen voordat je opnieuw probeert. Er is geen aankoop gestart.',
  'uk':
      'Пропозиція змінилася або недоступна. Перегляньте оновлені плани перед повторною спробою. Купівлю не розпочато.',
};
