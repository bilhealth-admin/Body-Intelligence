import '../../app/localization/runtime_copy_extended.dart';

part 'web_diary_copy_catalog.dart';
part 'web_diary_copy_more.dart';

abstract final class WebDiaryCopy {
  static final _columnOf = <String, int>{
    for (var i = 0; i < _webOnlyKeys.length; i++) _webOnlyKeys[i]: i,
  };

  static String resolve(String tag, String en, String ar) {
    if (tag == 'en') return en;
    if (tag == 'ar') return ar;

    final web = _webOnlyRows[tag];
    if (web == null) return en;
    final column = _columnOf[en];
    if (column != null) return web[column];

    String shared(String key) => _shared(tag, key) ?? key;
    final unit = shared('g');
    return switch (en) {
      'BIL Diary' => 'BIL · ${shared('Diary')}',
      'BIL email' => 'BIL · ${shared('Email address')}',
      'Daily diary · {value}' => '${shared('Diary')} · {value}',
      '{value} kcal' => '{value} ${shared('kcal')}',
      '{value} g protein' => '${shared('Protein')} · {value} $unit',
      '{value} g carbs' => '${shared('Carbs')} · {value} $unit',
      '{value} g fat' => '${shared('Fat')} · {value} $unit',
      '{value} mL' => '{value} mL',
      _ => _shared(tag, _sharedAliases[en] ?? en) ?? en,
    };
  }

  static String? _shared(String tag, String key) =>
      _commonBaseTranslations[tag]?[key] ??
      ExtendedRuntimeCopy.values[key]?[tag];

  static const _sharedAliases = <String, String>{
    'Could not complete the change.':
        'Could not complete that action safely. Try again.',
    'Existing unit': 'Unit',
    'Snacks': 'Snack',
    'Sync diary': 'Sync',
  };

  static const _commonBaseTranslations = <String, Map<String, String>>{
    'fr': {
      'Could not complete that action safely. Try again.':
          'Impossible de terminer cette action en toute sécurité. Réessayez.',
      'Quantity': 'Quantité',
      'Unit': 'Unité',
      'Cancel': 'Annuler',
      'Save': 'Enregistrer',
      'Breakfast': 'Petit-déjeuner',
      'Lunch': 'Déjeuner',
      'Dinner': 'Dîner',
      'Snack': 'Collations',
      'Diary': 'Journal',
      'Email address': 'Adresse e-mail',
      'Previous day': 'Jour précédent',
      'Next day': 'Jour suivant',
      'Today': 'Aujourd’hui',
      'Sync': 'Synchroniser',
      'Meal': 'Repas',
      'Search': 'Rechercher',
      'Edit quantity': 'Modifier la quantité',
      'Restore': 'Restaurer',
      'Language': 'Langue',
      'Protein': 'Protéines',
      'Carbs': 'Glucides',
      'Fat': 'Lipides',
      'g': 'g',
      'kcal': 'kcal',
      'Water': 'Eau',
      'No activity logged': 'Aucune activité enregistrée',
    },
    'es': {
      'Could not complete that action safely. Try again.':
          'No se pudo completar la acción de forma segura. Vuelve a intentarlo.',
      'Quantity': 'Cantidad',
      'Unit': 'Unidad',
      'Cancel': 'Cancelar',
      'Save': 'Guardar',
      'Breakfast': 'Desayuno',
      'Lunch': 'Almuerzo',
      'Dinner': 'Cena',
      'Snack': 'Tentempiés',
      'Diary': 'Diario',
      'Email address': 'Dirección de correo',
      'Previous day': 'Día anterior',
      'Next day': 'Día siguiente',
      'Today': 'Hoy',
      'Sync': 'Sincronizar',
      'Meal': 'Comida',
      'Search': 'Buscar',
      'Edit quantity': 'Editar cantidad',
      'Restore': 'Restaurar',
      'Language': 'Idioma',
      'Protein': 'Proteínas',
      'Carbs': 'Carbohidratos',
      'Fat': 'Grasas',
      'g': 'g',
      'kcal': 'kcal',
      'Water': 'Agua',
      'No activity logged': 'No hay actividad registrada',
    },
    'tr': {
      'Could not complete that action safely. Try again.':
          'İşlem güvenli biçimde tamamlanamadı. Yeniden dene.',
      'Quantity': 'Miktar',
      'Unit': 'Birim',
      'Cancel': 'İptal',
      'Save': 'Kaydet',
      'Breakfast': 'Kahvaltı',
      'Lunch': 'Öğle yemeği',
      'Dinner': 'Akşam yemeği',
      'Snack': 'Ara öğünler',
      'Diary': 'Günlük',
      'Email address': 'E-posta adresi',
      'Previous day': 'Önceki gün',
      'Next day': 'Sonraki gün',
      'Today': 'Bugün',
      'Sync': 'Eşitle',
      'Meal': 'Öğün',
      'Search': 'Ara',
      'Edit quantity': 'Miktarı düzenle',
      'Restore': 'Geri yükle',
      'Language': 'Dil',
      'Protein': 'Protein',
      'Carbs': 'Karbonhidrat',
      'Fat': 'Yağ',
      'g': 'g',
      'kcal': 'kcal',
      'Water': 'Su',
      'No activity logged': 'Kayıtlı etkinlik yok',
    },
  };
}
