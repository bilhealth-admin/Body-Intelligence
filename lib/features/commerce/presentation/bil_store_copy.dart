import 'bil_store_photo_features_copy.dart';
import '../../../app/localization/runtime_copy.dart';
import 'bil_store_recovery_copy.dart';
import 'bil_play_license_copy.dart';
import 'bil_store_terminal_copy.dart';

part 'bil_store_extended_offer_copy.dart';

abstract final class BilStoreCopy {
  static const _runtimeFallbackSource = <String, String>{
    'legal_terms': 'Terms of Use',
    'legal_privacy': 'Privacy Policy',
    'premium_store_title': 'Know your body. Progress intelligently.',
    'premium_detail': 'No ads',
    'premium_ai_detail': 'BIL Free + every paid feature + AI Coach',
    // Keep the legacy lookup key; its localized display values cover all videos.
    'premium_benefit_workouts': '300+ home workout videos',
    'premium_benefit_community': 'Friends and requests',
    'premium_benefit_messages': 'Messages',
    'boost_detail': 'Global multilingual voice',
  };

  static const catalogs = <String, Map<String, String>>{
    'en': {
      'purchase_confirmation_pending':
          'Waiting for purchase confirmation. Do not purchase again. You can continue verification.',
      'legal_terms': 'Terms of Use',
      'legal_privacy': 'Privacy Policy',
      'free': 'Free',
      'plans': 'Plans',
      'premium_store_title': 'Know your body. Go further.',
      'premium_store_eyebrow': 'Plans',
      'premium_store_subtitle': 'Price from the store',
      'current_plan': 'Current plan',
      'free_detail': 'Core tracking and daily tools',
      'premium_detail': 'More insights. No ads.',
      'premium_ai_detail': 'BIL Free + every paid feature + AI Coach',
      'boost_eyebrow': 'YOUR COACH. YOUR PLAN. EVERY DAY.',
      'boost_detail':
          'BIL AI Coach supports multiple languages and works beside you as a training and nutrition partner.',
      'free_benefit_1': 'Food, water and weight tracking',
      'free_benefit_2': 'Core nutrition insights',
      'free_benefit_3': 'Local progress analytics',
      'free_benefit_4': 'Export your own data',
      'free_benefit_5': 'Watch and health sync',
      'premium_benefit_1': 'Everything included in BIL Free',
      'premium_benefit_2': 'No ads',
      'premium_benefit_3': 'Personalized Meal Planner',
      'premium_benefit_barcode': 'Scan food barcode',
      'premium_benefit_dashboard': 'Macro and nutrient trends',
      'premium_benefit_recipes': '1,500 recipes',
      'premium_benefit_workouts': '300+ workout videos',
      'premium_benefit_strength_plans':
          '100+ video-guided weight-training plans',
      'premium_benefit_meal_plan': 'Personal weekly meal plan',
      'premium_benefit_programs': 'Goal-based nutrition pathways',
      'premium_benefit_reports': 'Weekly trends and comparisons',
      'premium_benefit_fasting': 'Live fasting timer',
      'premium_benefit_sleep': 'Sleep trends',
      'premium_benefit_body': 'Detailed body profile',
      'premium_benefit_4': 'Connected health',
      'premium_benefit_5': 'Custom calories and macros',
      'premium_benefit_fitness_devices':
          'Compatible fitness device connections',
      'premium_benefit_community': 'Friends and requests',
      'premium_benefit_messages': 'Private messages',
      'premium_benefit_trial': '7-day trial includes 1,000 AI tokens',
      'ai_benefit_1': 'Everything included in BIL Premium',
      'ai_benefit_2': 'Advanced personalized AI Coach',
      'ai_benefit_3': 'Global multilingual voice',
      'ai_benefit_4': '2,500 AI tokens each week, up to 10,000 each month',
      'ai_benefit_community': 'Community, friends, and private messaging',
      'ai_benefit_trial': '7-day trial includes 1,000 AI tokens',
      'boost_benefit_1': '2,500 BIL AI Coach tokens',
      'boost_benefit_2': 'Daily, weekly, and monthly plans for your goal',
      'boost_benefit_3':
          'A training and nutrition partner that follows your progress',
      'boost_benefit_4': 'One-time purchase',
      'boost_benefit_5': 'Tokens stack and never expire',
      'premium': 'Premium',
      'premium_ai_coach': 'Premium AI Coach',
      'ai_boost': 'BIL AI Boost',
      'monthly': 'Monthly',
      'annual': 'Annual',
      'billed_monthly': 'Billed monthly',
      'billed_annually': 'Billed annually',
      'twelve_monthly_payments': '12 monthly payments',
      'monthly_equivalent': 'Monthly equivalent',
      'per_month': 'per month',
      'save': 'Save',
      'versus_monthly': 'versus 12 monthly payments',
      'trial': 'Free trial',
      'trial_7_days': '7 days free',
      'start_7_day_trial': 'Start a 7-day free trial',
      'trial_renews_monthly':
          'Then {price} per month. Renews automatically until canceled.',
      'trial_renews_annually':
          'Then {price} per year. Renews automatically until canceled.',
      'continue': 'Continue',
      'restore': 'Restore purchases',
      'restore_checking': 'Checking purchase history…',
      'restore_checked': 'Purchase history checked securely.',
      'restore_verified': 'Your verified purchase was restored.',
      'restore_none': 'No restorable purchases were found for this account.',
      'restore_sign_in': 'Sign in before restoring purchases.',
      'restore_failed': 'Purchases could not be restored. Try again.',
      'restore_verification_failed':
          'We found a previous store purchase, but it could not be verified yet. No new purchase was made. Try restoring again later.',
      'restore_timeout': 'The store did not respond. Try again.',
      'manage': 'Manage subscription',
      'view_all_features': 'View all features',
      'show_fewer_features': 'Show fewer features',
      'store_loading': 'Loading price from the store…',
      'store_unavailable': 'Price unavailable on this device',
      'purchase_catalog_changed':
          'The store offer changed or is unavailable. Review the refreshed plans before trying again. No purchase was started.',
      'purchase_error':
          'The store could not complete this request. Try again later.',
      'purchase_in_progress': 'Processing your purchase…',
      'purchase_reconciliation_pending':
          'Checking a previous store transaction. No new purchase was started.',
      'purchase_reconciliation_failed':
          'A previous store transaction needs verification. No new purchase was made. Try Restore purchases again later.',
      'purchase_verified': 'Purchase verified.',
      'ads_consent': 'Choose whether BIL may show contextual ads.',
    },
    'ar': {
      'purchase_confirmation_pending':
          'بانتظار تأكيد الشراء. لا تشترِ مرة أخرى. يمكنك متابعة التحقق.',
      'legal_terms': 'شروط الاستخدام',
      'legal_privacy': 'سياسة الخصوصية',
      'free': 'مجاني',
      'plans': 'الخطط',
      'premium_store_title': 'افهم جسمك. تقدّم.',
      'premium_store_eyebrow': 'عضوية BIL',
      'premium_store_subtitle': 'السعر الفعلي من المتجر',
      'current_plan': 'خطتك الحالية',
      'free_detail': 'التسجيل الأساسي وأدواتك اليومية',
      'premium_detail': 'مزايا متقدمة بلا إعلانات',
      'premium_ai_detail': 'كل مزايا BIL المجانية والمدفوعة + مدرب AI',
      'boost_eyebrow': 'مدربك. خطتك. كل يوم.',
      'boost_detail':
          'يدعم مدرب BIL الذكي لغات متعددة ويعمل معك كشريك في التمرين والتغذية.',
      'free_benefit_1': 'تسجيل الطعام والماء والوزن',
      'free_benefit_2': 'أساسيات وتحليلات التغذية',
      'free_benefit_3': 'تحليلات التقدم المحلية',
      'free_benefit_4': 'تصدير بياناتك',
      'free_benefit_5': 'مزامنة الساعة والصحة',
      'premium_benefit_1': 'كل ما في الخطة المجانية',
      'premium_benefit_2': 'بدون إعلانات',
      'premium_benefit_3': 'مخطط وجبات شخصي',
      'premium_benefit_barcode': 'ماسح باركود الطعام',
      'premium_benefit_dashboard': 'دوائر المغذيات وصحة القلب والأهداف المخصصة',
      'premium_benefit_recipes': '1,500 وصفة مع القيم الغذائية',
      'premium_benefit_workouts': 'أكثر من 300 فيديو تمارين',
      'premium_benefit_strength_plans':
          'أكثر من 100 خطة تمارين رفع أثقال بالفيديو',
      'premium_benefit_meal_plan': 'خطة وجبات أسبوعية شخصية',
      'premium_benefit_programs': 'مسارات تغذية مبنية على هدفك',
      'premium_benefit_reports': 'تقارير ومقارنات أسبوعية متقدمة',
      'premium_benefit_fasting': 'مؤقت صيام متقطع مباشر',
      'premium_benefit_sleep': 'اتجاهات ورؤى النوم',
      'premium_benefit_body': 'قياسات الجسم وملف التركيب المفصل',
      'premium_benefit_4': 'ربط المصادر الصحية',
      'premium_benefit_5': 'سعرات ومغذيات كبرى مخصصة',
      'premium_benefit_fitness_devices': 'اتصالات أجهزة اللياقة المتوافقة',
      'premium_benefit_community': 'الأصدقاء والطلبات',
      'premium_benefit_messages': 'الرسائل الخاصة',
      'premium_benefit_trial': 'تجربة 7 أيام تشمل 1,000 توكن AI',
      'ai_benefit_1': 'كل مزايا BIL Premium مشمولة',
      'ai_benefit_2': 'مدرب AI شخصي متقدم',
      'ai_benefit_3': 'صوت عالمي متعدد اللغات',
      'ai_benefit_4': '2,500 توكن AI أسبوعيًا، وبحد 10,000 شهريًا',
      'ai_benefit_community': 'المجتمع والأصدقاء والمراسلة الخاصة',
      'ai_benefit_trial': 'تجربة 7 أيام تشمل 1,000 توكن AI',
      'boost_benefit_1': '2,500 توكن لمدرب BIL الذكي',
      'boost_benefit_2': 'خطط يومية وأسبوعية وشهرية حسب هدفك',
      'boost_benefit_3': 'شريك للتمرين والدايت يتابع تقدمك',
      'boost_benefit_4': 'شراء لمرة واحدة',
      'boost_benefit_5': 'يتراكم الرصيد ولا تنتهي صلاحيته',
      'premium': 'Premium',
      'premium_ai_coach': 'Premium AI Coach',
      'ai_boost': 'BIL AI Boost',
      'monthly': 'شهري',
      'annual': 'سنوي',
      'billed_monthly': 'تُدفع شهريًا',
      'billed_annually': 'تُدفع سنويًا',
      'twelve_monthly_payments': 'إجمالي 12 دفعة شهرية',
      'monthly_equivalent': 'المكافئ الشهري',
      'per_month': 'شهريًا',
      'save': 'وفّر',
      'versus_monthly': 'مقارنةً بـ12 دفعة شهرية',
      'trial': 'تجربة مجانية',
      'trial_7_days': '7 أيام مجانًا',
      'start_7_day_trial': 'ابدأ تجربة مجانية لمدة 7 أيام',
      'trial_renews_monthly': 'ثم {price} شهريًا. يتجدد تلقائيًا حتى الإلغاء.',
      'trial_renews_annually': 'ثم {price} سنويًا. يتجدد تلقائيًا حتى الإلغاء.',
      'continue': 'متابعة',
      'restore': 'استعادة المشتريات',
      'restore_checking': 'جارٍ التحقق من سجل المشتريات…',
      'restore_checked': 'تم التحقق من سجل المشتريات بأمان.',
      'restore_verified': 'تمت استعادة مشترياتك الموثّقة.',
      'restore_none': 'لم يتم العثور على مشتريات قابلة للاستعادة لهذا الحساب.',
      'restore_sign_in': 'سجّل الدخول قبل استعادة المشتريات.',
      'restore_failed': 'تعذرت استعادة المشتريات. حاول مرة أخرى.',
      'restore_verification_failed':
          'عثرنا على عملية شراء سابقة من المتجر، لكن تعذّر التحقق منها الآن. لم تُجرَ عملية شراء جديدة. حاول الاستعادة لاحقًا.',
      'restore_timeout': 'لم يستجب المتجر. حاول مرة أخرى.',
      'manage': 'إدارة الاشتراك',
      'view_all_features': 'عرض كل المزايا',
      'show_fewer_features': 'عرض مزايا أقل',
      'store_loading': 'جارٍ تحميل السعر من المتجر…',
      'store_unavailable': 'السعر غير متاح على هذا الجهاز',
      'purchase_catalog_changed':
          'تغيّر عرض المتجر أو أصبح غير متاح. راجع الخطط المحدّثة قبل المحاولة مجددًا. لم تبدأ أي عملية شراء.',
      'purchase_error': 'تعذر إكمال الطلب من المتجر. يمكنك المحاولة لاحقًا.',
      'purchase_in_progress': 'جارٍ معالجة عملية الشراء…',
      'purchase_reconciliation_pending':
          'جارٍ التحقق من عملية سابقة من المتجر. لم تبدأ عملية شراء جديدة.',
      'purchase_reconciliation_failed':
          'هناك عملية سابقة من المتجر تحتاج إلى تحقق. لم تُجرَ عملية شراء جديدة. حاول استعادة المشتريات لاحقًا.',
      'purchase_verified': 'تم التحقق من الشراء.',
      'ads_consent': 'اختر ما إذا كان بإمكان BIL عرض إعلانات سياقية.',
    },
    'fr': {
      'purchase_confirmation_pending':
          'En attente de confirmation de l’achat. Ne rachetez pas. Vous pouvez poursuivre la vérification.',
      'legal_terms': 'Conditions d’utilisation',
      'legal_privacy': 'Politique de confidentialité',
      'free': 'Gratuit',
      'plans': 'Forfaits',
      'premium_store_title': 'Votre corps. Vos progrès.',
      'premium_store_eyebrow': 'Forfaits',
      'premium_store_subtitle': 'Prix fourni par la boutique',
      'current_plan': 'Forfait actuel',
      'free_detail': 'Suivi essentiel et outils quotidiens',
      'premium_detail': 'Plus d’analyses, sans publicité',
      'premium_ai_detail':
          'BIL Gratuit + toutes les fonctions payantes + AI Coach',
      'boost_eyebrow': 'VOTRE COACH. VOTRE PLAN. CHAQUE JOUR.',
      'boost_detail':
          'BIL AI Coach prend en charge plusieurs langues et vous accompagne comme partenaire d’entraînement et de nutrition.',
      'premium': 'Premium',
      'premium_ai_coach': 'Premium AI Coach',
      'ai_boost': 'BIL AI Boost',
      'free_benefit_1': 'Suivi des aliments, de l’eau et du poids',
      'free_benefit_2': 'Analyses nutritionnelles essentielles',
      'free_benefit_3': 'Analyses locales de progression',
      'free_benefit_4': 'Exportez vos propres données',
      'free_benefit_5': 'Synchronisation montre et santé',
      'premium_benefit_1': 'Tout ce qui est inclus dans BIL Gratuit',
      'premium_benefit_2': 'Sans publicité',
      'premium_benefit_3': 'Planificateur de repas personnalisé',
      'premium_benefit_barcode': 'Scanner les codes-barres alimentaires',
      'premium_benefit_dashboard':
          'Cercles des nutriments et de la santé cardiaque, objectifs personnalisés',
      'premium_benefit_recipes':
          '1 500 recettes avec informations nutritionnelles',
      'premium_benefit_workouts': 'Plus de 300 vidéos d’entraînement',
      'premium_benefit_strength_plans':
          'Plus de 100 programmes de musculation guidés en vidéo',
      'premium_benefit_meal_plan': 'Plan de repas hebdomadaire personnalisé',
      'premium_benefit_programs': 'Parcours nutritionnels selon vos objectifs',
      'premium_benefit_reports': 'Rapports et comparaisons hebdomadaires',
      'premium_benefit_fasting': 'Minuteur de jeûne intermittent en direct',
      'premium_benefit_sleep': 'Tendances et analyses du sommeil',
      'premium_benefit_body': 'Mesures et profil corporel détaillés',
      'premium_benefit_4': 'Santé connectée',
      'premium_benefit_5': 'Calories et macros personnalisées',
      'premium_benefit_fitness_devices':
          'Connexions aux appareils de fitness compatibles',
      'premium_benefit_community': 'Amis et demandes',
      'premium_benefit_messages': 'Messagerie privée',
      'premium_benefit_trial': 'Essai de 7 jours avec 1 000 jetons AI',
      'ai_benefit_1': 'Tout ce qui est inclus dans BIL Premium',
      'ai_benefit_2': 'AI Coach personnalisé avancé',
      'ai_benefit_3': 'Voix mondiale multilingue',
      'ai_benefit_4': '2 500 jetons AI par semaine, jusqu’à 10 000 par mois',
      'ai_benefit_community': 'Communauté, amis et messagerie privée',
      'ai_benefit_trial': 'Essai de 7 jours avec 1 000 jetons AI',
      'boost_benefit_1': '2 500 jetons BIL AI Coach',
      'boost_benefit_2':
          'Programmes quotidiens, hebdomadaires et mensuels selon votre objectif',
      'boost_benefit_3':
          'Un partenaire d’entraînement et de nutrition qui suit vos progrès',
      'boost_benefit_4': 'Achat unique',
      'boost_benefit_5': 'Les jetons se cumulent et n’expirent jamais',
      'monthly': 'Mensuel',
      'annual': 'Annuel',
      'billed_monthly': 'Facturé mensuellement',
      'billed_annually': 'Facturé annuellement',
      'twelve_monthly_payments': '12 paiements mensuels',
      'monthly_equivalent': 'Équivalent mensuel',
      'per_month': 'par mois',
      'save': 'Économisez',
      'versus_monthly': 'par rapport à 12 paiements mensuels',
      'trial': 'Essai gratuit',
      'trial_7_days': '7 jours gratuits',
      'start_7_day_trial': 'Commencer un essai gratuit de 7 jours',
      'trial_renews_monthly':
          'Puis {price} par mois. Renouvellement automatique jusqu’à résiliation.',
      'trial_renews_annually':
          'Puis {price} par an. Renouvellement automatique jusqu’à résiliation.',
      'continue': 'Continuer',
      'restore': 'Restaurer les achats',
      'restore_checking': 'Vérification de l’historique des achats…',
      'restore_checked': 'Historique des achats vérifié en toute sécurité.',
      'restore_verified': 'Votre achat vérifié a été restauré.',
      'restore_none': 'Aucun achat restaurable trouvé pour ce compte.',
      'restore_sign_in': 'Connectez-vous avant de restaurer les achats.',
      'restore_failed': 'Impossible de restaurer les achats. Réessayez.',
      'restore_verification_failed':
          'Un achat antérieur a été trouvé dans la boutique, mais sa vérification est impossible pour le moment. Aucun nouvel achat n’a été effectué. Réessayez la restauration plus tard.',
      'restore_timeout': 'La boutique ne répond pas. Réessayez.',
      'manage': 'Gérer l’abonnement',
      'view_all_features': 'Voir toutes les fonctionnalités',
      'show_fewer_features': 'Afficher moins de fonctionnalités',
      'store_loading': 'Chargement du prix depuis la boutique…',
      'store_unavailable': 'Prix indisponible sur cet appareil',
      'purchase_catalog_changed':
          'L’offre a changé ou n’est plus disponible. Vérifiez les offres actualisées avant de réessayer. Aucun achat n’a été lancé.',
      'purchase_error':
          'La boutique n’a pas pu traiter cette demande. Réessayez plus tard.',
      'purchase_in_progress': 'Traitement de votre achat…',
      'purchase_reconciliation_pending':
          'Vérification d’une transaction antérieure de la boutique. Aucun nouvel achat n’a été lancé.',
      'purchase_reconciliation_failed':
          'Une transaction antérieure de la boutique doit être vérifiée. Aucun nouvel achat n’a été effectué. Réessayez de restaurer vos achats plus tard.',
      'purchase_verified': 'Achat vérifié.',
      'ads_consent':
          'Choisissez si BIL peut afficher des publicités contextuelles.',
    },
    'es': {
      'purchase_confirmation_pending':
          'Esperando la confirmación de la compra. No compres de nuevo. Puedes continuar la verificación.',
      'legal_terms': 'Términos de uso',
      'legal_privacy': 'Política de privacidad',
      'free': 'Gratis',
      'plans': 'Planes',
      'premium_store_title': 'Conoce tu cuerpo. Avanza.',
      'premium_store_eyebrow': 'Planes',
      'premium_store_subtitle': 'Precio de la tienda',
      'current_plan': 'Plan actual',
      'free_detail': 'Seguimiento esencial y herramientas diarias',
      'premium_detail': 'Más análisis, sin anuncios',
      'premium_ai_detail':
          'BIL Gratis + todas las funciones de pago + AI Coach',
      'boost_eyebrow': 'TU COACH. TU PLAN. CADA DÍA.',
      'boost_detail':
          'BIL AI Coach admite varios idiomas y trabaja contigo como compañero de entrenamiento y nutrición.',
      'premium': 'Premium',
      'premium_ai_coach': 'Premium AI Coach',
      'ai_boost': 'BIL AI Boost',
      'free_benefit_1': 'Seguimiento de comida, agua y peso',
      'free_benefit_2': 'Información nutricional esencial',
      'free_benefit_3': 'Análisis local del progreso',
      'free_benefit_4': 'Exporta tus propios datos',
      'free_benefit_5': 'Sincronización de reloj y salud',
      'premium_benefit_1': 'Todo lo incluido en BIL Gratis',
      'premium_benefit_2': 'Sin anuncios',
      'premium_benefit_3': 'Planificador de comidas personalizado',
      'premium_benefit_barcode': 'Escáner de códigos de alimentos',
      'premium_benefit_dashboard':
          'Círculos de nutrientes y salud cardíaca con objetivos personalizados',
      'premium_benefit_recipes': '1.500 recetas con información nutricional',
      'premium_benefit_workouts': 'Más de 300 vídeos de entrenamiento',
      'premium_benefit_strength_plans':
          'Más de 100 planes de pesas guiados en vídeo',
      'premium_benefit_meal_plan': 'Plan semanal de comidas personalizado',
      'premium_benefit_programs': 'Rutas nutricionales según tus objetivos',
      'premium_benefit_reports': 'Informes y comparaciones semanales',
      'premium_benefit_fasting': 'Temporizador de ayuno intermitente en vivo',
      'premium_benefit_sleep': 'Tendencias y análisis del sueño',
      'premium_benefit_body': 'Medidas y perfil corporal detallados',
      'premium_benefit_4': 'Salud conectada',
      'premium_benefit_5': 'Calorías y macros personalizadas',
      'premium_benefit_fitness_devices':
          'Conexiones con dispositivos de fitness compatibles',
      'premium_benefit_community': 'Amigos y solicitudes',
      'premium_benefit_messages': 'Mensajes privados',
      'premium_benefit_trial': 'Prueba de 7 días con 1.000 tokens AI',
      'ai_benefit_1': 'Todo lo incluido en BIL Premium',
      'ai_benefit_2': 'AI Coach personalizado avanzado',
      'ai_benefit_3': 'Voz global multilingüe',
      'ai_benefit_4': '2.500 tokens AI por semana, hasta 10.000 al mes',
      'ai_benefit_community': 'Comunidad, amigos y mensajería privada',
      'ai_benefit_trial': 'Prueba de 7 días con 1.000 tokens AI',
      'boost_benefit_1': '2.500 tokens de BIL AI Coach',
      'boost_benefit_2':
          'Planes diarios, semanales y mensuales para tu objetivo',
      'boost_benefit_3':
          'Un compañero de entrenamiento y nutrición que sigue tu progreso',
      'boost_benefit_4': 'Compra única',
      'boost_benefit_5': 'Los tokens se acumulan y nunca caducan',
      'monthly': 'Mensual',
      'annual': 'Anual',
      'billed_monthly': 'Facturado mensualmente',
      'billed_annually': 'Facturado anualmente',
      'twelve_monthly_payments': '12 pagos mensuales',
      'monthly_equivalent': 'Equivalente mensual',
      'per_month': 'al mes',
      'save': 'Ahorra',
      'versus_monthly': 'frente a 12 pagos mensuales',
      'trial': 'Prueba gratuita',
      'trial_7_days': '7 días gratis',
      'start_7_day_trial': 'Iniciar una prueba gratuita de 7 días',
      'trial_renews_monthly':
          'Después, {price} al mes. Se renueva automáticamente hasta que canceles.',
      'trial_renews_annually':
          'Después, {price} al año. Se renueva automáticamente hasta que canceles.',
      'continue': 'Continuar',
      'restore': 'Restaurar compras',
      'restore_checking': 'Comprobando el historial de compras…',
      'restore_checked': 'Historial de compras comprobado de forma segura.',
      'restore_verified': 'Se restauró tu compra verificada.',
      'restore_none':
          'No se encontraron compras restaurables para esta cuenta.',
      'restore_sign_in': 'Inicia sesión antes de restaurar compras.',
      'restore_failed':
          'No se pudieron restaurar las compras. Inténtalo de nuevo.',
      'restore_verification_failed':
          'Encontramos una compra anterior de la tienda, pero no se pudo verificar aún. No se realizó ninguna compra nueva. Intenta restaurar de nuevo más tarde.',
      'restore_timeout': 'La tienda no respondió. Inténtalo de nuevo.',
      'manage': 'Gestionar suscripción',
      'view_all_features': 'Ver todas las funciones',
      'show_fewer_features': 'Mostrar menos funciones',
      'store_loading': 'Cargando el precio desde la tienda…',
      'store_unavailable': 'Precio no disponible en este dispositivo',
      'purchase_catalog_changed':
          'La oferta cambió o ya no está disponible. Revisa los planes actualizados antes de reintentar. No se inició ninguna compra.',
      'purchase_error':
          'La tienda no pudo completar la solicitud. Inténtalo más tarde.',
      'purchase_in_progress': 'Procesando tu compra…',
      'purchase_reconciliation_pending':
          'Comprobando una transacción anterior de la tienda. No se inició ninguna compra nueva.',
      'purchase_reconciliation_failed':
          'Una transacción anterior de la tienda necesita verificación. No se realizó ninguna compra nueva. Intenta restaurar las compras más tarde.',
      'purchase_verified': 'Compra verificada.',
      'ads_consent': 'Elige si BIL puede mostrar anuncios contextuales.',
    },
    'tr': {
      'purchase_confirmation_pending':
          'Satın alma onayı bekleniyor. Tekrar satın almayın. Doğrulamaya devam edebilirsiniz.',
      'legal_terms': 'Kullanım Koşulları',
      'legal_privacy': 'Gizlilik Politikası',
      'free': 'Ücretsiz',
      'plans': 'Planlar',
      'premium_store_title': 'Vücudunu tanı. İlerle.',
      'premium_store_eyebrow': 'Planlar',
      'premium_store_subtitle': 'Mağazadaki fiyat',
      'current_plan': 'Mevcut plan',
      'free_detail': 'Temel takip ve günlük araçlar',
      'premium_detail': 'Daha fazla analiz, reklamsız',
      'premium_ai_detail': 'BIL Ücretsiz + tüm ücretli özellikler + AI Coach',
      'boost_eyebrow': 'KOÇUNUZ. PLANINIZ. HER GÜN.',
      'boost_detail':
          'BIL AI Coach birden fazla dili destekler ve antrenman ile beslenme ortağınız olarak yanınızda çalışır.',
      'premium': 'Premium',
      'premium_ai_coach': 'Premium AI Coach',
      'ai_boost': 'BIL AI Boost',
      'free_benefit_1': 'Yemek, su ve kilo takibi',
      'free_benefit_2': 'Temel beslenme bilgileri',
      'free_benefit_3': 'Yerel ilerleme analizi',
      'free_benefit_4': 'Kendi verilerinizi dışa aktarın',
      'free_benefit_5': 'Saat ve sağlık eşitleme',
      'premium_benefit_1': 'BIL Ücretsiz’deki her şey',
      'premium_benefit_2': 'Reklamsız',
      'premium_benefit_3': 'Kişiselleştirilmiş Öğün Planlayıcı',
      'premium_benefit_barcode': 'Yiyecek barkodu tarayıcısı',
      'premium_benefit_dashboard':
          'Besin ve kalp sağlığı halkaları ile özel hedefler',
      'premium_benefit_recipes': 'Besin değerleriyle 1.500 tarif',
      'premium_benefit_workouts': '300+ antrenman videosu',
      'premium_benefit_strength_plans':
          '100+ video rehberli ağırlık antrenmanı planı',
      'premium_benefit_meal_plan': 'Kişisel haftalık öğün planı',
      'premium_benefit_programs': 'Hedefe dayalı beslenme yolları',
      'premium_benefit_reports': 'Haftalık raporlar ve karşılaştırmalar',
      'premium_benefit_fasting': 'Canlı aralıklı oruç zamanlayıcısı',
      'premium_benefit_sleep': 'Uyku eğilimleri ve analizleri',
      'premium_benefit_body': 'Ayrıntılı vücut ölçümleri ve profili',
      'premium_benefit_4': 'Bağlı sağlık',
      'premium_benefit_5': 'Özel kaloriler ve makrolar',
      'premium_benefit_fitness_devices': 'Uyumlu fitness cihazı bağlantıları',
      'premium_benefit_community': 'Arkadaşlar ve istekler',
      'premium_benefit_messages': 'Özel mesajlar',
      'premium_benefit_trial': '1.000 AI token içeren 7 günlük deneme',
      'ai_benefit_1': 'BIL Premium’daki her şey',
      'ai_benefit_2': 'Gelişmiş kişisel AI Coach',
      'ai_benefit_3': 'Küresel çok dilli ses',
      'ai_benefit_4': 'Haftada 2.500 AI token, ayda en fazla 10.000',
      'ai_benefit_community': 'Topluluk, arkadaşlar ve özel mesajlaşma',
      'ai_benefit_trial': '1.000 AI token içeren 7 günlük deneme',
      'boost_benefit_1': '2.500 BIL AI Coach tokeni',
      'boost_benefit_2': 'Hedefinize göre günlük, haftalık ve aylık planlar',
      'boost_benefit_3': 'İlerlemenizi takip eden antrenman ve beslenme ortağı',
      'boost_benefit_4': 'Tek seferlik satın alma',
      'boost_benefit_5': 'Tokenler birikir ve asla sona ermez',
      'monthly': 'Aylık',
      'annual': 'Yıllık',
      'billed_monthly': 'Aylık faturalandırılır',
      'billed_annually': 'Yıllık faturalandırılır',
      'twelve_monthly_payments': '12 aylık ödeme',
      'monthly_equivalent': 'Aylık karşılığı',
      'per_month': 'aylık',
      'save': 'Tasarruf',
      'versus_monthly': '12 aylık ödemeye kıyasla',
      'trial': 'Ücretsiz deneme',
      'trial_7_days': '7 gün ücretsiz',
      'start_7_day_trial': '7 günlük ücretsiz denemeyi başlat',
      'trial_renews_monthly':
          'Sonrasında aylık {price}. İptal edilene kadar otomatik yenilenir.',
      'trial_renews_annually':
          'Sonrasında yıllık {price}. İptal edilene kadar otomatik yenilenir.',
      'continue': 'Devam et',
      'restore': 'Satın alımları geri yükle',
      'restore_checking': 'Satın alma geçmişi kontrol ediliyor…',
      'restore_checked': 'Satın alma geçmişi güvenle kontrol edildi.',
      'restore_verified': 'Doğrulanmış satın alımınız geri yüklendi.',
      'restore_none': 'Bu hesap için geri yüklenebilir satın alım bulunamadı.',
      'restore_sign_in': 'Satın alımları geri yüklemeden önce oturum açın.',
      'restore_failed': 'Satın alımlar geri yüklenemedi. Tekrar deneyin.',
      'restore_verification_failed':
          'Önceki bir mağaza satın alımı bulundu, ancak henüz doğrulanamadı. Yeni bir satın alım yapılmadı. Daha sonra yeniden geri yüklemeyi deneyin.',
      'restore_timeout': 'Mağaza yanıt vermedi. Tekrar deneyin.',
      'manage': 'Aboneliği yönet',
      'view_all_features': 'Tüm özellikleri göster',
      'show_fewer_features': 'Daha az özellik göster',
      'store_loading': 'Fiyat mağazadan yükleniyor…',
      'store_unavailable': 'Fiyat bu cihazda kullanılamıyor',
      'purchase_catalog_changed':
          'Teklif değişti veya artık kullanılamıyor. Tekrar denemeden önce güncel planları inceleyin. Satın alma başlatılmadı.',
      'purchase_error':
          'Mağaza bu isteği tamamlayamadı. Daha sonra tekrar deneyin.',
      'purchase_in_progress': 'Satın alma işleminiz işleniyor…',
      'purchase_reconciliation_pending':
          'Önceki bir mağaza işlemi kontrol ediliyor. Yeni bir satın alma başlatılmadı.',
      'purchase_reconciliation_failed':
          'Önceki bir mağaza işlemi doğrulama gerektiriyor. Yeni bir satın alım yapılmadı. Daha sonra satın alımları geri yüklemeyi deneyin.',
      'purchase_verified': 'Satın alma doğrulandı.',
      'ads_consent':
          'BIL’in bağlamsal reklam gösterip gösteremeyeceğini seçin.',
    },
  };

  static const _membershipStatus =
      <String, ({String renewalOff, String gracePeriod})>{
        'en': (
          renewalOff: 'Auto-renewal is off',
          gracePeriod: 'Payment grace period',
        ),
        'ar': (
          renewalOff: 'التجديد التلقائي متوقف',
          gracePeriod: 'مهلة لتسوية الدفع',
        ),
        'fr': (
          renewalOff: 'Le renouvellement automatique est désactivé',
          gracePeriod: 'Délai de grâce de paiement',
        ),
        'es': (
          renewalOff: 'La renovación automática está desactivada',
          gracePeriod: 'Periodo de gracia para el pago',
        ),
        'tr': (
          renewalOff: 'Otomatik yenileme kapalı',
          gracePeriod: 'Ödeme için ek süre',
        ),
        'de': (
          renewalOff: 'Die automatische Verlängerung ist deaktiviert',
          gracePeriod: 'Schonfrist für die Zahlung',
        ),
        'it': (
          renewalOff: 'Il rinnovo automatico è disattivato',
          gracePeriod: 'Periodo di tolleranza per il pagamento',
        ),
        'pt-br': (
          renewalOff: 'A renovação automática está desativada',
          gracePeriod: 'Período de carência para pagamento',
        ),
        'pt-pt': (
          renewalOff: 'A renovação automática está desativada',
          gracePeriod: 'Período de tolerância para pagamento',
        ),
        'ur': (
          renewalOff: 'خودکار تجدید بند ہے',
          gracePeriod: 'ادائیگی کے لیے مہلت',
        ),
        'fa': (
          renewalOff: 'تمدید خودکار خاموش است',
          gracePeriod: 'مهلت پرداخت',
        ),
        'hi': (
          renewalOff: 'अपने-आप नवीनीकरण बंद है',
          gracePeriod: 'भुगतान की अतिरिक्त अवधि',
        ),
        'id': (
          renewalOff: 'Perpanjangan otomatis nonaktif',
          gracePeriod: 'Masa tenggang pembayaran',
        ),
        'ms': (
          renewalOff: 'Pembaharuan automatik dimatikan',
          gracePeriod: 'Tempoh ihsan pembayaran',
        ),
        'ja': (renewalOff: '自動更新はオフです', gracePeriod: '支払いの猶予期間'),
        'ko': (renewalOff: '자동 갱신이 꺼져 있습니다', gracePeriod: '결제 유예 기간'),
        'zh-hans': (renewalOff: '自动续订已关闭', gracePeriod: '付款宽限期'),
        'zh-hant': (renewalOff: '自動續訂已關閉', gracePeriod: '付款寬限期'),
        'ru': (
          renewalOff: 'Автопродление отключено',
          gracePeriod: 'Льготный период для оплаты',
        ),
        'bn': (
          renewalOff: 'স্বয়ংক্রিয় নবায়ন বন্ধ',
          gracePeriod: 'পেমেন্টের অতিরিক্ত সময়',
        ),
        'vi': (
          renewalOff: 'Đã tắt tự động gia hạn',
          gracePeriod: 'Thời gian gia hạn thanh toán',
        ),
        'th': (
          renewalOff: 'ปิดการต่ออายุอัตโนมัติแล้ว',
          gracePeriod: 'ระยะเวลาผ่อนผันการชำระเงิน',
        ),
        'pl': (
          renewalOff: 'Automatyczne odnawianie jest wyłączone',
          gracePeriod: 'Okres prolongaty płatności',
        ),
        'nl': (
          renewalOff: 'Automatische verlenging is uitgeschakeld',
          gracePeriod: 'Respijtperiode voor betaling',
        ),
        'uk': (
          renewalOff: 'Автоподовження вимкнено',
          gracePeriod: 'Пільговий період для оплати',
        ),
      };

  static String membershipStatus(String locale, {required bool inGrace}) {
    final tag = locale.toLowerCase().replaceAll('_', '-');
    final copy =
        _membershipStatus[tag] ??
        _membershipStatus[tag.split('-').first] ??
        _membershipStatus['en']!;
    return inGrace ? copy.gracePeriod : copy.renewalOff;
  }

  static String text(String locale, String key) {
    final photoFeature = BilStorePhotoFeaturesCopy.text(locale, key);
    if (photoFeature != null) return photoFeature;
    if (key == 'premium_ai_coach') return 'Premium AI Coach';
    final normalized = locale.replaceAll('_', '-').toLowerCase();
    final language = normalized.split('-').first;
    final english = catalogs['en']![key] ?? key;
    if (key == 'purchase_catalog_changed') {
      return catalogs[language]?[key] ??
          _catalogChangedCopy[normalized] ??
          _catalogChangedCopy[language] ??
          english;
    }
    if (key == 'purchase_verified') {
      return catalogs[language]?[key] ??
          BilStoreTerminalCopy.text(normalized, key) ??
          english;
    }
    return BilStoreTerminalCopy.text(normalized, key) ??
        BilPlayLicenseCopy.text(normalized, key) ??
        BilStoreRecoveryCopy.text(normalized, key) ??
        catalogs[language]?[key] ??
        _extendedTrialCopy[key]?[normalized] ??
        _extendedTrialCopy[key]?[language] ??
        RuntimeCopy.resolve(_runtimeFallbackSource[key] ?? english, locale) ??
        english;
  }
}
