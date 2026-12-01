import 'package:flutter/material.dart';
import '../../../app/localization/app_localizations.dart';

const recipePreparationMismatchText =
    'Choose a source that matches whether the ingredient was weighed raw or cooked.';
const recipeMissingWeightText =
    'To calculate from this record, enter the measured grams or choose a source with the same volume unit.';

String recipeEditorText(BuildContext context, String text) {
  if (Localizations.localeOf(context).languageCode == 'ar') {
    const copy = {
      'Create recipe': 'إنشاء وصفة',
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
