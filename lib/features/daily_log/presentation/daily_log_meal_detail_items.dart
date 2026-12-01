part of 'daily_log_meals_list.dart';

class DailyMealDetailItems extends StatelessWidget {
  const DailyMealDetailItems({
    super.key,
    required this.meal,
    required this.onEdit,
    required this.onActions,
    this.onAddFood,
    this.showFoodTimestamps = true,
    this.showFoodInsights = true,
    this.useNetCarbs = false,
  });

  final MealWithItems? meal;
  final Future<void> Function(MealItem item, Food food) onEdit;
  final Future<void> Function(MealItem item, Food? food) onActions;
  final VoidCallback? onAddFood;
  final bool showFoodTimestamps;
  final bool showFoodInsights;
  final bool useNetCarbs;

  @override
  Widget build(BuildContext context) {
    final items = [...?meal?.items]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final scheme = Theme.of(context).colorScheme;
    return BilPearlMaterialCard(
      key: const Key('daily-meal-detail-items'),
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _mealListText(context, 'foodsInMeal'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (items.isNotEmpty && onAddFood != null)
                  IconButton(
                    key: const Key('daily-meal-populated-add-food'),
                    tooltip: context.strings.text('Add food'),
                    onPressed: onAddFood,
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
              ],
            ),
            if (items.isEmpty) ...[
              const SizedBox(height: 4),
              Center(
                child: IconButton(
                  key: const Key('daily-meal-empty-add-food'),
                  tooltip: context.strings.text('Add food'),
                  onPressed: onAddFood,
                  // Keep the reviewed icon/text positions while making the
                  // formerly decorative plus a full 48px touch target.
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  padding: const EdgeInsets.only(top: 10, bottom: 8),
                  icon: Icon(
                    Icons.add_circle_outline_rounded,
                    color: scheme.primary,
                    size: 30,
                  ),
                ),
              ),
              Text(
                _mealListText(context, 'emptyMeal'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ] else ...[
              const SizedBox(height: 6),
              for (var index = 0; index < items.length; index++) ...[
                _DiaryFoodRow(
                  item: items[index],
                  food: meal?.foodsById[items[index].foodId],
                  ownerKey: meal?.ownerKey,
                  onEdit: onEdit,
                  onActions: onActions,
                  showLoggedTime: showFoodTimestamps,
                  showFoodInsights: showFoodInsights,
                  useNetCarbs: useNetCarbs,
                ),
                if (index != items.length - 1)
                  Divider(height: 1, color: scheme.outlineVariant),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _DiaryFoodRow extends StatelessWidget {
  const _DiaryFoodRow({
    required this.item,
    required this.food,
    required this.ownerKey,
    required this.onEdit,
    required this.onActions,
    this.showLoggedTime = false,
    this.showFoodInsights = false,
    this.useNetCarbs = false,
  });

  final MealItem item;
  final Food? food;
  final String? ownerKey;
  final Future<void> Function(MealItem item, Food food) onEdit;
  final Future<void> Function(MealItem item, Food? food) onActions;
  final bool showLoggedTime;
  final bool showFoodInsights;
  final bool useNetCarbs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final evidence = MealFoodEvidence.read(item, ownerKey: ownerKey);
    final name = _diaryFoodName(context, evidence, food);
    final mass = _diaryServingText(
      item.quantity,
      item.servingUnitSnapshot,
      locale,
    );
    final count = MealItemEvidencePresenter.documentedCountLabel(
      evidence,
      Localizations.localeOf(context).languageCode,
    );
    final serving = count == null ? mass : '$count · $mass';
    final localTime = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(item.createdAt.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final detail = showLoggedTime
        ? '$serving  ·  ${_mealListText(context, 'loggedAt')} $localTime'
        : serving;
    final displayedCarbs = useNetCarbs
        ? DailyLogNutritionEvidence.netCarbohydrates(evidence)
        : evidence.value(TrackedNutrient.carbohydrates);
    final carbLabel = useNetCarbs ? 'NC' : 'C';
    String grams(double? value) =>
        value == null ? '—' : '${formatDiaryMacroGrams(value)} g';
    final insight =
        '$carbLabel ${grams(displayedCarbs)}  '
        'P ${grams(evidence.value(TrackedNutrient.protein))}  '
        'F ${grams(evidence.value(TrackedNutrient.fat))}';
    return Semantics(
      button: food != null && food?.deletedAt == null,
      hint: _mealListText(context, 'itemActions'),
      child: InkWell(
        key: Key('daily-food-row-${item.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: food == null || food?.deletedAt != null
            ? () => onActions(item, food)
            : () => onEdit(item, food!),
        onLongPress: () => onActions(item, food),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: largeText ? null : 1,
                      overflow: largeText
                          ? TextOverflow.clip
                          : TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: largeText ? null : 1,
                      overflow: largeText
                          ? TextOverflow.clip
                          : TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (showFoodInsights) ...[
                      const SizedBox(height: 3),
                      KeyedSubtree(
                        key: Key('daily-food-insights-${item.id}'),
                        child: Text(
                          insight,
                          maxLines: largeText ? null : 1,
                          overflow: largeText
                              ? TextOverflow.clip
                              : TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    evidence
                            .value(TrackedNutrient.calories)
                            ?.round()
                            .toString() ??
                        '—',
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    key: Key('daily-food-actions-${item.id}'),
                    tooltip: _mealListText(context, 'moreActions'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () => onActions(item, food),
                    icon: const Icon(Icons.more_horiz_rounded, size: 21),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _diaryFoodName(
  BuildContext context,
  MealFoodEvidence evidence,
  Food? food,
) {
  final capturedName = evidence.foodName;
  if (capturedName != null) return capturedName;
  if (evidence.isModern || food == null) {
    return context.strings.text('Historical food');
  }
  return FoodPresentationLocalizer.foodName(
    name: food.name,
    arabicName: food.arabicName,
    localeTag: BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
    isCustom: food.isCustom,
    source: food.source,
  );
}

String _diaryServingText(double quantity, String unit, String locale) {
  final formatter = NumberFormat.decimalPattern(locale)
    ..maximumFractionDigits = 6;
  return FoodPresentationLocalizer.servingText(
    amount: formatter.format(quantity),
    unit: unit,
    localeTag: locale,
  );
}

class _DiaryEmptyMeals extends StatelessWidget {
  const _DiaryEmptyMeals({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return BilPearlMaterialCard(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.restaurant_menu_rounded, size: 36),
            const SizedBox(height: 10),
            Text(context.strings.text('No meals for this day.')),
            const SizedBox(height: 14),
            FilledButton.tonal(
              onPressed: onAdd,
              child: Text(_mealListText(context, 'logFood')),
            ),
          ],
        ),
      ),
    );
  }
}

String _mealListText(BuildContext context, String key) {
  final locale = Localizations.localeOf(context).languageCode.toLowerCase();
  final english = _mealListCopy['en']![key]!;
  return _mealListCopy[locale]?[key] ?? context.strings.text(english);
}

const _mealListCopy = <String, Map<String, String>>{
  'en': {
    'notRecorded': 'Not logged yet',
    'kcal': 'cal',
    'loggedAt': 'Logged at',
    'mealGoal': 'Meal goal',
    'itemActions': 'Tap to edit. Touch and hold for more actions.',
    'moreActions': 'More actions',
    'logFood': 'Plan meal',
    'logMore': 'Open meal',
    'foodsInMeal': 'Foods in this meal',
    'emptyMeal': 'Search above to add the first food to this meal.',
  },
  'ar': {
    'notRecorded': 'لم تسجل بعد',
    'kcal': 'سعرة',
    'loggedAt': 'سُجّل في',
    'mealGoal': 'هدف الوجبة',
    'itemActions': 'اضغط للتعديل، واضغط مطولًا للمزيد من الإجراءات.',
    'moreActions': 'مزيد من الإجراءات',
    'logFood': 'خطّط للوجبة',
    'logMore': 'افتح الوجبة',
    'foodsInMeal': 'أطعمة هذه الوجبة',
    'emptyMeal': 'استخدم البحث أعلاه لإضافة أول طعام إلى هذه الوجبة.',
  },
  'fr': {
    'notRecorded': 'Pas encore enregistré',
    'kcal': 'cal',
    'loggedAt': 'Enregistré à',
    'mealGoal': 'Objectif du repas',
    'itemActions': 'Touchez pour modifier. Maintenez pour plus d’actions.',
    'logFood': 'Planifier le repas',
    'logMore': 'Ouvrir le repas',
    'foodsInMeal': 'Aliments de ce repas',
    'emptyMeal':
        'Utilisez la recherche ci-dessus pour ajouter le premier aliment.',
  },
  'es': {
    'notRecorded': 'Aún no registrado',
    'kcal': 'cal',
    'loggedAt': 'Registrado a las',
    'mealGoal': 'Objetivo de la comida',
    'itemActions': 'Toca para editar. Mantén pulsado para más acciones.',
    'logFood': 'Planificar comida',
    'logMore': 'Abrir comida',
    'foodsInMeal': 'Alimentos de esta comida',
    'emptyMeal': 'Usa la búsqueda de arriba para añadir el primer alimento.',
  },
  'tr': {
    'notRecorded': 'Henüz kaydedilmedi',
    'kcal': 'kal',
    'loggedAt': 'Kayıt saati',
    'mealGoal': 'Öğün hedefi',
    'itemActions': 'Düzenlemek için dokunun. Diğer işlemler için basılı tutun.',
    'logFood': 'Öğünü planla',
    'logMore': 'Öğünü aç',
    'foodsInMeal': 'Bu öğündeki yiyecekler',
    'emptyMeal': 'İlk yiyeceği eklemek için yukarıdaki aramayı kullanın.',
  },
  'de': {
    'notRecorded': 'Noch nicht erfasst',
    'logFood': 'Mahlzeit planen',
    'logMore': 'Mahlzeit öffnen',
    'foodsInMeal': 'Lebensmittel in dieser Mahlzeit',
    'emptyMeal': 'Suche oben, um das erste Lebensmittel hinzuzufügen.',
  },
  'it': {
    'notRecorded': 'Non ancora registrato',
    'logFood': 'Pianifica il pasto',
    'logMore': 'Apri il pasto',
    'foodsInMeal': 'Alimenti in questo pasto',
    'emptyMeal': 'Cerca qui sopra per aggiungere il primo alimento.',
  },
  'pt': {
    'notRecorded': 'Ainda não registrado',
    'logFood': 'Planejar refeição',
    'logMore': 'Abrir refeição',
    'foodsInMeal': 'Alimentos desta refeição',
    'emptyMeal': 'Pesquise acima para adicionar o primeiro alimento.',
  },
  'ur': {
    'notRecorded': 'ابھی درج نہیں کیا',
    'logFood': 'کھانے کی منصوبہ بندی کریں',
    'logMore': 'کھانا کھولیں',
    'foodsInMeal': 'اس کھانے میں شامل غذائیں',
    'emptyMeal': 'پہلی غذا شامل کرنے کے لیے اوپر تلاش کریں۔',
  },
  'fa': {
    'notRecorded': 'هنوز ثبت نشده',
    'logFood': 'برنامه‌ریزی وعده',
    'logMore': 'باز کردن وعده',
    'foodsInMeal': 'مواد غذایی این وعده',
    'emptyMeal': 'برای افزودن اولین ماده غذایی، بالا جستجو کنید.',
  },
  'hi': {
    'notRecorded': 'अभी दर्ज नहीं किया',
    'logFood': 'भोजन की योजना बनाएँ',
    'logMore': 'भोजन खोलें',
    'foodsInMeal': 'इस भोजन में खाद्य पदार्थ',
    'emptyMeal': 'पहला खाद्य पदार्थ जोड़ने के लिए ऊपर खोजें।',
  },
  'id': {
    'notRecorded': 'Belum dicatat',
    'logFood': 'Rencanakan makan',
    'logMore': 'Buka makan',
    'foodsInMeal': 'Makanan dalam sajian ini',
    'emptyMeal': 'Cari di atas untuk menambahkan makanan pertama.',
  },
  'ms': {
    'notRecorded': 'Belum direkodkan',
    'logFood': 'Rancang sajian',
    'logMore': 'Buka sajian',
    'foodsInMeal': 'Makanan dalam sajian ini',
    'emptyMeal': 'Cari di atas untuk menambah makanan pertama.',
  },
  'ja': {
    'notRecorded': 'まだ記録されていません',
    'logFood': '食事を計画',
    'logMore': '食事を開く',
    'foodsInMeal': 'この食事の食品',
    'emptyMeal': '上で検索して最初の食品を追加してください。',
  },
  'ko': {
    'notRecorded': '아직 기록되지 않음',
    'logFood': '식사 계획하기',
    'logMore': '식사 열기',
    'foodsInMeal': '이 식사의 음식',
    'emptyMeal': '위에서 검색하여 첫 음식을 추가하세요.',
  },
  'zh': {
    'notRecorded': '尚未记录',
    'logFood': '规划餐食',
    'logMore': '打开餐食',
    'foodsInMeal': '本餐食物',
    'emptyMeal': '请在上方搜索并添加第一种食物。',
  },
  'ru': {
    'notRecorded': 'Ещё не записано',
    'logFood': 'Запланировать приём пищи',
    'logMore': 'Открыть приём пищи',
    'foodsInMeal': 'Продукты в этом приёме пищи',
    'emptyMeal': 'Найдите продукт выше, чтобы добавить его первым.',
  },
  'bn': {
    'notRecorded': 'এখনও নথিভুক্ত হয়নি',
    'logFood': 'খাবারের পরিকল্পনা করুন',
    'logMore': 'খাবার খুলুন',
    'foodsInMeal': 'এই খাবারের খাদ্যসমূহ',
    'emptyMeal': 'প্রথম খাদ্য যোগ করতে উপরে খুঁজুন।',
  },
  'vi': {
    'notRecorded': 'Chưa ghi lại',
    'logFood': 'Lên kế hoạch bữa ăn',
    'logMore': 'Mở bữa ăn',
    'foodsInMeal': 'Thực phẩm trong bữa này',
    'emptyMeal': 'Tìm kiếm ở trên để thêm thực phẩm đầu tiên.',
  },
  'th': {
    'notRecorded': 'ยังไม่ได้บันทึก',
    'logFood': 'วางแผนมื้ออาหาร',
    'logMore': 'เปิดมื้ออาหาร',
    'foodsInMeal': 'อาหารในมื้อนี้',
    'emptyMeal': 'ค้นหาด้านบนเพื่อเพิ่มอาหารรายการแรก',
  },
  'pl': {
    'notRecorded': 'Jeszcze nie zapisano',
    'logFood': 'Zaplanuj posiłek',
    'logMore': 'Otwórz posiłek',
    'foodsInMeal': 'Produkty w tym posiłku',
    'emptyMeal': 'Wyszukaj powyżej, aby dodać pierwszy produkt.',
  },
  'nl': {
    'notRecorded': 'Nog niet geregistreerd',
    'logFood': 'Maaltijd plannen',
    'logMore': 'Maaltijd openen',
    'foodsInMeal': 'Voedingsmiddelen in deze maaltijd',
    'emptyMeal': 'Zoek hierboven om het eerste voedingsmiddel toe te voegen.',
  },
  'uk': {
    'notRecorded': 'Ще не записано',
    'logFood': 'Запланувати прийом їжі',
    'logMore': 'Відкрити прийом їжі',
    'foodsInMeal': 'Продукти в цьому прийомі їжі',
    'emptyMeal': 'Знайдіть продукт вище, щоб додати його першим.',
  },
};

/// Both carbohydrate and fibre evidence are required for every recorded row.
double? knownNetCarbohydrateTotal(
  Iterable<MealItem> items, {
  String? ownerKey,
}) => DailyLogNutritionEvidence.forItems(items, ownerKey: ownerKey).netCarbs;
