import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../nutrition/services/nutrition_picker_search_models.dart';

typedef DiaryFoodSearchStatus = ({
  List<NutritionPickerSearchRow> rows,
  bool incomplete,
});

/// Each subscription belongs to one query. Retain its last usable rows if
/// enrichment fails, including when an error arrives before the next frame.
Stream<DiaryFoodSearchStatus> diaryFoodSearchStatuses(
  Stream<NutritionPreviewSearchResult> results,
) {
  var rows = const <NutritionPickerSearchRow>[];
  return results.transform(
    StreamTransformer.fromHandlers(
      handleData: (result, sink) {
        if (!result.degraded || result.rows.isNotEmpty) rows = result.rows;
        sink.add((rows: rows, incomplete: result.degraded));
      },
      handleError: (error, stack, sink) {
        sink.add((rows: rows, incomplete: true));
      },
    ),
  );
}

class DiarySearchIncomplete extends StatelessWidget {
  const DiarySearchIncomplete({super.key});

  static const _message = <String, String>{
    'en': 'Some search results are unavailable. Edit the search to try again.',
    'ar': 'تعذّر جلب بعض نتائج البحث. عدّل عبارة البحث للمحاولة مجددًا.',
    'fr':
        'Certains résultats sont indisponibles. Modifiez la recherche pour réessayer.',
    'es':
        'Algunos resultados no están disponibles. Modifica la búsqueda para volver a intentarlo.',
    'tr':
        'Bazı sonuçlar kullanılamıyor. Tekrar denemek için aramanızı değiştirin.',
    'de':
        'Einige Ergebnisse sind nicht verfügbar. Ändere die Suchanfrage, um es erneut zu versuchen.',
    'it':
        'Alcuni risultati non sono disponibili. Modifica la ricerca per riprovare.',
    'pt-BR':
        'Alguns resultados estão indisponíveis. Altere a busca para tentar novamente.',
    'pt-PT':
        'Alguns resultados estão indisponíveis. Altere a pesquisa para tentar novamente.',
    'ur':
        'کچھ نتائج دستیاب نہیں ہیں۔ دوبارہ کوشش کرنے کے لیے تلاش کے الفاظ بدلیں۔',
    'fa':
        'بعضی از نتایج در دسترس نیستند. برای تلاش دوباره عبارت جست‌وجو را تغییر دهید.',
    'hi':
        'कुछ नतीजे उपलब्ध नहीं हैं। दोबारा कोशिश करने के लिए खोज के शब्द बदलें।',
    'id': 'Sebagian hasil tidak tersedia. Ubah pencarian untuk mencoba lagi.',
    'ms':
        'Sebahagian hasil carian tidak tersedia. Ubah carian untuk mencuba lagi.',
    'ja': '一部の検索結果を取得できません。検索語を変更してもう一度お試しください。',
    'ko': '일부 검색 결과를 불러올 수 없습니다. 검색어를 바꿔 다시 시도하세요.',
    'zh-Hans': '部分搜索结果暂时无法显示。请修改搜索词后重试。',
    'zh-Hant': '部分搜尋結果暫時無法顯示。請修改搜尋詞後再試一次。',
    'ru':
        'Часть результатов недоступна. Измените поисковый запрос и попробуйте ещё раз.',
    'bn':
        'কিছু ফলাফল পাওয়া যাচ্ছে না। আবার চেষ্টা করতে অনুসন্ধানের শব্দ বদলান।',
    'vi': 'Một số kết quả hiện không có. Hãy đổi từ khóa để thử lại.',
    'th':
        'ไม่สามารถแสดงผลการค้นหาบางรายการได้ โปรดเปลี่ยนคำค้นหาแล้วลองอีกครั้ง',
    'pl':
        'Niektóre wyniki są niedostępne. Zmień wyszukiwane hasło, aby spróbować ponownie.',
    'nl':
        'Sommige resultaten zijn niet beschikbaar. Pas de zoekopdracht aan om het opnieuw te proberen.',
    'uk':
        'Частина результатів недоступна. Змініть пошуковий запит і спробуйте ще раз.',
  };

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      key: const Key('diary-search-incomplete'),
      padding: const EdgeInsets.all(12),
      child: Text(
        _message[BilLocalePolicy.canonicalTag(
              Localizations.localeOf(context),
            )] ??
            _message['en']!,
      ),
    ),
  );
}
