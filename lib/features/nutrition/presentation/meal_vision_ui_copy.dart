import 'package:flutter/widgets.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy.dart';

class MealVisionUiCopy {
  const MealVisionUiCopy(this.values);
  final Map<String, String> values;
  String text(String key) => values[key] ?? _all['en']!.values[key] ?? key;
  static MealVisionUiCopy of(String language) => _all[language] ?? _all['en']!;

  static MealVisionUiCopy ofLocale(Locale locale) {
    final primary = _all[locale.languageCode];
    if (primary != null) return primary;
    final english = _all['en']!.values;
    final tag = BilLocalePolicy.canonicalTag(locale);
    return MealVisionUiCopy({
      for (final entry in english.entries)
        entry.key: RuntimeCopy.resolve(entry.value, tag) ?? entry.value,
    });
  }

  static const _all = <String, MealVisionUiCopy>{
    'en': MealVisionUiCopy({
      'unavailable': 'Image analysis unavailable',
      'ok': 'OK',
      'take': 'Take a photo',
      'choose': 'Choose from device',
      'capture_title': 'Meal photo',
      'capture_hint': 'Keep the full meal in view.',
      'capture_review_hint':
          'Review the photo. You\'ll check the foods before saving.',
      'capture_analyze': 'Analyze photo',
      'capture_retake': 'Retake',
      'capture_flash': 'Flash mode',
      'capture_flash_off': 'Off',
      'capture_flash_auto': 'Auto',
      'capture_flash_on': 'On',
      'capture_flash_unavailable': 'This flash mode is unavailable.',
      'camera_failed':
          'Camera or photo access failed. Check permission and try again.',
      'none':
          'No reliable food was visible. Nothing was added; use food search instead.',
      'review': 'Review image suggestions',
      'no_match':
          'No trusted nutrition record matched this suggestion. Nothing was added.',
      'confirmed_added':
          'Only the foods you reviewed and confirmed were added.',
      'select_match': 'Select the verified food match',
      'select_notice':
          'Review the serving and source. Nothing is logged until you choose.',
      'unit_mismatch': 'The amount unit must match the trusted serving unit',
      'cancel': 'Cancel',
    }),
    'ar': MealVisionUiCopy({
      'unavailable': 'تحليل الصورة غير متاح',
      'ok': 'حسنًا',
      'take': 'التقط صورة',
      'choose': 'اختر من الجهاز',
      'capture_title': 'صورة الوجبة',
      'capture_hint': 'ضع الوجبة كاملة داخل الإطار.',
      'capture_review_hint': 'راجع الصورة. ستؤكد الأطعمة قبل حفظها.',
      'capture_analyze': 'حلّل الصورة',
      'capture_retake': 'أعد التصوير',
      'capture_flash': 'وضع الفلاش',
      'capture_flash_off': 'إيقاف',
      'capture_flash_auto': 'تلقائي',
      'capture_flash_on': 'تشغيل',
      'capture_flash_unavailable': 'وضع الفلاش هذا غير متاح.',
      'camera_failed':
          'تعذر فتح الكاميرا أو مكتبة الصور. تحقق من الإذن ثم حاول مجددًا.',
      'none':
          'لم يظهر طعام موثوق. لم تتم إضافة أي شيء؛ استخدم البحث عن الطعام.',
      'review': 'راجع اقتراحات الصورة',
      'no_match': 'لا يوجد سجل غذائي موثوق يطابق هذا الاقتراح. لم تتم إضافته.',
      'confirmed_added': 'تمت إضافة الأطعمة التي راجعتها وأكدتها فقط.',
      'select_match': 'اختر سجل الطعام الموثّق',
      'select_notice': 'راجع الحصة والمصدر. لن يُسجّل شيء حتى تختار.',
      'unit_mismatch': 'يجب أن تطابق وحدة الكمية وحدة الحصة الموثوقة',
      'cancel': 'إلغاء',
    }),
    'fr': MealVisionUiCopy({
      'unavailable': 'Analyse d’image indisponible',
      'ok': 'OK',
      'take': 'Prendre une photo',
      'choose': 'Choisir sur l’appareil',
      'capture_title': 'Photo du repas',
      'capture_hint': 'Cadrez le repas entier.',
      'capture_review_hint':
          'Vérifiez la photo. Vous confirmerez les aliments avant de les enregistrer.',
      'capture_analyze': 'Analyser la photo',
      'capture_retake': 'Reprendre',
      'capture_flash': 'Mode du flash',
      'capture_flash_off': 'Désactivé',
      'capture_flash_auto': 'Auto',
      'capture_flash_on': 'Activé',
      'capture_flash_unavailable': 'Ce mode de flash est indisponible.',
      'camera_failed':
          'Impossible d’ouvrir l’appareil photo ou la photothèque. Vérifiez l’autorisation et réessayez.',
      'none':
          'Aucun aliment fiable n’est visible. Rien n’a été ajouté ; utilisez la recherche.',
      'review': 'Vérifier les suggestions de l’image',
      'no_match':
          'Aucune fiche nutritionnelle fiable ne correspond. Rien n’a été ajouté.',
      'confirmed_added':
          'Seuls les aliments vérifiés et confirmés ont été ajoutés.',
      'select_match': 'Sélectionner l’aliment vérifié',
      'select_notice':
          'Vérifiez la portion et la source. Rien n’est enregistré avant votre choix.',
      'unit_mismatch': 'L’unité doit correspondre à l’unité de portion fiable',
      'cancel': 'Annuler',
    }),
    'es': MealVisionUiCopy({
      'unavailable': 'Análisis de imagen no disponible',
      'ok': 'Aceptar',
      'take': 'Tomar una foto',
      'choose': 'Elegir del dispositivo',
      'capture_title': 'Foto de la comida',
      'capture_hint': 'Encuadra toda la comida.',
      'capture_review_hint':
          'Revisa la foto. Confirmarás los alimentos antes de guardarlos.',
      'capture_analyze': 'Analizar foto',
      'capture_retake': 'Volver a tomar',
      'capture_flash': 'Modo de flash',
      'capture_flash_off': 'Desactivado',
      'capture_flash_auto': 'Automático',
      'capture_flash_on': 'Activado',
      'capture_flash_unavailable': 'Este modo de flash no está disponible.',
      'camera_failed':
          'No se pudo abrir la cámara o la galería. Comprueba el permiso e inténtalo de nuevo.',
      'none':
          'No se detectó comida fiable. No se añadió nada; usa la búsqueda de alimentos.',
      'review': 'Revisar sugerencias de la imagen',
      'no_match':
          'No coincide con ningún registro nutricional fiable. No se añadió.',
      'confirmed_added':
          'Solo se añadieron los alimentos revisados y confirmados.',
      'select_match': 'Seleccionar el alimento verificado',
      'select_notice':
          'Revisa la porción y la fuente. No se registra nada hasta que elijas.',
      'unit_mismatch':
          'La unidad debe coincidir con la unidad de porción fiable',
      'cancel': 'Cancelar',
    }),
    'tr': MealVisionUiCopy({
      'unavailable': 'Görsel analizi kullanılamıyor',
      'ok': 'Tamam',
      'take': 'Fotoğraf çek',
      'choose': 'Cihazdan seç',
      'capture_title': 'Öğün fotoğrafı',
      'capture_hint': 'Öğünün tamamını çerçeveye alın.',
      'capture_review_hint':
          'Fotoğrafı inceleyin. Yiyecekleri kaydetmeden önce onaylayacaksınız.',
      'capture_analyze': 'Fotoğrafı analiz et',
      'capture_retake': 'Yeniden çek',
      'capture_flash': 'Flaş modu',
      'capture_flash_off': 'Kapalı',
      'capture_flash_auto': 'Otomatik',
      'capture_flash_on': 'Açık',
      'capture_flash_unavailable': 'Bu flaş modu kullanılamıyor.',
      'camera_failed':
          'Kamera veya fotoğraf kitaplığı açılamadı. İzni kontrol edip yeniden deneyin.',
      'none':
          'Güvenilir yiyecek görünmedi. Hiçbir şey eklenmedi; yiyecek aramasını kullanın.',
      'review': 'Görsel önerilerini incele',
      'no_match': 'Güvenilir bir besin kaydı eşleşmedi. Hiçbir şey eklenmedi.',
      'confirmed_added': 'Yalnızca inceleyip onayladığınız yiyecekler eklendi.',
      'select_match': 'Doğrulanmış yiyeceği seç',
      'select_notice':
          'Porsiyonu ve kaynağı inceleyin. Siz seçene kadar hiçbir şey kaydedilmez.',
      'unit_mismatch': 'Birim güvenilir porsiyon birimiyle eşleşmelidir',
      'cancel': 'İptal',
    }),
  };
}
