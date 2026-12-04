import 'package:flutter/widgets.dart';

import 'bil_locale_policy.dart';

typedef DiaryRecordedWakeText = ({
  String title,
  String detail,
  String fallback,
});

abstract final class DiaryRecordedWakeCopy {
  static DiaryRecordedWakeText forLocale(Locale locale) {
    final (title, detail, fallback) =
        _rows[BilLocalePolicy.canonicalTag(locale)] ?? _rows['en']!;
    return (title: title, detail: detail, fallback: fallback);
  }

  static const _rows = <String, (String, String, String)>{
    'en': (
      'Start at recorded wake time',
      'Use a recorded wake time when available. Otherwise use your manual start time.',
      'Manual start time',
    ),
    'ar': (
      'البدء عند وقت الاستيقاظ المسجّل',
      'يبدأ اليوم عند وقت الاستيقاظ إذا كان مسجّلًا. وإلا يبدأ في الوقت الذي تحدده يدويًا.',
      'وقت البداية اليدوي',
    ),
    'fr': (
      'Commencer à l’heure de réveil enregistrée',
      'Utilisez l’heure de réveil enregistrée si elle est disponible. Sinon, utilisez l’heure choisie manuellement.',
      'Heure de début manuelle',
    ),
    'es': (
      'Empezar a la hora de despertar registrada',
      'Usa la hora de despertar registrada cuando esté disponible. De lo contrario, usa la hora elegida manualmente.',
      'Hora de inicio manual',
    ),
    'tr': (
      'Kaydedilen uyanma saatinde başla',
      'Varsa kaydedilen uyanma saatini kullan. Yoksa elle seçtiğin başlangıç saati kullanılır.',
      'Elle seçilen başlangıç saati',
    ),
    'de': (
      'Zur aufgezeichneten Aufwachzeit beginnen',
      'Wenn eine Aufwachzeit vorliegt, beginnt der Tag dann. Sonst gilt die manuell gewählte Startzeit.',
      'Manuelle Startzeit',
    ),
    'it': (
      'Inizia all’ora di risveglio registrata',
      'Usa l’ora di risveglio registrata se disponibile. Altrimenti vale l’orario scelto manualmente.',
      'Ora di inizio manuale',
    ),
    'pt-BR': (
      'Começar no horário de despertar registrado',
      'Use o horário de despertar registrado quando disponível. Caso contrário, use o horário escolhido manualmente.',
      'Horário de início manual',
    ),
    'pt-PT': (
      'Começar à hora de despertar registada',
      'Use a hora de despertar registada quando estiver disponível. Caso contrário, use a hora escolhida manualmente.',
      'Hora de início manual',
    ),
    'ur': (
      'درج شدہ جاگنے کے وقت سے آغاز',
      'جاگنے کا وقت درج ہو تو دن اسی وقت شروع ہوگا۔ ورنہ دستی طور پر منتخب وقت استعمال ہوگا۔',
      'دستی آغاز کا وقت',
    ),
    'fa': (
      'شروع در زمان بیداری ثبت‌شده',
      'اگر زمان بیداری ثبت شده باشد، روز در همان زمان شروع می‌شود. در غیر این صورت، زمان انتخاب‌شدهٔ دستی به کار می‌رود.',
      'زمان شروع دستی',
    ),
    'hi': (
      'दर्ज किए गए जागने के समय से शुरू करें',
      'जागने का दर्ज समय उपलब्ध होने पर उसका इस्तेमाल करें। नहीं तो, अपना चुना हुआ प्रारंभ समय इस्तेमाल करें।',
      'मैन्युअल प्रारंभ समय',
    ),
    'id': (
      'Mulai pada waktu bangun yang tercatat',
      'Gunakan waktu bangun yang tercatat jika tersedia. Jika tidak, gunakan waktu mulai yang dipilih secara manual.',
      'Waktu mulai manual',
    ),
    'ms': (
      'Mula pada waktu bangun yang direkodkan',
      'Gunakan waktu bangun yang direkodkan jika tersedia. Jika tiada, gunakan waktu mula pilihan anda.',
      'Waktu mula manual',
    ),
    'ja': (
      '記録された起床時刻から開始',
      '起床時刻の記録があればその時刻を使います。記録がなければ、手動で設定した開始時刻を使います。',
      '手動の開始時刻',
    ),
    'ko': (
      '기록된 기상 시간에 시작',
      '기록된 기상 시간이 있으면 사용합니다. 없으면 직접 설정한 시작 시간을 사용합니다.',
      '수동 시작 시간',
    ),
    'zh-Hans': ('从记录的起床时间开始', '有起床时间记录时使用该时间。没有记录时使用手动设置的开始时间。', '手动开始时间'),
    'zh-Hant': ('從記錄的起床時間開始', '有起床時間記錄時使用該時間。沒有記錄時使用手動設定的開始時間。', '手動開始時間'),
    'ru': (
      'Начинать в записанное время пробуждения',
      'Используйте записанное время пробуждения, если оно доступно. Иначе действует заданное вручную время.',
      'Время начала вручную',
    ),
    'bn': (
      'রেকর্ড করা ঘুম ভাঙার সময় শুরু করুন',
      'ঘুম ভাঙার সময় রেকর্ড করা থাকলে তা ব্যবহার করুন। না থাকলে নিজের বেছে নেওয়া শুরুর সময় ব্যবহার করুন।',
      'নিজে নির্ধারিত শুরুর সময়',
    ),
    'vi': (
      'Bắt đầu vào giờ thức dậy đã ghi',
      'Dùng giờ thức dậy đã ghi nếu có. Nếu không, dùng giờ bắt đầu bạn đã chọn.',
      'Giờ bắt đầu thủ công',
    ),
    'th': (
      'เริ่มตามเวลาตื่นที่บันทึกไว้',
      'ใช้เวลาตื่นที่บันทึกไว้เมื่อมีข้อมูล หากไม่มี ให้ใช้เวลาเริ่มที่คุณตั้งไว้เอง',
      'เวลาเริ่มที่ตั้งเอง',
    ),
    'pl': (
      'Zaczynaj o zapisanej porze przebudzenia',
      'Gdy pora przebudzenia jest zapisana, użyj jej. W przeciwnym razie użyj godziny ustawionej ręcznie.',
      'Ręczna godzina rozpoczęcia',
    ),
    'nl': (
      'Begin op het vastgelegde tijdstip van ontwaken',
      'Gebruik het vastgelegde tijdstip als dat beschikbaar is. Gebruik anders je handmatig ingestelde begintijd.',
      'Handmatig ingestelde begintijd',
    ),
    'uk': (
      'Починати в записаний час пробудження',
      'Використовуйте записаний час пробудження, якщо він доступний. Інакше діє заданий вручну час.',
      'Час початку вручну',
    ),
  };
}
