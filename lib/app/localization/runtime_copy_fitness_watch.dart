import 'bil_locale_policy.dart';

/// Reviewed labels for the compact Dashboard fitness watch and its CTA.
abstract final class FitnessWatchRuntimeCopy {
  static const snapshot = 'Fitness snapshot';
  static const manageSources = 'Manage fitness sources';
  static const linkSource = 'Link a fitness source';
  static const linkFitness = 'Link fitness';
  static const connectFitness = 'Connect fitness';
  static const lastSync = 'Last sync';
  static const lastAttempt = 'Last attempt';
  static const checkingSources = 'Checking sources…';
  static const waitingForData = 'Waiting for data…';

  static const sources = <String>[
    snapshot,
    manageSources,
    linkSource,
    linkFitness,
    connectFitness,
    lastSync,
    lastAttempt,
    checkingSources,
    waitingForData,
  ];
  static const supported = <String>{
    'ar',
    'en',
    'fr',
    'es',
    'tr',
    'de',
    'it',
    'pt-BR',
    'pt-PT',
    'ur',
    'fa',
    'hi',
    'id',
    'ms',
    'ja',
    'ko',
    'zh-Hans',
    'zh-Hant',
    'ru',
    'bn',
    'vi',
    'th',
    'pl',
    'nl',
    'uk',
  };

  static const rows = <String, List<String>>{
    'ar': <String>[
      'ملخص اللياقة',
      'إدارة مصادر اللياقة',
      'ربط مصدر لياقة',
      'ربط اللياقة',
      'ربط اللياقة',
      'آخر مزامنة',
      'آخر محاولة',
      'جارٍ التحقق من المصادر…',
      'بانتظار البيانات…',
    ],
    'en': sources,
    'fr': <String>[
      'Aperçu fitness',
      'Gérer les sources fitness',
      'Associer une source fitness',
      'Associer le fitness',
      'Connecter le fitness',
      'Dernière synchronisation',
      'Dernière tentative',
      'Vérification des sources…',
      'En attente de données…',
    ],
    'es': <String>[
      'Resumen de fitness',
      'Gestionar fuentes de fitness',
      'Vincular una fuente de fitness',
      'Vincular fitness',
      'Conectar fitness',
      'Última sincronización',
      'Último intento',
      'Comprobando fuentes…',
      'Esperando datos…',
    ],
    'tr': <String>[
      'Fitness özeti',
      'Fitness kaynaklarını yönet',
      'Fitness kaynağı bağla',
      'Fitness bağlantısı kur',
      'Fitness bağlantısı kur',
      'Son eşitleme',
      'Son deneme',
      'Kaynaklar kontrol ediliyor…',
      'Veriler bekleniyor…',
    ],
    'de': <String>[
      'Fitnessübersicht',
      'Fitnessquellen verwalten',
      'Fitnessquelle verknüpfen',
      'Fitness verknüpfen',
      'Fitness verbinden',
      'Letzte Synchronisierung',
      'Letzter Versuch',
      'Quellen werden geprüft…',
      'Warten auf Daten…',
    ],
    'it': <String>[
      'Riepilogo fitness',
      'Gestisci fonti fitness',
      'Collega una fonte fitness',
      'Collega fitness',
      'Connetti fitness',
      'Ultima sincronizzazione',
      'Ultimo tentativo',
      'Verifica delle fonti…',
      'In attesa dei dati…',
    ],
    'pt-BR': <String>[
      'Resumo fitness',
      'Gerenciar fontes fitness',
      'Vincular uma fonte fitness',
      'Vincular fitness',
      'Conectar fitness',
      'Última sincronização',
      'Última tentativa',
      'Verificando as fontes…',
      'Aguardando dados…',
    ],
    'pt-PT': <String>[
      'Resumo de fitness',
      'Gerir fontes de fitness',
      'Associar uma fonte de fitness',
      'Associar fitness',
      'Ligar fitness',
      'Última sincronização',
      'Última tentativa',
      'A verificar as fontes…',
      'A aguardar dados…',
    ],
    'ur': <String>[
      'فٹنس خلاصہ',
      'فٹنس ذرائع کا نظم کریں',
      'فٹنس ذریعہ منسلک کریں',
      'فٹنس منسلک کریں',
      'فٹنس جوڑیں',
      'آخری ہم آہنگی',
      'آخری کوشش',
      'ذرائع کی جانچ جاری ہے…',
      'ڈیٹا کا انتظار ہے…',
    ],
    'fa': <String>[
      'خلاصه تناسب اندام',
      'مدیریت منابع تناسب اندام',
      'پیوند منبع تناسب اندام',
      'پیوند تناسب اندام',
      'اتصال تناسب اندام',
      'آخرین همگام‌سازی',
      'آخرین تلاش',
      'در حال بررسی منابع…',
      'در انتظار داده‌ها…',
    ],
    'hi': <String>[
      'फ़िटनेस सारांश',
      'फ़िटनेस स्रोत प्रबंधित करें',
      'फ़िटनेस स्रोत जोड़ें',
      'फ़िटनेस जोड़ें',
      'फ़िटनेस कनेक्ट करें',
      'पिछला सिंक',
      'पिछला प्रयास',
      'स्रोतों की जाँच हो रही है…',
      'डेटा की प्रतीक्षा है…',
    ],
    'id': <String>[
      'Ringkasan kebugaran',
      'Kelola sumber kebugaran',
      'Tautkan sumber kebugaran',
      'Tautkan kebugaran',
      'Hubungkan kebugaran',
      'Sinkronisasi terakhir',
      'Percobaan terakhir',
      'Memeriksa sumber…',
      'Menunggu data…',
    ],
    'ms': <String>[
      'Ringkasan kecergasan',
      'Urus sumber kecergasan',
      'Pautkan sumber kecergasan',
      'Pautkan kecergasan',
      'Sambungkan kecergasan',
      'Penyegerakan terakhir',
      'Percubaan terakhir',
      'Menyemak sumber…',
      'Menunggu data…',
    ],
    'ja': <String>[
      'フィットネス概要',
      'フィットネス情報源を管理',
      'フィットネス情報源を連携',
      'フィットネスを連携',
      'フィットネスを接続',
      '最終同期',
      '前回の試行',
      'データソースを確認中…',
      'データを待機中…',
    ],
    'ko': <String>[
      '피트니스 요약',
      '피트니스 소스 관리',
      '피트니스 소스 연결',
      '피트니스 연결',
      '피트니스 연결하기',
      '마지막 동기화',
      '마지막 시도',
      '데이터 소스 확인 중…',
      '데이터 대기 중…',
    ],
    'zh-Hans': <String>[
      '健身概览',
      '管理健身来源',
      '关联健身来源',
      '关联健身',
      '连接健身',
      '上次同步',
      '上次尝试',
      '正在检查数据来源…',
      '正在等待数据…',
    ],
    'zh-Hant': <String>[
      '健身概覽',
      '管理健身來源',
      '連結健身來源',
      '連結健身',
      '連接健身',
      '上次同步',
      '上次嘗試',
      '正在檢查資料來源…',
      '正在等待資料…',
    ],
    'ru': <String>[
      'Сводка фитнеса',
      'Управлять источниками фитнеса',
      'Подключить источник фитнеса',
      'Связать фитнес',
      'Подключить фитнес',
      'Последняя синхронизация',
      'Последняя попытка',
      'Проверка источников…',
      'Ожидание данных…',
    ],
    'bn': <String>[
      'ফিটনেস সারাংশ',
      'ফিটনেস উৎস পরিচালনা করুন',
      'ফিটনেস উৎস যুক্ত করুন',
      'ফিটনেস যুক্ত করুন',
      'ফিটনেস সংযোগ করুন',
      'সর্বশেষ সিঙ্ক',
      'শেষ চেষ্টা',
      'উৎস যাচাই করা হচ্ছে…',
      'ডেটার জন্য অপেক্ষা করা হচ্ছে…',
    ],
    'vi': <String>[
      'Tóm tắt thể chất',
      'Quản lý nguồn thể chất',
      'Liên kết nguồn thể chất',
      'Liên kết thể chất',
      'Kết nối thể chất',
      'Lần đồng bộ gần nhất',
      'Lần thử gần nhất',
      'Đang kiểm tra nguồn…',
      'Đang chờ dữ liệu…',
    ],
    'th': <String>[
      'สรุปฟิตเนส',
      'จัดการแหล่งข้อมูลฟิตเนส',
      'เชื่อมโยงแหล่งข้อมูลฟิตเนส',
      'เชื่อมโยงฟิตเนส',
      'เชื่อมต่อฟิตเนส',
      'ซิงค์ล่าสุด',
      'ความพยายามล่าสุด',
      'กำลังตรวจสอบแหล่งข้อมูล…',
      'กำลังรอข้อมูล…',
    ],
    'pl': <String>[
      'Podsumowanie fitness',
      'Zarządzaj źródłami fitness',
      'Połącz źródło fitness',
      'Połącz fitness',
      'Podłącz fitness',
      'Ostatnia synchronizacja',
      'Ostatnia próba',
      'Sprawdzanie źródeł…',
      'Oczekiwanie na dane…',
    ],
    'nl': <String>[
      'Fitnessoverzicht',
      'Fitnessbronnen beheren',
      'Fitnessbron koppelen',
      'Fitness koppelen',
      'Fitness verbinden',
      'Laatste synchronisatie',
      'Laatste poging',
      'Bronnen controleren…',
      'Wachten op gegevens…',
    ],
    'uk': <String>[
      'Огляд фітнесу',
      'Керувати джерелами фітнесу',
      'Під’єднати джерело фітнесу',
      'Під’єднати фітнес',
      'Підключити фітнес',
      'Остання синхронізація',
      'Остання спроба',
      'Перевірка джерел…',
      'Очікування даних…',
    ],
  };

  static String? resolve(String source, String localeTag) {
    final index = sources.indexOf(source);
    if (index < 0) return null;
    final tag = BilLocalePolicy.canonicalSupportedTag(localeTag);
    if (tag == null) return null;
    final row = rows[tag];
    if (row == null || row.length != sources.length) {
      throw StateError('Missing fitness-watch copy for $tag.');
    }
    return row[index];
  }

  static bool get balanced =>
      supported.length == 25 &&
      rows.keys.toSet().containsAll(supported) &&
      supported.containsAll(rows.keys) &&
      rows.values.every(
        (row) =>
            row.length == sources.length &&
            row.every((value) => value.trim().isNotEmpty),
      ) &&
      _sameValues(rows['en'], sources);

  static bool _sameValues(List<String>? left, List<String> right) {
    if (left == null || left.length != right.length) return false;
    for (var index = 0; index < right.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}
