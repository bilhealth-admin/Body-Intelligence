part of 'weekly_report_page.dart';

/// Feature-local closure for copy that is intentionally absent from the
/// shared runtime catalog. Other strings use the global catalog.
String _weeklySurfaceText(BuildContext context, String english) {
  final locale = Localizations.localeOf(context);
  final translations = _weeklySurfaceCopy[english];
  return translations?[locale.toLanguageTag()] ??
      translations?[locale.languageCode] ??
      context.strings.text(english);
}

const _weeklySurfaceCopy = <String, Map<String, String>>{
  'Photo estimate': {
    'de': "Fotoschätzung",
    'it': "Stima da foto",
    'pt': "Estimativa por foto",
    'pt-BR': "Estimativa por foto",
    'ur': "تصویر سے تخمینہ",
    'fa': "برآورد از روی عکس",
    'hi': "फ़ोटो से अनुमान",
    'id': "Perkiraan dari foto",
    'ms': "Anggaran daripada foto",
    'ja': "写真からの推定",
    'ko': "사진으로 추정",
    'zh-Hans': "照片估算",
    'zh-Hant': "照片估算",
    'ru': "Оценка по фото",
    'bn': "ছবি থেকে অনুমান",
    'vi': "Ước tính từ ảnh",
    'th': "ประมาณจากภาพถ่าย",
    'pl': "Szacunek na podstawie zdjęcia",
    'nl': "Schatting op basis van foto",
    'uk': "Оцінка за фото",
    'ar': 'تقدير من صورة',
    'fr': 'Estimation photo',
    'es': 'Estimación fotográfica',
    'tr': 'Fotoğraftan tahmin',
  },
  'Saved recipe': {
    'de': "Gespeichertes Rezept",
    'it': "Ricetta salvata",
    'pt': "Receita guardada",
    'pt-BR': "Receita salva",
    'ur': "محفوظ ترکیب",
    'fa': "دستور غذای ذخیره‌شده",
    'hi': "सहेजी गई रेसिपी",
    'id': "Resep tersimpan",
    'ms': "Resipi tersimpan",
    'ja': "保存したレシピ",
    'ko': "저장한 레시피",
    'zh-Hans': "已保存的食谱",
    'zh-Hant': "已儲存的食譜",
    'ru': "Сохранённый рецепт",
    'bn': "সংরক্ষিত রেসিপি",
    'vi': "Công thức đã lưu",
    'th': "สูตรอาหารที่บันทึกไว้",
    'pl': "Zapisany przepis",
    'nl': "Opgeslagen recept",
    'uk': "Збережений рецепт",
    'ar': 'وصفة محفوظة',
    'fr': 'Recette enregistrée',
    'es': 'Receta guardada',
    'tr': 'Kayıtlı tarif',
  },
  'Food diary': {
    'de': "Ernährungstagebuch",
    'it': "Diario alimentare",
    'pt': "Diário alimentar",
    'pt-BR': "Diário alimentar",
    'ur': "کھانے کی ڈائری",
    'fa': "دفتر ثبت غذا",
    'hi': "भोजन डायरी",
    'id': "Catatan makanan",
    'ms': "Diari makanan",
    'ja': "食事日記",
    'ko': "식사 일지",
    'zh-Hans': "饮食日记",
    'zh-Hant': "飲食日記",
    'ru': "Дневник питания",
    'bn': "খাবারের ডায়েরি",
    'vi': "Nhật ký ăn uống",
    'th': "บันทึกอาหาร",
    'pl': "Dziennik żywienia",
    'nl': "Voedingsdagboek",
    'uk': "Щоденник харчування",
    'ar': 'سجل الطعام',
    'fr': 'Journal alimentaire',
    'es': 'Diario de alimentos',
    'tr': 'Besin günlüğü',
  },
  "Average per day with complete calorie records": {
    'de': "Durchschnitt pro Tag mit vollständigen Kalorienangaben",
    'it': "Media dei giorni con calorie complete",
    'pt': "Média nos dias com dados calóricos completos",
    'pt-BR': "Média nos dias com dados calóricos completos",
    'ur': "مکمل کیلوری ریکارڈ والے دنوں کی اوسط",
    'fa': "میانگین روزهای دارای کالری کامل",
    'hi': "पूरी कैलोरी जानकारी वाले दिनों का औसत",
    'id': "Rata-rata hari dengan data kalori lengkap",
    'ms': "Purata hari dengan rekod kalori lengkap",
    'ja': "カロリー情報がそろった日の平均",
    'ko': "모든 열량을 기록한 날의 평균",
    'zh-Hans': "热量记录完整日的平均值",
    'zh-Hant': "熱量記錄完整日的平均值",
    'ru': "Среднее за дни с полными данными о калориях",
    'bn': "সম্পূর্ণ ক্যালরি রেকর্ডের দিনগুলোর গড়",
    'vi': "Trung bình các ngày có đủ dữ liệu calo",
    'th': "ค่าเฉลี่ยของวันที่มีข้อมูลแคลอรีครบ",
    'pl': "Średnia z dni z pełnymi danymi o kaloriach",
    'nl': "Gemiddelde van dagen met volledige caloriegegevens",
    'uk': "Середнє за дні з повними даними про калорії",
    'ar': "متوسط السعرات للأيام مكتملة التسجيل",
    'fr': "Moyenne des jours aux calories entièrement renseignées",
    'es': "Promedio de días con calorías completas",
    'tr': "Kalorisi eksiksiz günlerin ortalaması",
  },
  "Saved food entries. Days with calories for every entry: {n} of {days} food days. Select a day on the chart for details.": {
    'de':
        "Quelle: Ernährungstagebuch. An {n} von {days} Tagen mit erfassten Lebensmitteln sind alle Kalorien bekannt. Einen Tag im Diagramm auswählen.",
    'it':
        "Dal diario alimentare. Calorie disponibili per tutte le voci in {n} giorni su {days} con alimenti registrati. Seleziona un giorno nel grafico.",
    'pt':
        "Fonte: diário alimentar. Há calorias para todos os alimentos em {n} de {days} dias com registos. Selecione um dia no gráfico.",
    'pt-BR':
        "Fonte: diário alimentar. Há calorias para todos os alimentos em {n} de {days} dias com registros. Selecione um dia no gráfico.",
    'ur':
        "کھانے کی ڈائری کے مطابق {days} دنوں میں سے {n} دن ہر درج شدہ غذا کی کیلوریز موجود ہیں۔ تفصیل کے لیے چارٹ پر دن منتخب کریں۔",
    'fa':
        "بر پایه دفتر ثبت غذا، در {n} روز از {days} روز دارای غذا، کالری همه موارد مشخص است. برای جزئیات روزی را در نمودار انتخاب کنید.",
    'hi':
        "भोजन डायरी के अनुसार, भोजन दर्ज किए गए {days} दिनों में से {n} दिनों की हर प्रविष्टि की कैलोरी उपलब्ध है। विवरण के लिए चार्ट में दिन चुनें।",
    'id':
        "Sumber: catatan makanan. Semua makanan memiliki data kalori pada {n} dari {days} hari pencatatan. Pilih hari pada grafik untuk rinciannya.",
    'ms':
        "Sumber: diari makanan. Semua makanan mempunyai maklumat kalori pada {n} daripada {days} hari yang direkodkan. Pilih hari pada carta untuk butiran.",
    'ja':
        "食事日記に基づきます。食事を記録した{days}日のうち、全項目のカロリーが分かるのは{n}日です。グラフで日を選ぶと詳細を表示します。",
    'ko':
        "식사 일지 기준입니다. 음식을 기록한 {days}일 중 {n}일은 모든 음식의 열량이 있습니다. 자세히 보려면 차트에서 날짜를 선택하세요.",
    'zh-Hans': "来源为饮食日记。在有饮食记录的 {days} 天中，有 {n} 天的每项食物都记录了热量。点选图表中的日期可查看详情。",
    'zh-Hant': "資料來自飲食日記。在有飲食記錄的 {days} 天中，有 {n} 天的每項食物都記錄了熱量。點選圖表中的日期可查看詳情。",
    'ru':
        "По дневнику питания калорийность всех записей известна для {n} из {days} дней с записями еды. Выберите день на графике.",
    'bn':
        "খাবারের ডায়েরি অনুযায়ী, খাবার নথিভুক্ত করা {days} দিনের মধ্যে {n} দিনে প্রতিটি খাবারের ক্যালরি জানা আছে। বিস্তারিত দেখতে চার্টে দিন বেছে নিন।",
    'vi':
        "Theo nhật ký ăn uống, {n} trong {days} ngày ghi món ăn có đủ calo cho mọi mục. Chọn một ngày trên biểu đồ để xem chi tiết.",
    'th':
        "จากบันทึกอาหาร มีข้อมูลแคลอรีครบทุกรายการใน {n} จาก {days} วันที่บันทึกอาหาร เลือกวันบนแผนภูมิเพื่อดูรายละเอียด",
    'pl':
        "Źródło: dziennik żywienia. Kaloryczność wszystkich wpisów jest znana dla {n} z {days} dni z zapisem jedzenia. Wybierz dzień na wykresie.",
    'nl':
        "Bron: voedingsdagboek. Op {n} van de {days} dagen met voeding zijn de calorieën voor elk item bekend. Kies een dag in de grafiek voor details.",
    'uk':
        "За даними щоденника харчування калорійність усіх записів відома для {n} із {days} днів із записами їжі. Виберіть день на графіку.",
    'ar':
        "من سجل الطعام المحفوظ. اكتملت سعرات جميع الأصناف في {n} من {days} أيام سُجّل فيها طعام. اختر يومًا من الرسم لعرض تفاصيله.",
    'fr':
        "D’après le journal alimentaire. Calories renseignées pour chaque entrée sur {n} des {days} jours avec des aliments. Sélectionnez un jour sur le graphique.",
    'es':
        "Del diario de alimentos. Hay calorías para cada registro en {n} de {days} días con alimentos. Selecciona un día del gráfico para ver los detalles.",
    'tr':
        "Kaydedilen besinlerden. Besin kaydı olan {days} günün {n} gününde her kaydın kalorisi biliniyor. Ayrıntılar için grafikte bir gün seçin.",
  },
  "Incomplete calorie records": {
    'de': "Unvollständige Kalorienangaben",
    'it': "Dati calorici incompleti",
    'pt': "Dados calóricos incompletos",
    'pt-BR': "Dados calóricos incompletos",
    'ur': "کیلوریز کا ریکارڈ نامکمل ہے",
    'fa': "اطلاعات کالری ناقص است",
    'hi': "कैलोरी की जानकारी अधूरी है",
    'id': "Data kalori belum lengkap",
    'ms': "Rekod kalori tidak lengkap",
    'ja': "カロリー情報が一部不足",
    'ko': "열량 기록이 불완전함",
    'zh-Hans': "热量记录不完整",
    'zh-Hant': "熱量記錄不完整",
    'ru': "Неполные данные о калориях",
    'bn': "ক্যালরির তথ্য অসম্পূর্ণ",
    'vi': "Dữ liệu calo chưa đầy đủ",
    'th': "ข้อมูลแคลอรีไม่ครบ",
    'pl': "Niepełne dane o kaloriach",
    'nl': "Onvolledige caloriegegevens",
    'uk': "Неповні дані про калорії",
    'ar': "سجل السعرات غير مكتمل",
    'fr': "Calories partiellement renseignées",
    'es': "Registro de calorías incompleto",
    'tr': "Kalori kayıtları eksik",
  },
  "Saved food entries with calories: {known} of {all}.": {
    'de': "Kalorien erfasst für {known} von {all} Einträgen.",
    'it': "Calorie disponibili per {known} voci su {all}.",
    'pt': "Há calorias em {known} de {all} registos.",
    'pt-BR': "Há calorias em {known} de {all} registros.",
    'ur': "{all} میں سے {known} اندراجات کی کیلوریز موجود ہیں۔",
    'fa': "کالری {known} مورد از {all} مورد ثبت شده است.",
    'hi': "{all} में से {known} प्रविष्टियों की कैलोरी उपलब्ध है।",
    'id': "Kalori tersedia untuk {known} dari {all} entri.",
    'ms': "Kalori tersedia untuk {known} daripada {all} rekod.",
    'ja': "{all}件のうち{known}件にカロリー情報があります。",
    'ko': "전체 {all}개 중 {known}개에 열량이 기록되어 있습니다.",
    'zh-Hans': "{all} 条饮食记录中有 {known} 条包含热量。",
    'zh-Hant': "{all} 筆飲食記錄中有 {known} 筆包含熱量。",
    'ru': "Калорийность указана для {known} из {all} записей.",
    'bn': "{all}টি এন্ট্রির মধ্যে {known}টির ক্যালরি জানা আছে।",
    'vi': "Có dữ liệu calo cho {known} trong {all} mục.",
    'th': "มีข้อมูลแคลอรี {known} จาก {all} รายการ",
    'pl': "Kaloryczność podano dla {known} z {all} wpisów.",
    'nl': "Calorieën bekend voor {known} van {all} items.",
    'uk': "Калорійність вказано для {known} із {all} записів.",
    'ar': "تتوفر السعرات في {known} من {all} أصناف محفوظة.",
    'fr': "Calories renseignées pour {known} entrées sur {all}.",
    'es': "Hay calorías en {known} de {all} registros guardados.",
    'tr': "Kalorisi bilinen kayıt sayısı: {known} / {all}.",
  },
  'No foods logged': {
    'ar': 'لا توجد أطعمة مسجلة',
    'fr': 'Aucun aliment enregistré',
    'es': 'No hay alimentos registrados',
    'tr': 'Kaydedilmiş yiyecek yok',
  },
  'Foods logged': {
    'ar': 'الأطعمة المسجلة',
    'fr': 'Aliments enregistrés',
    'es': 'Alimentos registrados',
    'tr': 'Kaydedilen yiyecekler',
  },
  'Member since': {
    'ar': 'عضو منذ',
    'fr': 'Membre depuis',
    'es': 'Miembro desde',
    'tr': 'Üyelik başlangıcı',
  },
  'Sleep': {'ar': 'النوم', 'fr': 'Sommeil', 'es': 'Sueño', 'tr': 'Uyku'},
  'Fasting': {'ar': 'الصيام', 'fr': 'Jeûne', 'es': 'Ayuno', 'tr': 'Oruç'},
  'Body context': {
    'ar': 'سياق الجسم',
    'fr': 'Contexte corporel',
    'es': 'Contexto corporal',
    'tr': 'Vücut bağlamı',
  },
  'Active energy': {
    'ar': 'الطاقة النشطة',
    'fr': 'Énergie active',
    'es': 'Energía activa',
    'tr': 'Aktif enerji',
  },
  'Choose report week': {
    'fr': 'Choisir la semaine du rapport',
    'es': 'Elegir la semana del informe',
    'tr': 'Rapor haftasını seç',
  },
  'Open nutrition importer': {
    'fr': 'Ouvrir l’importateur nutritionnel',
    'es': 'Abrir el importador de nutrición',
    'tr': 'Beslenme içe aktarıcısını aç',
  },
  'Connect a supported app or device to bring saved activity into your weekly picture.': {
    'fr':
        'Connectez une application ou un appareil compatible pour ajouter l’activité enregistrée à votre bilan hebdomadaire.',
    'es':
        'Conecta una aplicación o dispositivo compatible para añadir la actividad guardada a tu resumen semanal.',
    'tr':
        'Kaydedilmiş etkinliği haftalık özetinize eklemek için desteklenen bir uygulama veya cihaz bağlayın.',
  },
  'Connect apps and devices': {
    'fr': 'Connecter des applications et appareils',
    'es': 'Conectar aplicaciones y dispositivos',
    'tr': 'Uygulamaları ve cihazları bağla',
  },
  'Continue to log in every day to keep your streak going.': {
    'fr': 'Continuez à enregistrer chaque jour pour maintenir votre série.',
    'es': 'Sigue registrando datos cada día para mantener tu racha.',
    'tr': 'Serinizi sürdürmek için her gün kayıt yapmaya devam edin.',
  },
  'NUTRITION SUPERSTARS': {
    'ar': 'نجوم التغذية',
    'fr': 'VEDETTES DE LA NUTRITION',
    'es': 'ESTRELLAS DE LA NUTRICIÓN',
    'tr': 'BESLENME YILDIZLARI',
  },
  'Plants packed with vitamins, minerals and antioxidants.': {
    'ar': 'نباتات غنية بالفيتامينات والمعادن ومضادات الأكسدة.',
    'fr': 'Des végétaux riches en vitamines, minéraux et antioxydants.',
    'es': 'Vegetales llenos de vitaminas, minerales y antioxidantes.',
    'tr': 'Vitamin, mineral ve antioksidan bakımından zengin bitkiler.',
  },
  'FULL OF FIBER': {
    'ar': 'غنية بالألياف',
    'fr': 'RICHE EN FIBRES',
    'es': 'LLENO DE FIBRA',
    'tr': 'LİF DOLU',
  },
  'Fresh fruits add fiber, color and natural sweetness.': {
    'ar': 'تضيف الفواكه الطازجة الألياف واللون والحلاوة الطبيعية.',
    'fr': 'Les fruits frais apportent fibres, couleur et douceur naturelle.',
    'es': 'Las frutas frescas aportan fibra, color y dulzor natural.',
    'tr': 'Taze meyveler lif, renk ve doğal tatlılık katar.',
  },
  'NUTRITION POWERHOUSES': {
    'ar': 'مصادر غذائية قوية',
    'fr': 'CONCENTRÉS DE NUTRITION',
    'es': 'POTENCIAS NUTRICIONALES',
    'tr': 'BESLENME GÜÇ KAYNAKLARI',
  },
  'Protein-rich foods help maintain and repair muscle.': {
    'ar': 'تساعد الأطعمة الغنية بالبروتين في الحفاظ على العضلات وإصلاحها.',
    'fr':
        'Les aliments riches en protéines aident à maintenir et réparer les muscles.',
    'es':
        'Los alimentos ricos en proteínas ayudan a mantener y reparar los músculos.',
    'tr':
        'Protein açısından zengin yiyecekler kasların korunmasına ve onarılmasına yardımcı olur.',
  },
  'ENJOY MINDFULLY': {
    'ar': 'استمتع بوعي',
    'fr': 'SAVOUREZ EN PLEINE CONSCIENCE',
    'es': 'DISFRUTA CON ATENCIÓN',
    'tr': 'BİLİNÇLİCE TÜKETİN',
  },
  'Snacks count too—logging them makes the weekly picture honest.': {
    'ar': 'الوجبات الخفيفة مهمة أيضًا؛ تسجيلها يجعل صورة الأسبوع دقيقة.',
    'fr':
        'Les collations comptent aussi : les enregistrer rend le bilan hebdomadaire fidèle.',
    'es':
        'Los tentempiés también cuentan: registrarlos hace que el resumen semanal sea fiel.',
    'tr':
        'Atıştırmalıklar da önemlidir; onları kaydetmek haftalık özeti gerçeğe uygun tutar.',
  },
  'KNOW YOUR PATTERN': {
    'ar': 'اعرف نمطك',
    'fr': 'CONNAISSEZ VOTRE TENDANCE',
    'es': 'CONOCE TU PATRÓN',
    'tr': 'DÜZENİNİZİ TANIYIN',
  },
  'Alcohol can affect sleep, hydration and recovery.': {
    'ar': 'قد يؤثر الكحول في النوم والترطيب والتعافي.',
    'fr':
        'L’alcool peut affecter le sommeil, l’hydratation et la récupération.',
    'es':
        'El alcohol puede afectar el sueño, la hidratación y la recuperación.',
    'tr': 'Alkol uyku, sıvı dengesi ve toparlanmayı etkileyebilir.',
  },
  'More on the way': {
    'fr': 'D’autres analyses arrivent',
    'es': 'Hay más en camino',
    'tr': 'Daha fazlası yolda',
  },
  'Keep logging foods to unlock more personalized patterns and weekly insights.': {
    'ar': 'واصل تسجيل الطعام لاكتشاف مزيد من الأنماط المخصصة والرؤى الأسبوعية.',
    'fr':
        'Continuez à enregistrer vos aliments pour révéler davantage de tendances personnalisées et d’analyses hebdomadaires.',
    'es':
        'Sigue registrando alimentos para descubrir más patrones personalizados y análisis semanales.',
    'tr':
        'Daha kişisel düzenleri ve haftalık analizleri görmek için yiyecekleri kaydetmeye devam edin.',
  },
  'FOOD INSIGHTS': {
    'fr': 'ANALYSES ALIMENTAIRES',
    'es': 'ANÁLISIS DE ALIMENTOS',
    'tr': 'BESLENME ANALİZLERİ',
  },
  'Your feedback helps us make these weekly patterns more useful.': {
    'ar': 'تساعدنا ملاحظتك في جعل هذه الأنماط الأسبوعية أكثر فائدة.',
    'fr':
        'Votre avis nous aide à rendre ces tendances hebdomadaires plus utiles.',
    'es':
        'Tus comentarios nos ayudan a hacer más útiles estos patrones semanales.',
    'tr':
        'Geri bildiriminiz bu haftalık düzenleri daha yararlı hâle getirmemize yardımcı olur.',
  },
  'BIL INSIGHT': {
    'fr': 'ANALYSE BIL',
    'es': 'ANÁLISIS BIL',
    'tr': 'BIL ANALİZİ',
  },
  'Weekly calories chart': {
    'ar': 'مخطط السعرات الأسبوعي',
    'fr': 'Graphique hebdomadaire des calories',
    'es': 'Gráfico semanal de calorías',
    'tr': 'Haftalık kalori grafiği',
  },
  'Seven day exercise and steps chart': {
    'ar': 'مخطط التمارين والخطوات لسبعة أيام',
    'fr': 'Graphique des exercices et des pas sur sept jours',
    'es': 'Gráfico de ejercicio y pasos de siete días',
    'tr': 'Yedi günlük egzersiz ve adım grafiği',
  },
  'No steps logged': {
    'ar': 'لا توجد خطوات مسجلة',
    'fr': 'Aucun pas enregistré',
    'es': 'No hay pasos registrados',
    'tr': 'Kaydedilmiş adım yok',
  },
};
