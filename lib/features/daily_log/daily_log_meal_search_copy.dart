part of 'daily_log_page.dart';

const _mealEntryCopy = <String, Map<String, String>>{
  'en': {
    'usualMeals':
        'Your usual meals — nothing is added without your confirmation',
    'logged': 'Logged',
    'times': 'times',
    'add': 'Add',
    'searchDetail': 'Search English, Arabic, keyword, or barcode',
    'searchFoods': 'Search foods',
    'startSearch': 'Start typing a food name or scan its barcode.',
    'favorites': 'Favorites',
    'recent': 'Recently used',
    'popular': 'Most popular',
    'servingSize': 'Serving size',
    'servings': 'Servings',
    'time': 'Time',
    'meal': 'Meal',
    'carbs': 'Carbs',
    'fat': 'Fat',
    'protein': 'Protein',
    'didYouMean': 'Did you mean:',
    'noResult': 'No match yet. Try a broader name, brand, or barcode.',
    'openFoodLibrary': 'No result after correction. Open the food catalog.',
    'mealPhoto': 'Meal photo',
    'voiceInput': 'Voice input',
    'barcode': 'Barcode',
    'quickAdd': 'Quick add',
    'barcodeScan': 'Barcode scan',
    'voiceLog': 'Voice log',
    'mealScan': 'Meal scan',
    'chooseServing': 'Choose a serving',
    'removeFavorite': 'Remove from favorites',
    'verifiedSource': 'Verified nutrition record',
    'unverifiedSource': 'Unverified nutrition record',
    'usdaFoundationSource': 'USDA FoodData Central · Foundation food database',
    'usdaLegacySource': 'USDA FoodData Central · Legacy reference database',
    'saveFavorite': 'Save to favorites',
    'chooseFoodFirst': 'Choose a food before saving.',
  },
  'ar': {
    'usualMeals': 'وجباتك المعتادة — لن تتم الإضافة دون تأكيدك',
    'logged': 'سجلتها',
    'times': 'مرات',
    'add': 'أضف',
    'searchDetail': 'ابحث بالاسم العربي أو الإنجليزي أو الباركود',
    'searchFoods': 'ابحث عن طعام',
    'startSearch': 'ابدأ بكتابة اسم الطعام أو امسح الباركود.',
    'favorites': 'المفضلة',
    'recent': 'المستخدمة حديثًا',
    'popular': 'الأكثر شيوعًا',
    'servingSize': 'حجم الحصة',
    'servings': 'عدد الحصص',
    'time': 'الوقت',
    'meal': 'الوجبة',
    'carbs': 'الكربوهيدرات',
    'fat': 'الدهون',
    'protein': 'البروتين',
    'didYouMean': 'هل تقصد:',
    'noResult':
        'لا توجد نتيجة مطابقة بعد. جرّب اسمًا أبسط أو علامة تجارية أو باركود.',
    'openFoodLibrary': 'لا نتيجة بعد التصحيح. افتح دليل الأطعمة.',
    'mealPhoto': 'تصوير الوجبة',
    'voiceInput': 'إدخال صوتي',
    'barcode': 'باركود',
    'quickAdd': 'إضافة سريعة',
    'barcodeScan': 'مسح الباركود',
    'voiceLog': 'تسجيل صوتي',
    'mealScan': 'مسح الوجبة',
    'chooseServing': 'اختر الحصة',
    'removeFavorite': 'إزالة من المفضلة',
    'verifiedSource': 'سجل تغذية موثّق',
    'unverifiedSource': 'سجل تغذية غير موثّق',
    'usdaFoundationSource': 'USDA FoodData Central · قاعدة الأغذية الأساسية',
    'usdaLegacySource': 'USDA FoodData Central · قاعدة المراجع القديمة',
    'saveFavorite': 'حفظ في المفضلة',
    'chooseFoodFirst': 'اختر طعامًا قبل حفظ الوجبة.',
  },
  'fr': {
    'usualMeals':
        'Vos repas habituels — rien n’est ajouté sans votre confirmation',
    'logged': 'Enregistré',
    'times': 'fois',
    'add': 'Ajouter',
    'searchDetail': 'Rechercher par nom, mot-clé ou code-barres',
    'searchFoods': 'Rechercher des aliments',
    'startSearch': 'Saisissez un aliment ou scannez son code-barres.',
    'favorites': 'Favoris',
    'recent': 'Utilisés récemment',
    'popular': 'Les plus populaires',
    'servingSize': 'Taille de la portion',
    'servings': 'Portions',
    'time': 'Heure',
    'meal': 'Repas',
    'carbs': 'Glucides',
    'fat': 'Lipides',
    'protein': 'Protéines',
    'didYouMean': 'Vouliez-vous dire :',
    'noResult':
        'Aucun résultat pour le moment. Essayez un nom plus simple, une marque ou un code-barres.',
    'openFoodLibrary':
        'Aucun résultat après correction. Ouvrez le catalogue alimentaire.',
    'mealPhoto': 'Photo du repas',
    'voiceInput': 'Saisie vocale',
    'barcode': 'Code-barres',
    'quickAdd': 'Ajout rapide',
    'barcodeScan': 'Scanner le code',
    'voiceLog': 'Saisie vocale',
    'mealScan': 'Scanner le repas',
    'chooseServing': 'Choisir une portion',
    'removeFavorite': 'Retirer des favoris',
    'usdaFoundationSource':
        'USDA FoodData Central · Base des aliments de référence',
    'usdaLegacySource': 'USDA FoodData Central · Ancienne base de référence',
    'saveFavorite': 'Ajouter aux favoris',
    'chooseFoodFirst': 'Choisissez un aliment avant d’enregistrer le repas.',
  },
  'es': {
    'usualMeals':
        'Tus comidas habituales — no se añade nada sin tu confirmación',
    'logged': 'Registrada',
    'times': 'veces',
    'add': 'Añadir',
    'searchDetail': 'Buscar por nombre, palabra clave o código de barras',
    'searchFoods': 'Buscar alimentos',
    'startSearch': 'Escribe un alimento o escanea su código de barras.',
    'favorites': 'Favoritos',
    'recent': 'Usados recientemente',
    'popular': 'Más populares',
    'servingSize': 'Tamaño de la porción',
    'servings': 'Porciones',
    'time': 'Hora',
    'meal': 'Comida',
    'carbs': 'Carbohidratos',
    'fat': 'Grasas',
    'protein': 'Proteína',
    'didYouMean': 'Quizá quisiste decir:',
    'noResult':
        'Aún no hay coincidencias. Prueba un nombre más simple, una marca o un código de barras.',
    'openFoodLibrary':
        'No hay resultado tras la corrección. Abre el catálogo de alimentos.',
    'mealPhoto': 'Foto de la comida',
    'voiceInput': 'Entrada de voz',
    'barcode': 'Código',
    'quickAdd': 'Añadir rápido',
    'barcodeScan': 'Escanear código',
    'voiceLog': 'Registro por voz',
    'mealScan': 'Escanear comida',
    'chooseServing': 'Elegir una porción',
    'removeFavorite': 'Quitar de favoritos',
    'usdaFoundationSource':
        'USDA FoodData Central · Base de alimentos de referencia',
    'usdaLegacySource': 'USDA FoodData Central · Base de referencia histórica',
    'saveFavorite': 'Guardar en favoritos',
    'chooseFoodFirst': 'Elige un alimento antes de guardar la comida.',
  },
  'tr': {
    'usualMeals': 'Her zamanki öğünlerin — onayın olmadan hiçbir şey eklenmez',
    'logged': 'Kaydedildi',
    'times': 'kez',
    'add': 'Ekle',
    'searchDetail': 'Ad, anahtar kelime veya barkodla ara',
    'searchFoods': 'Yiyecek ara',
    'startSearch': 'Bir yiyecek adı yazın veya barkodunu tarayın.',
    'favorites': 'Favoriler',
    'recent': 'Son kullanılanlar',
    'popular': 'En popüler',
    'servingSize': 'Porsiyon boyutu',
    'servings': 'Porsiyonlar',
    'time': 'Saat',
    'meal': 'Öğün',
    'carbs': 'Karbonhidrat',
    'fat': 'Yağ',
    'protein': 'Protein',
    'didYouMean': 'Bunu mu demek istediniz:',
    'noResult':
        'Henüz eşleşme yok. Daha sade bir ad, marka veya barkod deneyin.',
    'openFoodLibrary': 'Düzeltmeden sonra sonuç yok. Gıda kataloğunu açın.',
    'mealPhoto': 'Öğün fotoğrafı',
    'voiceInput': 'Sesli giriş',
    'barcode': 'Barkod',
    'quickAdd': 'Hızlı ekle',
    'barcodeScan': 'Barkod tara',
    'voiceLog': 'Sesli kayıt',
    'mealScan': 'Öğün tara',
    'chooseServing': 'Porsiyon seçin',
    'removeFavorite': 'Favorilerden kaldır',
    'usdaFoundationSource': 'USDA FoodData Central · Temel gıda veritabanı',
    'usdaLegacySource': 'USDA FoodData Central · Eski referans veritabanı',
    'saveFavorite': 'Favorilere kaydet',
    'chooseFoodFirst': 'Öğünü kaydetmeden önce bir yiyecek seçin.',
  },
};

/// Testable localization boundary shared by Search and Add Food.
String dailyLogMealCopyForLocale(String key, String localeTag) {
  final english = _mealEntryCopy['en']?[key] ?? key;
  final language = localeTag.split('-').first;
  return _mealEntryCopy[localeTag]?[key] ??
      _mealEntryCopy[language]?[key] ??
      RuntimeCopy.resolve(english, localeTag) ??
      english;
}

/// True only when the copy is explicitly authored for this locale. This
/// separates a legitimate shared term (for example, "Protein" in Turkish)
/// from an accidental English fallback.
bool dailyLogMealHasReviewedCopy(String key, String localeTag) {
  if (localeTag == 'en') return _mealEntryCopy['en']?.containsKey(key) == true;
  final language = localeTag.split('-').first;
  if (_mealEntryCopy[localeTag]?.containsKey(key) == true ||
      _mealEntryCopy[language]?.containsKey(key) == true) {
    return true;
  }
  final english = _mealEntryCopy['en']?[key];
  return english != null && RuntimeCopy.resolve(english, localeTag) != null;
}
