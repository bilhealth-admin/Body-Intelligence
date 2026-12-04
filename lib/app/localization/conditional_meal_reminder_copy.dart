import 'bil_locale_policy.dart';

enum ConditionalMealReminderText {
  title,
  onlyWhenMissing,
  permissionRequired,
  saveFailed,
  readFailed;

  String resolve(String localeTag) {
    final tag = BilLocalePolicy.canonicalSupportedTag(localeTag);
    return (_copy[tag] ?? _copy['en']!)[index];
  }

  static const _copy = <String, List<String>>{
    'en': [
      'Meal reminders',
      'Remind me only if I have not logged the meal.',
      'Allow notifications in phone settings to receive meal reminders.',
      'Could not save meal reminder. Please try again.',
      'Could not read meal reminders.',
    ],
    'ar': [
      'تذكيرات الوجبات',
      'ذكّرني فقط إذا لم أسجّل الوجبة.',
      'اسمح بالإشعارات من إعدادات الهاتف لتصلك تذكيرات الوجبات.',
      'تعذّر حفظ تذكير الوجبة. حاول مرة أخرى.',
      'تعذّرت قراءة تذكيرات الوجبات.',
    ],
    'fr': [
      'Rappels de repas',
      'Me rappeler seulement si je n’ai pas enregistré le repas.',
      'Autorisez les notifications dans les réglages du téléphone pour recevoir les rappels de repas.',
      'Impossible d’enregistrer le rappel de repas. Réessayez.',
      'Impossible de lire les rappels de repas.',
    ],
    'es': [
      'Recordatorios de comidas',
      'Recordarme solo si no he registrado la comida.',
      'Permite las notificaciones en los ajustes del teléfono para recibir recordatorios de comidas.',
      'No se pudo guardar el recordatorio de la comida. Inténtalo de nuevo.',
      'No se pudieron leer los recordatorios de comidas.',
    ],
    'tr': [
      'Öğün hatırlatıcıları',
      'Yalnızca öğünü kaydetmediğimde hatırlat.',
      'Öğün hatırlatıcılarını almak için telefon ayarlarından bildirimlere izin verin.',
      'Öğün hatırlatıcısı kaydedilemedi. Tekrar deneyin.',
      'Öğün hatırlatıcıları okunamadı.',
    ],
    'de': [
      'Mahlzeitenerinnerungen',
      'Nur erinnern, wenn ich die Mahlzeit noch nicht eingetragen habe.',
      'Erlaube Benachrichtigungen in den Telefoneinstellungen, um Mahlzeitenerinnerungen zu erhalten.',
      'Die Mahlzeitenerinnerung konnte nicht gespeichert werden. Versuche es erneut.',
      'Die Mahlzeitenerinnerungen konnten nicht gelesen werden.',
    ],
    'it': [
      'Promemoria dei pasti',
      'Ricordamelo solo se non ho registrato il pasto.',
      'Consenti le notifiche nelle impostazioni del telefono per ricevere i promemoria dei pasti.',
      'Impossibile salvare il promemoria del pasto. Riprova.',
      'Impossibile leggere i promemoria dei pasti.',
    ],
    'pt-BR': [
      'Lembretes de refeições',
      'Lembre-me apenas se eu não tiver registrado a refeição.',
      'Permita notificações nas configurações do celular para receber lembretes de refeições.',
      'Não foi possível salvar o lembrete da refeição. Tente novamente.',
      'Não foi possível ler os lembretes de refeições.',
    ],
    'pt-PT': [
      'Lembretes de refeições',
      'Lembra-me apenas se não tiver registado a refeição.',
      'Permite notificações nas definições do telemóvel para receber lembretes de refeições.',
      'Não foi possível guardar o lembrete da refeição. Tenta novamente.',
      'Não foi possível ler os lembretes de refeições.',
    ],
    'ur': [
      'کھانے کی یاد دہانیاں',
      'صرف اس وقت یاد دلائیں جب میں نے کھانا درج نہ کیا ہو۔',
      'کھانے کی یاد دہانیوں کے لیے فون کی ترتیبات میں اطلاعات کی اجازت دیں۔',
      'کھانے کی یاد دہانی محفوظ نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
      'کھانے کی یاد دہانیاں پڑھی نہیں جا سکیں۔',
    ],
    'fa': [
      'یادآوری وعده‌ها',
      'فقط اگر وعده را ثبت نکرده‌ام به من یادآوری کن.',
      'برای دریافت یادآوری وعده‌ها، اعلان‌ها را در تنظیمات گوشی مجاز کنید.',
      'ذخیرهٔ یادآوری وعده ممکن نشد. دوباره تلاش کنید.',
      'خواندن یادآوری وعده‌ها ممکن نشد.',
    ],
    'hi': [
      'भोजन के रिमाइंडर',
      'मुझे तभी याद दिलाएँ जब मैंने भोजन दर्ज न किया हो।',
      'भोजन के रिमाइंडर पाने के लिए फ़ोन की सेटिंग में नोटिफ़िकेशन की अनुमति दें।',
      'भोजन का रिमाइंडर सेव नहीं हो सका। फिर से कोशिश करें।',
      'भोजन के रिमाइंडर पढ़े नहीं जा सके।',
    ],
    'id': [
      'Pengingat makan',
      'Ingatkan saya hanya jika saya belum mencatat makanan.',
      'Izinkan notifikasi di pengaturan ponsel agar pengingat makan dapat diterima.',
      'Pengingat makan tidak dapat disimpan. Coba lagi.',
      'Pengingat makan tidak dapat dibaca.',
    ],
    'ms': [
      'Peringatan waktu makan',
      'Ingatkan saya hanya jika saya belum merekodkan hidangan.',
      'Benarkan pemberitahuan dalam tetapan telefon untuk menerima peringatan waktu makan.',
      'Peringatan waktu makan tidak dapat disimpan. Cuba lagi.',
      'Peringatan waktu makan tidak dapat dibaca.',
    ],
    'ja': [
      '食事のリマインダー',
      '食事を記録していない場合だけ通知する。',
      '食事のリマインダーを受け取るには、端末の設定で通知を許可してください。',
      '食事のリマインダーを保存できませんでした。もう一度お試しください。',
      '食事のリマインダーを読み込めませんでした。',
    ],
    'ko': [
      '식사 알림',
      '식사를 기록하지 않았을 때만 알려 주세요.',
      '식사 알림을 받으려면 휴대전화 설정에서 알림을 허용하세요.',
      '식사 알림을 저장할 수 없습니다. 다시 시도하세요.',
      '식사 알림을 불러올 수 없습니다.',
    ],
    'zh-Hans': [
      '用餐提醒',
      '仅在未记录该餐时提醒我。',
      '请在手机设置中允许通知，以接收用餐提醒。',
      '无法保存用餐提醒。请重试。',
      '无法读取用餐提醒。',
    ],
    'zh-Hant': [
      '用餐提醒',
      '僅在尚未記錄這一餐時提醒我。',
      '請在手機設定中允許通知，以接收用餐提醒。',
      '無法儲存用餐提醒。請再試一次。',
      '無法讀取用餐提醒。',
    ],
    'ru': [
      'Напоминания о приёмах пищи',
      'Напоминать только если я не записал этот приём пищи.',
      'Разрешите уведомления в настройках телефона, чтобы получать напоминания о приёмах пищи.',
      'Не удалось сохранить напоминание о приёме пищи. Попробуйте ещё раз.',
      'Не удалось прочитать напоминания о приёмах пищи.',
    ],
    'bn': [
      'খাবারের রিমাইন্ডার',
      'খাবারটি লগ না করলেই শুধু আমাকে মনে করিয়ে দিন।',
      'খাবারের রিমাইন্ডার পেতে ফোনের সেটিংসে বিজ্ঞপ্তির অনুমতি দিন।',
      'খাবারের রিমাইন্ডার সেভ করা যায়নি। আবার চেষ্টা করুন।',
      'খাবারের রিমাইন্ডার পড়া যায়নি।',
    ],
    'vi': [
      'Nhắc ghi bữa ăn',
      'Chỉ nhắc tôi khi tôi chưa ghi lại bữa ăn.',
      'Cho phép thông báo trong cài đặt điện thoại để nhận lời nhắc về bữa ăn.',
      'Không thể lưu lời nhắc về bữa ăn. Vui lòng thử lại.',
      'Không thể đọc lời nhắc về bữa ăn.',
    ],
    'th': [
      'การเตือนเรื่องมื้ออาหาร',
      'เตือนฉันเฉพาะเมื่อยังไม่ได้บันทึกมื้ออาหาร',
      'อนุญาตการแจ้งเตือนในการตั้งค่าโทรศัพท์เพื่อรับการเตือนเรื่องมื้ออาหาร',
      'บันทึกการเตือนเรื่องมื้ออาหารไม่ได้ โปรดลองอีกครั้ง',
      'อ่านการเตือนเรื่องมื้ออาหารไม่ได้',
    ],
    'pl': [
      'Przypomnienia o posiłkach',
      'Przypomnij mi tylko, jeśli posiłek nie został zapisany.',
      'Zezwól na powiadomienia w ustawieniach telefonu, aby otrzymywać przypomnienia o posiłkach.',
      'Nie udało się zapisać przypomnienia o posiłku. Spróbuj ponownie.',
      'Nie udało się odczytać przypomnień o posiłkach.',
    ],
    'nl': [
      'Maaltijdherinneringen',
      'Herinner me alleen als ik de maaltijd niet heb geregistreerd.',
      'Sta meldingen toe in de telefooninstellingen om maaltijdherinneringen te ontvangen.',
      'De maaltijdherinnering kon niet worden opgeslagen. Probeer het opnieuw.',
      'De maaltijdherinneringen konden niet worden gelezen.',
    ],
    'uk': [
      'Нагадування про прийоми їжі',
      'Нагадувати, лише якщо я ще не записав цей прийом їжі.',
      'Дозвольте сповіщення в налаштуваннях телефона, щоб отримувати нагадування про прийоми їжі.',
      'Не вдалося зберегти нагадування про прийом їжі. Спробуйте ще раз.',
      'Не вдалося прочитати нагадування про прийоми їжі.',
    ],
  };
}
