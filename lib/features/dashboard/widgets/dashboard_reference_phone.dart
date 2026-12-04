part of 'premium_dashboard_benchmark.dart';

class _ReferenceDashboardPhone extends StatelessWidget {
  const _ReferenceDashboardPhone({
    required this.arabic,
    required this.caloriesConsumed,
    required this.caloriesGoal,
    required this.baseCaloriesGoal,
    required this.caloriesBurned,
    required this.netCalories,
    required this.remainingCalories,
    required this.burnedCaloriesApplied,
    required this.proteinConsumed,
    required this.proteinGoal,
    required this.carbohydratesConsumed,
    required this.carbohydratesGoal,
    required this.fatConsumed,
    required this.fatGoal,
    required this.fiberGoal,
    required this.sodiumGoal,
    required this.potassiumGoal,
    required this.fiberEvidenceValue,
    required this.sodiumEvidenceValue,
    required this.potassiumEvidenceValue,
    required this.nutrientDashboardPreset,
    required this.weightTrendValues,
    required this.stepTrendValues,
    required this.stepSourceName,
    this.todaySteps,
    required this.weightUnit,
    required this.loggingItems,
    required this.hero,
    required this.aiCoach,
    required this.dailyIntelligence,
    required this.connectedHealth,
    required this.bodyTwinSummary,
    required this.actionTitle,
    required this.actionReason,
    required this.confidence,
    required this.onAction,
    required this.onExplain,
    required this.visibleSections,
    required this.premiumUnlocked,
    required this.premiumAccessResolved,
    required this.premiumAccessChecking,
    required this.onPremiumRetry,
  });

  final bool arabic;
  final int? caloriesConsumed;
  final int caloriesGoal;
  final int baseCaloriesGoal;
  final int caloriesBurned;
  final int? netCalories;
  final int? remainingCalories;
  final bool burnedCaloriesApplied;
  final int? proteinConsumed;
  final int? proteinGoal;
  final int? carbohydratesConsumed;
  final int? carbohydratesGoal;
  final int? fatConsumed;
  final int? fatGoal;
  final int? fiberGoal;
  final int? sodiumGoal;
  final int? potassiumGoal;
  final double? fiberEvidenceValue;
  final double? sodiumEvidenceValue;
  final double? potassiumEvidenceValue;
  final String nutrientDashboardPreset;
  final List<double> weightTrendValues;
  final List<double> stepTrendValues;
  final String? stepSourceName;
  final double? todaySteps;
  final String weightUnit;
  final List<DashboardLoggingItem> loggingItems;
  final Widget? hero;
  final Widget? aiCoach;
  final Widget dailyIntelligence;
  final Widget? connectedHealth;
  final String bodyTwinSummary;
  final String actionTitle;
  final String actionReason;
  final String confidence;
  final VoidCallback? onAction;
  final VoidCallback? onExplain;
  final Set<String> visibleSections;
  final bool premiumUnlocked;
  final bool premiumAccessResolved;
  final bool premiumAccessChecking;
  final VoidCallback? onPremiumRetry;

  @override
  Widget build(BuildContext context) {
    String tr(String en, String ar) => _referenceText(context, en, ar);
    final groupedFitness =
        visibleSections.contains(DashboardSectionIds.connectedHealth) &&
        connectedHealth is ConnectedHealthCard &&
        dailyIntelligence is DailyReturnCard;
    final meals = loggingItems
        .where(
          (item) =>
              item.label.toLowerCase().contains('meal') ||
              item.label.contains('الوجب'),
        )
        .firstOrNull;
    final water = loggingItems
        .where(
          (item) =>
              item.label.toLowerCase().contains('water') ||
              item.label.contains('الماء'),
        )
        .firstOrNull;
    final weight = loggingItems
        .where(
          (item) =>
              item.label.toLowerCase().contains('weight') ||
              item.label.contains('الوزن'),
        )
        .firstOrNull;

    final overviewCards = <Widget>[];
    if (visibleSections.contains(DashboardSectionIds.calories)) {
      overviewCards.add(
        _ReferenceCaloriesCard(
          consumed: caloriesConsumed,
          goal: caloriesGoal,
          baseGoal: baseCaloriesGoal,
          burned: caloriesBurned,
          net: netCalories,
          remainingOverride: remainingCalories,
          burnedApplied: burnedCaloriesApplied,
          onEdit: () => openDashboardDiaryToday(context, '/daily-log'),
        ),
      );
    }
    if (visibleSections.contains(DashboardSectionIds.macros)) {
      overviewCards.add(
        _ReferenceLockedValuesCard(
          key: const Key('dashboard-macros-premium-lock'),
          locked: premiumAccessResolved && !premiumUnlocked,
          checking:
              !premiumAccessResolved &&
              (premiumAccessChecking || onPremiumRetry == null),
          onRetry: !premiumAccessResolved && !premiumAccessChecking
              ? onPremiumRetry
              : null,
          title: tr('Macros', 'المغذيات الكبرى'),
          detail: tr(
            'See protein, carbs, and fat progress at a glance.',
            'تابع تقدم البروتين والكربوهيدرات والدهون بلمحة.',
          ),
          onTap: () => context.push('/plans'),
          child: _ReferenceMacrosCard(
            onEdit: () => context.push('/settings/nutrition-goals'),
            macros: [
              _MacroProgress(
                label: tr('Carbs', 'الكربوهيدرات'),
                value: carbohydratesConsumed,
                goal: carbohydratesGoal,
                color: const Color(0xFF1475E8),
              ),
              _MacroProgress(
                label: tr('Fat', 'الدهون'),
                value: fatConsumed,
                goal: fatGoal,
                color: const Color(0xFF00A0D8),
              ),
              _MacroProgress(
                label: tr('Protein', 'البروتين'),
                value: proteinConsumed,
                goal: proteinGoal,
                color: const Color(0xFF0D5A9D),
              ),
            ],
          ),
        ),
      );
      overviewCards.add(
        _ReferenceLockedValuesCard(
          key: const Key('dashboard-heart-premium-lock'),
          locked: premiumAccessResolved && !premiumUnlocked,
          checking:
              !premiumAccessResolved &&
              (premiumAccessChecking || onPremiumRetry == null),
          onRetry: !premiumAccessResolved && !premiumAccessChecking
              ? onPremiumRetry
              : null,
          title: tr('Heart Healthy', 'صحة القلب'),
          detail: tr(
            'Heart, sodium, fiber, and custom targets',
            'أهداف القلب والصوديوم والألياف والأهداف المخصصة',
          ),
          onTap: () => context.push('/plans'),
          child: _CircularNutrientCard(
            key: const Key('dashboard-heart-circle-card'),
            title: tr('Heart Healthy', 'صحة القلب'),
            onTap: () => openDashboardDiaryToday(
              context,
              '/analytics/nutrition?tab=nutrients',
              push: true,
            ),
            emptyMessage:
                sodiumEvidenceValue == null &&
                    fiberEvidenceValue == null &&
                    potassiumEvidenceValue == null
                ? tr(
                    'Goal or nutrition evidence is unavailable',
                    'بيانات الهدف أو التغذية غير متاحة',
                  )
                : null,
            rings: [
              _MacroProgress(
                label: tr('Potassium', 'البوتاسيوم'),
                value: potassiumEvidenceValue?.round(),
                goal: DashboardHeartHealthPolicy.potassiumGoal(potassiumGoal),
                unit: 'mg',
                color: const Color(0xFFF2B632),
                showRemaining: false,
              ),
              _MacroProgress(
                label: tr('Sodium', 'الصوديوم'),
                value: sodiumEvidenceValue?.round(),
                goal: DashboardHeartHealthPolicy.sodiumGoal(sodiumGoal),
                unit: 'mg',
                color: const Color(0xFF7656C9),
                showRemaining: false,
              ),
              _MacroProgress(
                label: tr('Fiber', 'الألياف'),
                value: fiberEvidenceValue?.round(),
                goal: DashboardHeartHealthPolicy.fiberGoal(fiberGoal),
                color: const Color(0xFF38A66B),
                showRemaining: false,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      key: const Key('premium-dashboard-benchmark'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (visibleSections.contains(DashboardSectionIds.aiCoach)) ...[
          KeyedSubtree(
            key: const Key('dashboard-ai-coach-slot'),
            child: hero ?? _ReferenceAiCoachCard(arabic: arabic),
          ),
          const SizedBox(height: 12),
        ],
        // Reuse the full Health Hub instead of a second phone-only imitation.
        if (visibleSections.contains(DashboardSectionIds.connectedHealth) &&
            connectedHealth != null) ...[
          if (groupedFitness)
            DashboardHealthSidePanel(
              panel: DashboardDailyReturnLayout(
                weightValue: weightTrendValues.isEmpty
                    ? null
                    : '${weightTrendValues.last.toStringAsFixed(1)} $weightUnit',
                child: KeyedSubtree(
                  key: const Key('dashboard-daily-intelligence-slot'),
                  child: dailyIntelligence,
                ),
              ),
              child: connectedHealth!,
            )
          else
            connectedHealth!,
          const SizedBox(height: 12),
        ],
        if (!groupedFitness)
          KeyedSubtree(
            key: const Key('dashboard-daily-intelligence-slot'),
            child: dailyIntelligence,
          ),
        if (visibleSections.contains(DashboardSectionIds.aiCoach) &&
            aiCoach != null) ...[
          const SizedBox(height: 12),
          KeyedSubtree(
            key: const Key('dashboard-secondary-ai-coach-slot'),
            child: aiCoach!,
          ),
        ],
        if (!groupedFitness) const SizedBox(height: 12),
        if (overviewCards.isNotEmpty)
          _OverviewCardsCarousel(
            cards: overviewCards,
            hasBurnPolicyNote:
                visibleSections.contains(DashboardSectionIds.calories) &&
                caloriesBurned > 0 &&
                !burnedCaloriesApplied,
            // Calories remain the first visible dashboard card. Saved dietary
            // preferences must not jump this carousel to Heart Healthy.
            initialPage: 0,
          ),
        if (visibleSections.contains(DashboardSectionIds.macros)) ...[
          const SafeFreeAdAnchor(
            key: Key('dashboard-free-ad-slot'),
            surface: SafeFreeAdSurface.dashboard,
          ),
        ],
        if (visibleSections.contains(DashboardSectionIds.activity)) ...[
          const SizedBox(height: 12),
          _ReferenceTrendRail(
            weightValues: weightTrendValues,
            stepValues: stepTrendValues,
            todaySteps: todaySteps,
            stepSourceName: stepSourceName,
            weightUnit: weightUnit,
          ),
        ],
        if (visibleSections.contains(DashboardSectionIds.quickLog)) ...[
          const SizedBox(height: 12),
          _ReferenceCard(
            child: Row(
              children: [
                Expanded(
                  child: _LogShortcut(
                    kind: BilSemanticIconKind.foodLog,
                    label: tr('Food', 'الطعام'),
                    recorded: meals?.recorded ?? false,
                    onTap: () => openDashboardDiaryToday(
                      context,
                      '/daily-log?foodLog=1&from=%2Fdashboard',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _LogShortcut(
                    kind: BilSemanticIconKind.water,
                    label: tr('Water', 'الماء'),
                    recorded: water?.recorded ?? false,
                    onTap: () => openDashboardDiaryToday(
                      context,
                      '/daily-log/water?from=%2Fdashboard',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _LogShortcut(
                    kind: BilSemanticIconKind.weight,
                    label: tr('Weight', 'الوزن'),
                    recorded: weight?.recorded ?? false,
                    onTap: () => context.push('/daily-check-in'),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (visibleSections.contains(DashboardSectionIds.bestAction)) ...[
          const SizedBox(height: 12),
          _CompactIntelligenceCard(
            arabic: arabic,
            title: actionTitle,
            reason: actionReason,
            confidence: confidence,
            onAction: onAction,
            onExplain: onExplain,
          ),
        ],
        if (visibleSections.contains(DashboardSectionIds.bodyTwin)) ...[
          const SizedBox(height: 12),
          _BodyTwinImageCard(
            key: const Key('dashboard-mobile-body-twin-snapshot'),
            title: tr('Body Twin', 'التوأم الجسدي'),
            summary: bodyTwinSummary,
            onTap: () => context.go('/analytics'),
          ),
        ],
        if (visibleSections.contains(DashboardSectionIds.discover)) ...[
          const SizedBox(height: 12),
          _ReferenceDiscoverGrid(arabic: arabic),
        ],
      ],
    );
  }
}

String _referenceText(BuildContext context, String en, String ar) {
  final locale = Localizations.localeOf(context).languageCode.toLowerCase();
  if (locale == 'ar') return ar;
  return _referencePhoneCopy[en]?[locale] ?? dashboardFiveLocaleText(en, ar);
}

const _referencePhoneCopy = <String, Map<String, String>>{
  'consumed': {'fr': 'Consommé', 'es': 'Consumido', 'tr': 'Tüketilen'},
  'Carbs': {'fr': 'Glucides', 'es': 'Carbohidratos', 'tr': 'Karbonhidratlar'},
  'Sugar': {'fr': 'Sucre', 'es': 'Azúcar', 'tr': 'Şeker'},
  'Premium nutrition circles': {
    'fr': 'Cercles nutritionnels Premium',
    'es': 'Círculos nutricionales Premium',
    'tr': 'Premium besin halkaları',
  },
  'Nutrient goals': {
    'fr': 'Objectifs nutritionnels',
    'es': 'Objetivos de nutrientes',
    'tr': 'Besin hedefleri',
  },
  'See protein, carbs, and fat progress at a glance.': {
    'fr': 'Suivez en un coup d’œil les protéines, glucides et lipides.',
    'es':
        'Consulta de un vistazo el progreso de proteínas, carbohidratos y grasas.',
    'tr': 'Protein, karbonhidrat ve yağ ilerlemesini bir bakışta görün.',
  },
  'Premium heart health': {
    'fr': 'Santé cardiaque Premium',
    'es': 'Salud cardíaca Premium',
    'tr': 'Premium kalp sağlığı',
  },
  'Heart health': {
    'fr': 'Santé cardiaque',
    'es': 'Salud cardíaca',
    'tr': 'Kalp sağlığı',
  },
  'Premium nutrient goals': {
    'fr': 'Objectifs nutritionnels Premium',
    'es': 'Objetivos de nutrientes Premium',
    'tr': 'Premium besin hedefleri',
  },
  'Heart, sodium, fiber, and custom targets': {
    'fr': 'Objectifs personnalisés pour le cœur, le sodium et les fibres',
    'es': 'Objetivos personalizados de corazón, sodio y fibra',
    'tr': 'Kalp, sodyum, lif ve özel hedefler',
  },
  'Custom macro goals': {
    'fr': 'Objectifs macro personnalisés',
    'es': 'Objetivos de macros personalizados',
    'tr': 'Özel makro hedefleri',
  },
  'Carbs, sugar, fiber, and personal limits': {
    'fr': 'Glucides, sucre, fibres et limites personnelles',
    'es': 'Carbohidratos, azúcar, fibra y límites personales',
    'tr': 'Karbonhidrat, şeker, lif ve kişisel sınırlar',
  },
  'Steps, sleep, heart rate, and permitted signals': {
    'fr': 'Pas, sommeil, fréquence cardiaque et signaux autorisés',
    'es': 'Pasos, sueño, frecuencia cardíaca y señales permitidas',
    'tr': 'Adımlar, uyku, kalp atışı ve izinli sinyaller',
  },
  'Sleep and nutrition insights': {
    'fr': 'Analyses du sommeil et de la nutrition',
    'es': 'Información sobre sueño y nutrición',
    'tr': 'Uyku ve beslenme içgörüleri',
  },
  '1,500 recipes with nutrition': {
    'fr': '1 500 recettes avec nutrition',
    'es': '1.500 recetas con nutrición',
    'tr': 'Besin değerleriyle 1.500 tarif',
  },
  '200+ home workout videos\n100+ video-guided weight-training plans': {
    'fr':
        'Plus de 200 vidéos d’entraînement à domicile\nPlus de 100 programmes de musculation guidés en vidéo',
    'es':
        'Más de 200 vídeos de entrenamiento en casa\nMás de 100 planes de pesas guiados en vídeo',
    'tr':
        '200+ ev antrenmanı videosu\n100+ video rehberli ağırlık antrenmanı planı',
  },
  'Watch and health synchronization': {
    'fr': 'Synchronisation montre et santé',
    'es': 'Sincronización de reloj y salud',
    'tr': 'Saat ve sağlık eşitlemesi',
  },
  'Calories': {'fr': 'Calories', 'es': 'Calorías', 'tr': 'Kalori'},
  'Edit': {'fr': 'Modifier', 'es': 'Editar', 'tr': 'Düzenle'},
  'Remaining': {'fr': 'Restant', 'es': 'Restante', 'tr': 'Kalan'},
  'Goal': {'fr': 'Objectif', 'es': 'Objetivo', 'tr': 'Hedef'},
  'Food': {'fr': 'Alimentation', 'es': 'Comida', 'tr': 'Yemek'},
  'Exercise': {'fr': 'Exercice', 'es': 'Ejercicio', 'tr': 'Egzersiz'},
  'Macros': {'fr': 'Macros', 'es': 'Macros', 'tr': 'Makrolar'},
  'Heart Healthy': {
    'fr': 'Santé du cœur',
    'es': 'Salud del corazón',
    'tr': 'Kalp sağlığı',
  },
  'Carb Conscious': {
    'fr': 'Maîtrise des glucides',
    'es': 'Control de carbohidratos',
    'tr': 'Karbonhidrat kontrollü',
  },
  'Protein': {'fr': 'Protéines', 'es': 'Proteína', 'tr': 'Protein'},
  'Fat': {'fr': 'Lipides', 'es': 'Grasa', 'tr': 'Yağ'},
  'Steps': {'fr': 'Pas', 'es': 'Pasos', 'tr': 'Adım'},
  'Connect a source': {
    'fr': 'Connecter une source',
    'es': 'Conectar una fuente',
    'tr': 'Bir kaynak bağla',
  },
  'No activity logged': {
    'fr': 'Aucune activité enregistrée',
    'es': 'No hay actividad registrada',
    'tr': 'Kayıtlı etkinlik yok',
  },
  'Water': {'fr': 'Eau', 'es': 'Agua', 'tr': 'Su'},
  'Weight': {'fr': 'Poids', 'es': 'Peso', 'tr': 'Kilo'},
  'Today Summary': {
    'fr': 'Résumé du jour',
    'es': 'Resumen de hoy',
    'tr': 'Bugünün özeti',
  },
  'Workout Videos': {
    'fr': 'Vidéos d’entraînement',
    'es': 'Vídeos de entrenamiento',
    'tr': 'Egzersiz videoları',
  },
  '300+ home workout videos': {
    'fr': 'Plus de 300 vidéos d’entraînement à domicile',
    'es': 'Más de 300 vídeos de entrenamiento en casa',
    'tr': '300’den fazla ev antrenmanı videosu',
  },
  'Body Twin': {
    'fr': 'Jumeau corporel',
    'es': 'Gemelo corporal',
    'tr': 'Beden ikizi',
  },
  'left': {'fr': 'restantes', 'es': 'restantes', 'tr': 'kaldı'},
  'Sleep': {'fr': 'Sommeil', 'es': 'Sueño', 'tr': 'Uyku'},
  'Eat right, sleep tight': {
    'fr': 'Bien manger, mieux dormir',
    'es': 'Come bien, duerme mejor',
    'tr': 'İyi beslen, iyi uyu',
  },
  'Recipes': {'fr': 'Recettes', 'es': 'Recetas', 'tr': 'Tarifler'},
  'Cook, eat, log, repeat': {
    'fr': 'Cuisinez, mangez, notez, recommencez',
    'es': 'Cocina, come, registra y repite',
    'tr': 'Pişir, ye, kaydet, tekrarla',
  },
  'Workouts': {
    'fr': 'Entraînements',
    'es': 'Entrenamientos',
    'tr': 'Antrenmanlar',
  },
  'Moving is self-care': {
    'fr': 'Bouger, c’est prendre soin de soi',
    'es': 'Moverse es cuidarse',
    'tr': 'Hareket etmek öz bakımdır',
  },
  'Sync up': {'fr': 'Synchroniser', 'es': 'Sincronizar', 'tr': 'Senkronize et'},
  'Link apps & devices': {
    'fr': 'Connectez vos applications et appareils',
    'es': 'Conecta aplicaciones y dispositivos',
    'tr': 'Uygulamaları ve cihazları bağla',
  },
  'Friends': {'fr': 'Amis', 'es': 'Amigos', 'tr': 'Arkadaşlar'},
  'Your support squad': {
    'fr': 'Votre cercle de soutien',
    'es': 'Tu grupo de apoyo',
    'tr': 'Destek ekibiniz',
  },
  'Community': {'fr': 'Communauté', 'es': 'Comunidad', 'tr': 'Topluluk'},
  'Food & fitness inspiration': {
    'fr': 'Inspiration nutrition et forme',
    'es': 'Inspiración de nutrición y ejercicio',
    'tr': 'Beslenme ve fitness ilhamı',
  },
  'Discover': {'fr': 'Découvrir', 'es': 'Descubrir', 'tr': 'Keşfet'},
  'BIL AI Coach': {
    'fr': 'Coach IA BIL',
    'es': 'Coach IA de BIL',
    'tr': 'BIL Yapay Zekâ Koçu',
  },
  'Ask about your body, meals, and training': {
    'fr': 'Posez vos questions sur votre corps, vos repas et vos entraînements',
    'es': 'Pregunta sobre tu cuerpo, comidas y entrenamiento',
    'tr': 'Vücudunuz, öğünleriniz ve antrenmanınız hakkında sorun',
  },
  'One best action': {
    'fr': 'Meilleure action',
    'es': 'Mejor acción',
    'tr': 'En iyi eylem',
  },
  'Why this?': {'fr': 'Pourquoi ?', 'es': '¿Por qué?', 'tr': 'Neden?'},
  'Health & devices': {
    'fr': 'Santé et appareils',
    'es': 'Salud y dispositivos',
    'tr': 'Sağlık ve cihazlar',
  },
  'Connect a trusted source to show real measurements.': {
    'fr': 'Connectez une source fiable pour afficher des mesures réelles.',
    'es': 'Conecta una fuente fiable para mostrar mediciones reales.',
    'tr': 'Gerçek ölçümleri göstermek için güvenilir bir kaynak bağlayın.',
  },
};
