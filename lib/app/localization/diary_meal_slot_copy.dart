import 'package:flutter/widgets.dart';

import 'bil_locale_policy.dart';

typedef DiaryMealSlotCopy = ({String title, String archive, String archived});

DiaryMealSlotCopy diaryMealSlotCopy(Locale locale) {
  final values = _copy[BilLocalePolicy.canonicalTag(locale)] ?? _copy['en']!;
  return (title: values.$1, archive: values.$2, archived: values.$3);
}

const _copy = {
  'ar': ('خانات الوجبات', 'أرشفة', 'الوجبات المؤرشفة'),
  'en': ('Meal slots', 'Archive', 'Archived meals'),
  'fr': ('Créneaux de repas', 'Archiver', 'Repas archivés'),
  'es': ('Espacios para comidas', 'Archivar', 'Comidas archivadas'),
  'tr': ('Öğün bölümleri', 'Arşivle', 'Arşivlenen öğünler'),
  'de': ('Mahlzeitenbereiche', 'Archivieren', 'Archivierte Mahlzeiten'),
  'it': ('Sezioni dei pasti', 'Archivia', 'Pasti archiviati'),
  'pt-BR': ('Seções de refeições', 'Arquivar', 'Refeições arquivadas'),
  'pt-PT': ('Secções de refeições', 'Arquivar', 'Refeições arquivadas'),
  'ur': ('کھانے کے خانے', 'محفوظات میں ڈالیں', 'محفوظ شدہ کھانے'),
  'fa': ('جایگاه‌های وعده غذایی', 'بایگانی', 'وعده‌های بایگانی‌شده'),
  'hi': ('भोजन के खंड', 'संग्रहित करें', 'संग्रहित भोजन'),
  'id': ('Bagian waktu makan', 'Arsipkan', 'Waktu makan yang diarsipkan'),
  'ms': ('Bahagian waktu makan', 'Arkibkan', 'Waktu makan yang diarkibkan'),
  'ja': ('食事の枠', 'アーカイブ', 'アーカイブ済みの食事'),
  'ko': ('식사 항목', '보관', '보관된 식사'),
  'zh-Hans': ('餐次', '归档', '已归档餐次'),
  'zh-Hant': ('餐次', '封存', '已封存餐次'),
  'ru': ('Разделы приёмов пищи', 'В архив', 'Приёмы пищи в архиве'),
  'bn': ('খাবারের বিভাগ', 'আর্কাইভ করুন', 'আর্কাইভ করা খাবার'),
  'vi': ('Mục bữa ăn', 'Lưu trữ', 'Bữa ăn đã lưu trữ'),
  'th': ('ช่องมื้ออาหาร', 'เก็บเข้าคลัง', 'มื้ออาหารที่เก็บเข้าคลัง'),
  'pl': ('Sekcje posiłków', 'Archiwizuj', 'Zarchiwizowane posiłki'),
  'nl': ('Maaltijdvakken', 'Archiveren', 'Gearchiveerde maaltijden'),
  'uk': ('Розділи прийомів їжі', 'Архівувати', 'Архівовані прийоми їжі'),
};
