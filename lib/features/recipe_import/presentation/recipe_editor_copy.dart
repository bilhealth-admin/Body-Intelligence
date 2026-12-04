import 'package:flutter/material.dart';
import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';

const recipePreparationMismatchText =
    'Choose a source that matches whether the ingredient was weighed raw or cooked.';
const recipeMissingWeightText =
    'To calculate from this record, enter the measured grams or choose a source with the same volume unit.';

String recipeLinkRelayDisclosure(Locale locale) =>
    _recipeLinkRelayCopy[BilLocalePolicy.canonicalTag(locale)] ??
    _recipeLinkRelayCopy['en']!;

const _recipeLinkRelayCopy = {
  'en': 'BIL sends this public link to its recipe service.',
  'ar': 'يرسل BIL هذا الرابط العام إلى خدمة الوصفات التابعة له.',
  'fr': 'BIL envoie ce lien public à son service de recettes.',
  'es': 'BIL envía este enlace público a su servicio de recetas.',
  'tr': 'BIL bu herkese açık bağlantıyı tarif hizmetine gönderir.',
  'de': 'BIL sendet diesen öffentlichen Link an seinen Rezeptdienst.',
  'it': 'BIL invia questo link pubblico al suo servizio di ricette.',
  'pt-BR': 'O BIL envia este link público ao seu serviço de receitas.',
  'pt-PT': 'O BIL envia esta ligação pública para o seu serviço de receitas.',
  'ur': 'BIL یہ عوامی لنک اپنی ترکیبوں کی سروس کو بھیجتا ہے۔',
  'fa': 'BIL این پیوند عمومی را به سرویس دستورهای آشپزی خود می‌فرستد.',
  'hi': 'BIL इस सार्वजनिक लिंक को अपनी रेसिपी सेवा को भेजता है।',
  'id': 'BIL mengirim tautan publik ini ke layanan resepnya.',
  'ms': 'BIL menghantar pautan awam ini kepada perkhidmatan resipinya.',
  'ja': 'BILはこの公開リンクをレシピサービスに送信します。',
  'ko': 'BIL은 이 공개 링크를 레시피 서비스로 보냅니다.',
  'zh-Hans': 'BIL 会将此公开链接发送至其食谱服务。',
  'zh-Hant': 'BIL 會將此公開連結傳送至其食譜服務。',
  'ru': 'BIL отправляет эту общедоступную ссылку в свой сервис рецептов.',
  'bn': 'BIL এই সর্বজনীন লিংকটি তার রেসিপি সেবায় পাঠায়।',
  'vi': 'BIL gửi liên kết công khai này đến dịch vụ công thức nấu ăn của mình.',
  'th': 'BIL จะส่งลิงก์สาธารณะนี้ไปยังบริการสูตรอาหารของ BIL',
  'pl': 'BIL wysyła ten publiczny link do swojej usługi przepisów.',
  'nl': 'BIL stuurt deze openbare link naar zijn receptendienst.',
  'uk': 'BIL надсилає це загальнодоступне посилання до свого сервісу рецептів.',
};

String recipeEditorText(BuildContext context, String text) {
  if (Localizations.localeOf(context).languageCode == 'ar') {
    const copy = {
      'Create recipe': 'إنشاء وصفة',
      'Import a recipe link': 'استيراد وصفة من رابط',
      'Open a public recipe website and review the details before saving.':
          'افتح صفحة وصفة عامة وراجع تفاصيلها قبل الحفظ.',
      'Recipe link': 'رابط الوصفة',
      'Imported on': 'تاريخ الاستيراد',
      'Enter a public recipe link.': 'أدخل رابط وصفة عامة.',
      'No recipe could be read. You can paste the ingredients.':
          'تعذرت قراءة وصفة من الصفحة. يمكنك لصق المكونات.',
      'This link cannot be opened safely. You can paste the ingredients.':
          'تعذر فتح الرابط بأمان. يمكنك لصق المكونات.',
      'Could not read this link. You can paste the ingredients.':
          'تعذرت قراءة الرابط. يمكنك لصق المكونات.',
      'Choose a recipe to review': 'اختر وصفة لمراجعتها',
      'Using this recipe replaces the current draft fields.':
          'اختيار هذه الوصفة يستبدل الحقول الحالية في المسودة.',
      'Read link': 'قراءة الرابط',
      'Use this recipe': 'استخدم هذه الوصفة',
      'Fill in any missing servings, times, and ingredient amounts.':
          'أكمل الحصص والمواعيد ومقادير المكونات الناقصة.',
      'Check the cooked and vessel weights, or leave both empty to use servings.':
          'راجع وزن الطعام المطبوخ والوعاء، أو اترك الحقلين فارغين لاستخدام عدد الحصص.',
      'Cooked weight on scale (g, optional)':
          'وزن الوصفة المطبوخة على الميزان (غ، اختياري)',
      'Empty vessel (g, if included on scale)':
          'وزن الوعاء الفارغ (غ، إذا وُزن مع الطعام)',
      'Net cooked weight': 'صافي وزن الطعام المطبوخ',
      'Edit recipe': 'تعديل الوصفة',
      'Paste ingredients': 'لصق المكونات',
      'One ingredient per line': 'مكوّن واحد في كل سطر',
      '150 g chicken': '١٥٠ غرام دجاج',
      'Enter at least one ingredient.': 'أدخل مكوّنًا واحدًا على الأقل.',
      'A recipe can have up to 100 ingredients.':
          'يمكن إضافة ما يصل إلى ١٠٠ مكوّن لكل وصفة.',
      'Add ingredients': 'إضافة المكونات',
      'Choose a unit': 'اختر الوحدة',
      'Check the quantity and unit for the pasted ingredients.':
          'راجع الكمية والوحدة للمكونات الملصوقة.',
      'Review recipe': 'مراجعة الوصفة',
      'I reviewed the ingredients, serving size, and source links.':
          'راجعت المكونات وحجم الحصة وروابط المصادر.',
      'Nutrition not included': 'القيم الغذائية غير مكتملة',
      'No nutrition values will be inferred or invented.':
          'اربط المكونات بأطعمة ذات قيم معروفة لحساب التغذية. يمكنك حفظ الوصفة دون قيم، لكن لا تُسجّل تغذية مجهولة كأنها صفر.',
      'Nutrition with provenance': 'القيم المحسوبة لكل حصة',
      'One or more ingredients still need an exact food-record match.':
          'اضغط على المكوّن غير المرتبط واختر الطعام الصحيح من البحث.',
      'This is your confirmation, not professional nutrition verification.':
          'هذا تأكيدك للمكونات والحصص، وليس اعتمادًا غذائيًا مهنيًا.',
      'Saved recipe could not be loaded. Retry.':
          'تعذر تحميل الوصفة المحفوظة. أعد المحاولة.',
      'Account changed. Reopen the recipe.': 'تغيّر الحساب. أعد فتح الوصفة.',
      'Linked food record': 'مرتبطة بسجل الطعام',
      'Tap to choose the matching food': 'اضغط لاختيار الطعام المطابق',
      recipePreparationMismatchText:
          'اختر مصدرًا يطابق حالة المكوّن عند وزنه، نيئًا أو مطبوخًا.',
      recipeMissingWeightText:
          'للحساب من هذا السجل، أدخل الوزن المقاس بالغرام أو اختر مصدرًا يستخدم وحدة الحجم نفسها.',
      'No linked source': 'لم يُربط مصدر بعد',
      'Close': 'إغلاق',
      'Source': 'المصدر',
      'Protein': 'البروتين',
      'Carbohydrates': 'الكربوهيدرات',
      'Fat': 'الدهون',
    };
    if (copy.containsKey(text)) return copy[text]!;
  }
  return context.strings.text(text);
}
