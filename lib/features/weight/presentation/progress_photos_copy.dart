import 'package:flutter/material.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';

String progressPhotosTitle(BuildContext context) =>
    progressPhotoText(context, ProgressPhotoCopy.title);

enum ProgressPhotoCopy {
  title,
  date,
  linkSavedWeight,
  empty,
  missing,
  compare,
  earlier,
  later,
  removeTitle,
  removeBody,
  shareTitle,
  shareBody,
  photoFailure,
  noSavedWeight,
}

String progressPhotoText(BuildContext context, ProgressPhotoCopy copy) {
  final locale = BilLocalePolicy.canonicalTag(Localizations.localeOf(context));
  return (_photoCopy[locale] ?? _photoCopy['en']!)[copy]!;
}

String progressPhotoAction(BuildContext context, String english) =>
    context.strings.text(english);

const _photoCopy = <String, Map<ProgressPhotoCopy, String>>{
  'en': {
    ProgressPhotoCopy.title: 'Private progress photos',
    ProgressPhotoCopy.date: 'Photo date',
    ProgressPhotoCopy.linkSavedWeight: 'Link the saved weight for this date',
    ProgressPhotoCopy.empty: 'Add a photo to start your private album.',
    ProgressPhotoCopy.missing: 'This copy is unavailable on this device.',
    ProgressPhotoCopy.compare: 'Compare selected photos',
    ProgressPhotoCopy.earlier: 'Earlier photo',
    ProgressPhotoCopy.later: 'Later photo',
    ProgressPhotoCopy.removeTitle: 'Delete the private copy?',
    ProgressPhotoCopy.removeBody: 'The original stays in your photo library.',
    ProgressPhotoCopy.shareTitle: 'Share the selected photos?',
    ProgressPhotoCopy.shareBody:
        'The chosen app will receive copies of the selected photos.',
    ProgressPhotoCopy.photoFailure:
        'The photo could not be opened or saved. Try again.',
    ProgressPhotoCopy.noSavedWeight: 'There is no saved weight for this date.',
  },
  'ar': {
    ProgressPhotoCopy.title: 'صور التقدّم الخاصة',
    ProgressPhotoCopy.date: 'تاريخ الصورة',
    ProgressPhotoCopy.linkSavedWeight: 'اربط الوزن المحفوظ لهذا التاريخ',
    ProgressPhotoCopy.empty: 'أضف صورة لبدء ألبومك الخاص.',
    ProgressPhotoCopy.missing: 'هذه النسخة غير متاحة على هذا الجهاز.',
    ProgressPhotoCopy.compare: 'قارن الصور المحددة',
    ProgressPhotoCopy.earlier: 'الصورة الأقدم',
    ProgressPhotoCopy.later: 'الصورة الأحدث',
    ProgressPhotoCopy.removeTitle: 'حذف النسخة الخاصة؟',
    ProgressPhotoCopy.removeBody: 'تبقى الصورة الأصلية في مكتبة الصور.',
    ProgressPhotoCopy.shareTitle: 'مشاركة الصور المحددة؟',
    ProgressPhotoCopy.shareBody:
        'سيستلم التطبيق الذي تختاره نسخًا من الصور المحددة.',
    ProgressPhotoCopy.photoFailure: 'تعذّر فتح الصورة أو حفظها. حاول مرة أخرى.',
    ProgressPhotoCopy.noSavedWeight: 'لا يوجد وزن محفوظ لهذا التاريخ.',
  },
  'fr': {
    ProgressPhotoCopy.title: "Photos de progression privées",
    ProgressPhotoCopy.date: "Date de la photo",
    ProgressPhotoCopy.linkSavedWeight:
        "Associer le poids enregistré pour cette date",
    ProgressPhotoCopy.empty:
        "Ajoutez une photo pour commencer votre album privé.",
    ProgressPhotoCopy.missing: "Cette copie est indisponible sur cet appareil.",
    ProgressPhotoCopy.compare: "Comparer les photos sélectionnées",
    ProgressPhotoCopy.earlier: "Photo la plus ancienne",
    ProgressPhotoCopy.later: "Photo la plus récente",
    ProgressPhotoCopy.removeTitle: "Supprimer la copie privée ?",
    ProgressPhotoCopy.removeBody: "L’original reste dans votre photothèque.",
    ProgressPhotoCopy.shareTitle: "Partager les photos sélectionnées ?",
    ProgressPhotoCopy.shareBody:
        "L’application choisie recevra une copie des photos sélectionnées.",
    ProgressPhotoCopy.photoFailure:
        "Impossible d’ouvrir ou d’enregistrer la photo. Réessayez.",
    ProgressPhotoCopy.noSavedWeight:
        "Aucun poids n’est enregistré à cette date.",
  },
  'es': {
    ProgressPhotoCopy.title: "Fotos privadas de progreso",
    ProgressPhotoCopy.date: "Fecha de la foto",
    ProgressPhotoCopy.linkSavedWeight: "Vincular el peso guardado de esa fecha",
    ProgressPhotoCopy.empty: "Añade una foto para iniciar tu álbum privado.",
    ProgressPhotoCopy.missing:
        "Esta copia no está disponible en este dispositivo.",
    ProgressPhotoCopy.compare: "Comparar fotos seleccionadas",
    ProgressPhotoCopy.earlier: "Foto anterior",
    ProgressPhotoCopy.later: "Foto posterior",
    ProgressPhotoCopy.removeTitle: "¿Eliminar la copia privada?",
    ProgressPhotoCopy.removeBody: "La foto original permanece en tu fototeca.",
    ProgressPhotoCopy.shareTitle: "¿Compartir las fotos seleccionadas?",
    ProgressPhotoCopy.shareBody:
        "La aplicación que elijas recibirá copias de las fotos seleccionadas.",
    ProgressPhotoCopy.photoFailure:
        "No se pudo abrir o guardar la foto. Inténtalo de nuevo.",
    ProgressPhotoCopy.noSavedWeight: "No hay un peso guardado para esta fecha.",
  },
  'tr': {
    ProgressPhotoCopy.title: "Özel ilerleme fotoğrafları",
    ProgressPhotoCopy.date: "Fotoğraf tarihi",
    ProgressPhotoCopy.linkSavedWeight: "Bu tarihte kaydedilen kiloyu bağla",
    ProgressPhotoCopy.empty:
        "Özel albümünüzü başlatmak için bir fotoğraf ekleyin.",
    ProgressPhotoCopy.missing: "Bu kopya bu cihazda kullanılamıyor.",
    ProgressPhotoCopy.compare: "Seçili fotoğrafları karşılaştır",
    ProgressPhotoCopy.earlier: "Daha eski fotoğraf",
    ProgressPhotoCopy.later: "Daha yeni fotoğraf",
    ProgressPhotoCopy.removeTitle: "Özel kopya silinsin mi?",
    ProgressPhotoCopy.removeBody: "Asıl fotoğraf, fotoğraf arşivinizde kalır.",
    ProgressPhotoCopy.shareTitle: "Seçili fotoğraflar paylaşılsın mı?",
    ProgressPhotoCopy.shareBody:
        "Seçtiğiniz uygulama, seçili fotoğrafların kopyalarını alır.",
    ProgressPhotoCopy.photoFailure:
        "Fotoğraf açılamadı veya kaydedilemedi. Tekrar deneyin.",
    ProgressPhotoCopy.noSavedWeight: "Bu tarih için kayıtlı kilo yok.",
  },
  'de': {
    ProgressPhotoCopy.title: "Private Fortschrittsfotos",
    ProgressPhotoCopy.date: "Fotodatum",
    ProgressPhotoCopy.linkSavedWeight:
        "Gespeichertes Gewicht dieses Datums verknüpfen",
    ProgressPhotoCopy.empty:
        "Füge ein Foto hinzu, um dein privates Album zu starten.",
    ProgressPhotoCopy.missing:
        "Diese Kopie ist auf diesem Gerät nicht verfügbar.",
    ProgressPhotoCopy.compare: "Ausgewählte Fotos vergleichen",
    ProgressPhotoCopy.earlier: "Älteres Foto",
    ProgressPhotoCopy.later: "Neueres Foto",
    ProgressPhotoCopy.removeTitle: "Private Kopie löschen?",
    ProgressPhotoCopy.removeBody:
        "Das Original bleibt in deiner Fotomediathek.",
    ProgressPhotoCopy.shareTitle: "Ausgewählte Fotos teilen?",
    ProgressPhotoCopy.shareBody:
        "Die ausgewählte App erhält Kopien der ausgewählten Fotos.",
    ProgressPhotoCopy.photoFailure:
        "Das Foto konnte nicht geöffnet oder gespeichert werden. Versuche es erneut.",
    ProgressPhotoCopy.noSavedWeight:
        "Für dieses Datum ist kein Gewicht gespeichert.",
  },
  'it': {
    ProgressPhotoCopy.title: "Foto private dei progressi",
    ProgressPhotoCopy.date: "Data della foto",
    ProgressPhotoCopy.linkSavedWeight:
        "Collega il peso salvato per questa data",
    ProgressPhotoCopy.empty:
        "Aggiungi una foto per iniziare il tuo album privato.",
    ProgressPhotoCopy.missing:
        "Questa copia non è disponibile su questo dispositivo.",
    ProgressPhotoCopy.compare: "Confronta le foto selezionate",
    ProgressPhotoCopy.earlier: "Foto precedente",
    ProgressPhotoCopy.later: "Foto successiva",
    ProgressPhotoCopy.removeTitle: "Eliminare la copia privata?",
    ProgressPhotoCopy.removeBody: "L’originale rimane nella tua libreria foto.",
    ProgressPhotoCopy.shareTitle: "Condividere le foto selezionate?",
    ProgressPhotoCopy.shareBody:
        "L’app scelta riceverà copie delle foto selezionate.",
    ProgressPhotoCopy.photoFailure:
        "Non è stato possibile aprire o salvare la foto. Riprova.",
    ProgressPhotoCopy.noSavedWeight: "Non c’è un peso salvato per questa data.",
  },
  'pt-BR': {
    ProgressPhotoCopy.title: "Fotos privadas de progresso",
    ProgressPhotoCopy.date: "Data da foto",
    ProgressPhotoCopy.linkSavedWeight: "Vincular o peso salvo nessa data",
    ProgressPhotoCopy.empty:
        "Adicione uma foto para iniciar seu álbum privado.",
    ProgressPhotoCopy.missing:
        "Esta cópia não está disponível neste dispositivo.",
    ProgressPhotoCopy.compare: "Comparar fotos selecionadas",
    ProgressPhotoCopy.earlier: "Foto anterior",
    ProgressPhotoCopy.later: "Foto posterior",
    ProgressPhotoCopy.removeTitle: "Excluir a cópia privada?",
    ProgressPhotoCopy.removeBody:
        "O original permanece na sua biblioteca de fotos.",
    ProgressPhotoCopy.shareTitle: "Compartilhar as fotos selecionadas?",
    ProgressPhotoCopy.shareBody:
        "O aplicativo escolhido receberá cópias das fotos selecionadas.",
    ProgressPhotoCopy.photoFailure:
        "Não foi possível abrir ou salvar a foto. Tente novamente.",
    ProgressPhotoCopy.noSavedWeight: "Não há peso salvo para esta data.",
  },
  'pt-PT': {
    ProgressPhotoCopy.title: "Fotografias privadas de progresso",
    ProgressPhotoCopy.date: "Data da fotografia",
    ProgressPhotoCopy.linkSavedWeight: "Associar o peso guardado nesta data",
    ProgressPhotoCopy.empty:
        "Adicione uma fotografia para começar o seu álbum privado.",
    ProgressPhotoCopy.missing:
        "Esta cópia não está disponível neste dispositivo.",
    ProgressPhotoCopy.compare: "Comparar fotografias selecionadas",
    ProgressPhotoCopy.earlier: "Fotografia anterior",
    ProgressPhotoCopy.later: "Fotografia posterior",
    ProgressPhotoCopy.removeTitle: "Eliminar a cópia privada?",
    ProgressPhotoCopy.removeBody: "O original permanece na sua fototeca.",
    ProgressPhotoCopy.shareTitle: "Partilhar as fotografias selecionadas?",
    ProgressPhotoCopy.shareBody:
        "A aplicação escolhida receberá cópias das fotografias selecionadas.",
    ProgressPhotoCopy.photoFailure:
        "Não foi possível abrir ou guardar a fotografia. Tente novamente.",
    ProgressPhotoCopy.noSavedWeight: "Não existe peso guardado para esta data.",
  },
  'ur': {
    ProgressPhotoCopy.title: "پیش رفت کی نجی تصاویر",
    ProgressPhotoCopy.date: "تصویر کی تاریخ",
    ProgressPhotoCopy.linkSavedWeight: "اس تاریخ کا محفوظ وزن منسلک کریں",
    ProgressPhotoCopy.empty: "نجی البم شروع کرنے کے لیے ایک تصویر شامل کریں۔",
    ProgressPhotoCopy.missing: "یہ نقل اس آلے پر دستیاب نہیں ہے۔",
    ProgressPhotoCopy.compare: "منتخب تصاویر کا موازنہ کریں",
    ProgressPhotoCopy.earlier: "پرانی تصویر",
    ProgressPhotoCopy.later: "نئی تصویر",
    ProgressPhotoCopy.removeTitle: "نجی نقل حذف کریں؟",
    ProgressPhotoCopy.removeBody: "اصل تصویر آپ کی تصویری لائبریری میں رہے گی۔",
    ProgressPhotoCopy.shareTitle: "منتخب تصاویر شیئر کریں؟",
    ProgressPhotoCopy.shareBody:
        "آپ کی منتخب کردہ ایپ کو ان تصاویر کی نقول ملیں گی۔",
    ProgressPhotoCopy.photoFailure:
        "تصویر کھولی یا محفوظ نہیں کی جا سکی۔ دوبارہ کوشش کریں۔",
    ProgressPhotoCopy.noSavedWeight: "اس تاریخ کے لیے کوئی وزن محفوظ نہیں ہے۔",
  },
  'fa': {
    ProgressPhotoCopy.title: "عکس‌های خصوصی پیشرفت",
    ProgressPhotoCopy.date: "تاریخ عکس",
    ProgressPhotoCopy.linkSavedWeight: "پیوند دادن وزن ثبت‌شده برای این تاریخ",
    ProgressPhotoCopy.empty: "برای شروع آلبوم خصوصی خود، عکسی اضافه کنید.",
    ProgressPhotoCopy.missing: "این نسخه در این دستگاه در دسترس نیست.",
    ProgressPhotoCopy.compare: "مقایسه عکس‌های انتخاب‌شده",
    ProgressPhotoCopy.earlier: "عکس قدیمی‌تر",
    ProgressPhotoCopy.later: "عکس جدیدتر",
    ProgressPhotoCopy.removeTitle: "نسخه خصوصی حذف شود؟",
    ProgressPhotoCopy.removeBody: "عکس اصلی در کتابخانه عکس شما باقی می‌ماند.",
    ProgressPhotoCopy.shareTitle: "عکس‌های انتخاب‌شده به اشتراک گذاشته شوند؟",
    ProgressPhotoCopy.shareBody:
        "برنامه‌ای که انتخاب می‌کنید، نسخه‌ای از عکس‌های انتخاب‌شده را دریافت می‌کند.",
    ProgressPhotoCopy.photoFailure: "عکس باز یا ذخیره نشد. دوباره تلاش کنید.",
    ProgressPhotoCopy.noSavedWeight: "وزنی برای این تاریخ ذخیره نشده است.",
  },
  'hi': {
    ProgressPhotoCopy.title: "प्रगति की निजी तस्वीरें",
    ProgressPhotoCopy.date: "तस्वीर की तारीख",
    ProgressPhotoCopy.linkSavedWeight: "इस तारीख का सहेजा हुआ वज़न जोड़ें",
    ProgressPhotoCopy.empty: "निजी एल्बम शुरू करने के लिए एक तस्वीर जोड़ें।",
    ProgressPhotoCopy.missing: "यह कॉपी इस डिवाइस पर उपलब्ध नहीं है।",
    ProgressPhotoCopy.compare: "चुनी हुई तस्वीरों की तुलना करें",
    ProgressPhotoCopy.earlier: "पुरानी तस्वीर",
    ProgressPhotoCopy.later: "नई तस्वीर",
    ProgressPhotoCopy.removeTitle: "निजी कॉपी हटाएँ?",
    ProgressPhotoCopy.removeBody: "मूल तस्वीर आपकी फ़ोटो लाइब्रेरी में रहेगी।",
    ProgressPhotoCopy.shareTitle: "चुनी हुई तस्वीरें शेयर करें?",
    ProgressPhotoCopy.shareBody:
        "आप जिस ऐप को चुनेंगे, उसे चुनी हुई तस्वीरों की कॉपी मिलेंगी।",
    ProgressPhotoCopy.photoFailure:
        "तस्वीर खोली या सहेजी नहीं जा सकी। फिर कोशिश करें।",
    ProgressPhotoCopy.noSavedWeight: "इस तारीख के लिए कोई वज़न सहेजा नहीं गया।",
  },
  'id': {
    ProgressPhotoCopy.title: "Foto perkembangan pribadi",
    ProgressPhotoCopy.date: "Tanggal foto",
    ProgressPhotoCopy.linkSavedWeight:
        "Tautkan berat badan yang disimpan pada tanggal ini",
    ProgressPhotoCopy.empty: "Tambahkan foto untuk memulai album pribadi Anda.",
    ProgressPhotoCopy.missing: "Salinan ini tidak tersedia di perangkat ini.",
    ProgressPhotoCopy.compare: "Bandingkan foto yang dipilih",
    ProgressPhotoCopy.earlier: "Foto lebih lama",
    ProgressPhotoCopy.later: "Foto lebih baru",
    ProgressPhotoCopy.removeTitle: "Hapus salinan pribadi?",
    ProgressPhotoCopy.removeBody: "Foto asli tetap ada di pustaka foto Anda.",
    ProgressPhotoCopy.shareTitle: "Bagikan foto yang dipilih?",
    ProgressPhotoCopy.shareBody:
        "Aplikasi pilihan Anda akan menerima salinan foto yang dipilih.",
    ProgressPhotoCopy.photoFailure:
        "Foto tidak dapat dibuka atau disimpan. Coba lagi.",
    ProgressPhotoCopy.noSavedWeight:
        "Tidak ada berat badan yang disimpan pada tanggal ini.",
  },
  'ms': {
    ProgressPhotoCopy.title: "Foto kemajuan peribadi",
    ProgressPhotoCopy.date: "Tarikh foto",
    ProgressPhotoCopy.linkSavedWeight:
        "Pautkan berat badan yang disimpan pada tarikh ini",
    ProgressPhotoCopy.empty: "Tambah foto untuk memulakan album peribadi anda.",
    ProgressPhotoCopy.missing: "Salinan ini tidak tersedia pada peranti ini.",
    ProgressPhotoCopy.compare: "Bandingkan foto yang dipilih",
    ProgressPhotoCopy.earlier: "Foto lebih lama",
    ProgressPhotoCopy.later: "Foto lebih baharu",
    ProgressPhotoCopy.removeTitle: "Padam salinan peribadi?",
    ProgressPhotoCopy.removeBody: "Foto asal kekal dalam pustaka foto anda.",
    ProgressPhotoCopy.shareTitle: "Kongsi foto yang dipilih?",
    ProgressPhotoCopy.shareBody:
        "Apl yang anda pilih akan menerima salinan foto yang dipilih.",
    ProgressPhotoCopy.photoFailure:
        "Foto tidak dapat dibuka atau disimpan. Cuba lagi.",
    ProgressPhotoCopy.noSavedWeight:
        "Tiada berat badan disimpan pada tarikh ini.",
  },
  'ja': {
    ProgressPhotoCopy.title: "非公開の経過写真",
    ProgressPhotoCopy.date: "写真の日付",
    ProgressPhotoCopy.linkSavedWeight: "この日の記録済み体重を関連付ける",
    ProgressPhotoCopy.empty: "写真を追加して非公開アルバムを始めましょう。",
    ProgressPhotoCopy.missing: "この端末ではこのコピーを表示できません。",
    ProgressPhotoCopy.compare: "選択した写真を比較",
    ProgressPhotoCopy.earlier: "以前の写真",
    ProgressPhotoCopy.later: "最近の写真",
    ProgressPhotoCopy.removeTitle: "非公開のコピーを削除しますか？",
    ProgressPhotoCopy.removeBody: "元の写真はフォトライブラリに残ります。",
    ProgressPhotoCopy.shareTitle: "選択した写真を共有しますか？",
    ProgressPhotoCopy.shareBody: "選択したアプリに、選択した写真のコピーが送られます。",
    ProgressPhotoCopy.photoFailure: "写真を開くか保存することができませんでした。もう一度お試しください。",
    ProgressPhotoCopy.noSavedWeight: "この日の体重は記録されていません。",
  },
  'ko': {
    ProgressPhotoCopy.title: "비공개 경과 사진",
    ProgressPhotoCopy.date: "사진 날짜",
    ProgressPhotoCopy.linkSavedWeight: "이 날짜에 기록된 체중 연결",
    ProgressPhotoCopy.empty: "사진을 추가하여 비공개 앨범을 시작하세요.",
    ProgressPhotoCopy.missing: "이 기기에서 이 사본을 사용할 수 없습니다.",
    ProgressPhotoCopy.compare: "선택한 사진 비교",
    ProgressPhotoCopy.earlier: "이전 사진",
    ProgressPhotoCopy.later: "이후 사진",
    ProgressPhotoCopy.removeTitle: "비공개 사본을 삭제할까요?",
    ProgressPhotoCopy.removeBody: "원본은 사진 보관함에 남습니다.",
    ProgressPhotoCopy.shareTitle: "선택한 사진을 공유할까요?",
    ProgressPhotoCopy.shareBody: "선택한 앱에 선택한 사진의 사본이 전달됩니다.",
    ProgressPhotoCopy.photoFailure: "사진을 열거나 저장할 수 없습니다. 다시 시도해 주세요.",
    ProgressPhotoCopy.noSavedWeight: "이 날짜에 기록된 체중이 없습니다.",
  },
  'zh-Hans': {
    ProgressPhotoCopy.title: "私密进度照片",
    ProgressPhotoCopy.date: "照片日期",
    ProgressPhotoCopy.linkSavedWeight: "关联该日期已记录的体重",
    ProgressPhotoCopy.empty: "添加照片以创建私密相册。",
    ProgressPhotoCopy.missing: "此设备上无法查看这份副本。",
    ProgressPhotoCopy.compare: "对比所选照片",
    ProgressPhotoCopy.earlier: "较早的照片",
    ProgressPhotoCopy.later: "较晚的照片",
    ProgressPhotoCopy.removeTitle: "删除私密副本？",
    ProgressPhotoCopy.removeBody: "原照片仍保留在照片图库中。",
    ProgressPhotoCopy.shareTitle: "分享所选照片？",
    ProgressPhotoCopy.shareBody: "你选择的应用将收到所选照片的副本。",
    ProgressPhotoCopy.photoFailure: "无法打开或保存照片，请重试。",
    ProgressPhotoCopy.noSavedWeight: "该日期没有已记录的体重。",
  },
  'zh-Hant': {
    ProgressPhotoCopy.title: "私人進度照片",
    ProgressPhotoCopy.date: "照片日期",
    ProgressPhotoCopy.linkSavedWeight: "連結該日期已記錄的體重",
    ProgressPhotoCopy.empty: "新增照片即可開始使用私人相簿。",
    ProgressPhotoCopy.missing: "此裝置上無法查看這份副本。",
    ProgressPhotoCopy.compare: "比較選取的照片",
    ProgressPhotoCopy.earlier: "較早的照片",
    ProgressPhotoCopy.later: "較晚的照片",
    ProgressPhotoCopy.removeTitle: "刪除私人副本？",
    ProgressPhotoCopy.removeBody: "原始照片仍保留在照片圖庫中。",
    ProgressPhotoCopy.shareTitle: "分享選取的照片？",
    ProgressPhotoCopy.shareBody: "你所選的應用程式將收到選取照片的副本。",
    ProgressPhotoCopy.photoFailure: "無法開啟或儲存照片，請再試一次。",
    ProgressPhotoCopy.noSavedWeight: "該日期沒有已記錄的體重。",
  },
  'ru': {
    ProgressPhotoCopy.title: "Личные фото прогресса",
    ProgressPhotoCopy.date: "Дата фото",
    ProgressPhotoCopy.linkSavedWeight:
        "Связать с весом, сохранённым на эту дату",
    ProgressPhotoCopy.empty: "Добавьте фото, чтобы создать личный альбом.",
    ProgressPhotoCopy.missing: "Эта копия недоступна на данном устройстве.",
    ProgressPhotoCopy.compare: "Сравнить выбранные фото",
    ProgressPhotoCopy.earlier: "Более раннее фото",
    ProgressPhotoCopy.later: "Более позднее фото",
    ProgressPhotoCopy.removeTitle: "Удалить личную копию?",
    ProgressPhotoCopy.removeBody: "Оригинал останется в вашей фототеке.",
    ProgressPhotoCopy.shareTitle: "Поделиться выбранными фото?",
    ProgressPhotoCopy.shareBody:
        "Выбранное приложение получит копии выбранных фото.",
    ProgressPhotoCopy.photoFailure:
        "Не удалось открыть или сохранить фото. Попробуйте ещё раз.",
    ProgressPhotoCopy.noSavedWeight: "На эту дату вес не сохранён.",
  },
  'bn': {
    ProgressPhotoCopy.title: "অগ্রগতির ব্যক্তিগত ছবি",
    ProgressPhotoCopy.date: "ছবির তারিখ",
    ProgressPhotoCopy.linkSavedWeight: "এই তারিখে সংরক্ষিত ওজন যুক্ত করুন",
    ProgressPhotoCopy.empty: "ব্যক্তিগত অ্যালবাম শুরু করতে একটি ছবি যোগ করুন।",
    ProgressPhotoCopy.missing: "এই ডিভাইসে এই কপিটি পাওয়া যাচ্ছে না।",
    ProgressPhotoCopy.compare: "নির্বাচিত ছবিগুলোর তুলনা করুন",
    ProgressPhotoCopy.earlier: "আগের ছবি",
    ProgressPhotoCopy.later: "পরের ছবি",
    ProgressPhotoCopy.removeTitle: "ব্যক্তিগত কপিটি মুছবেন?",
    ProgressPhotoCopy.removeBody: "আসল ছবিটি আপনার ফটো লাইব্রেরিতেই থাকবে।",
    ProgressPhotoCopy.shareTitle: "নির্বাচিত ছবিগুলো শেয়ার করবেন?",
    ProgressPhotoCopy.shareBody:
        "আপনার বেছে নেওয়া অ্যাপটি নির্বাচিত ছবির কপি পাবে।",
    ProgressPhotoCopy.photoFailure:
        "ছবি খোলা বা সংরক্ষণ করা যায়নি। আবার চেষ্টা করুন।",
    ProgressPhotoCopy.noSavedWeight: "এই তারিখে কোনো ওজন সংরক্ষণ করা হয়নি।",
  },
  'vi': {
    ProgressPhotoCopy.title: "Ảnh tiến trình riêng tư",
    ProgressPhotoCopy.date: "Ngày chụp ảnh",
    ProgressPhotoCopy.linkSavedWeight:
        "Liên kết cân nặng đã lưu trong ngày này",
    ProgressPhotoCopy.empty: "Thêm ảnh để bắt đầu album riêng tư.",
    ProgressPhotoCopy.missing: "Bản sao này không có trên thiết bị này.",
    ProgressPhotoCopy.compare: "So sánh ảnh đã chọn",
    ProgressPhotoCopy.earlier: "Ảnh cũ hơn",
    ProgressPhotoCopy.later: "Ảnh mới hơn",
    ProgressPhotoCopy.removeTitle: "Xóa bản sao riêng tư?",
    ProgressPhotoCopy.removeBody: "Ảnh gốc vẫn ở trong thư viện ảnh của bạn.",
    ProgressPhotoCopy.shareTitle: "Chia sẻ ảnh đã chọn?",
    ProgressPhotoCopy.shareBody:
        "Ứng dụng bạn chọn sẽ nhận bản sao của các ảnh đã chọn.",
    ProgressPhotoCopy.photoFailure: "Không thể mở hoặc lưu ảnh. Hãy thử lại.",
    ProgressPhotoCopy.noSavedWeight: "Chưa có cân nặng được lưu cho ngày này.",
  },
  'th': {
    ProgressPhotoCopy.title: "รูปความคืบหน้าแบบส่วนตัว",
    ProgressPhotoCopy.date: "วันที่ของรูป",
    ProgressPhotoCopy.linkSavedWeight:
        "เชื่อมโยงกับน้ำหนักที่บันทึกไว้ในวันนี้",
    ProgressPhotoCopy.empty: "เพิ่มรูปเพื่อเริ่มอัลบั้มส่วนตัวของคุณ",
    ProgressPhotoCopy.missing: "สำเนานี้ไม่พร้อมใช้งานบนอุปกรณ์นี้",
    ProgressPhotoCopy.compare: "เปรียบเทียบรูปที่เลือก",
    ProgressPhotoCopy.earlier: "รูปก่อนหน้า",
    ProgressPhotoCopy.later: "รูปถัดมา",
    ProgressPhotoCopy.removeTitle: "ลบสำเนาส่วนตัวหรือไม่",
    ProgressPhotoCopy.removeBody: "รูปต้นฉบับยังคงอยู่ในคลังรูปของคุณ",
    ProgressPhotoCopy.shareTitle: "แชร์รูปที่เลือกหรือไม่",
    ProgressPhotoCopy.shareBody: "แอปที่คุณเลือกจะได้รับสำเนารูปที่เลือก",
    ProgressPhotoCopy.photoFailure: "เปิดหรือบันทึกรูปไม่ได้ โปรดลองอีกครั้ง",
    ProgressPhotoCopy.noSavedWeight: "ไม่มีน้ำหนักที่บันทึกไว้สำหรับวันที่นี้",
  },
  'pl': {
    ProgressPhotoCopy.title: "Prywatne zdjęcia postępów",
    ProgressPhotoCopy.date: "Data zdjęcia",
    ProgressPhotoCopy.linkSavedWeight:
        "Powiąż z masą ciała zapisaną w tym dniu",
    ProgressPhotoCopy.empty: "Dodaj zdjęcie, by rozpocząć prywatny album.",
    ProgressPhotoCopy.missing: "Ta kopia nie jest dostępna na tym urządzeniu.",
    ProgressPhotoCopy.compare: "Porównaj wybrane zdjęcia",
    ProgressPhotoCopy.earlier: "Wcześniejsze zdjęcie",
    ProgressPhotoCopy.later: "Późniejsze zdjęcie",
    ProgressPhotoCopy.removeTitle: "Usunąć kopię prywatną?",
    ProgressPhotoCopy.removeBody:
        "Oryginał pozostanie w Twojej bibliotece zdjęć.",
    ProgressPhotoCopy.shareTitle: "Udostępnić wybrane zdjęcia?",
    ProgressPhotoCopy.shareBody:
        "Wybrana aplikacja otrzyma kopie zaznaczonych zdjęć.",
    ProgressPhotoCopy.photoFailure:
        "Nie udało się otworzyć ani zapisać zdjęcia. Spróbuj ponownie.",
    ProgressPhotoCopy.noSavedWeight: "Brak zapisanej masy ciała dla tej daty.",
  },
  'nl': {
    ProgressPhotoCopy.title: "Privéfoto’s van je voortgang",
    ProgressPhotoCopy.date: "Datum van de foto",
    ProgressPhotoCopy.linkSavedWeight:
        "Koppel het gewicht dat op deze datum is opgeslagen",
    ProgressPhotoCopy.empty: "Voeg een foto toe om je privéalbum te beginnen.",
    ProgressPhotoCopy.missing:
        "Deze kopie is op dit apparaat niet beschikbaar.",
    ProgressPhotoCopy.compare: "Vergelijk geselecteerde foto’s",
    ProgressPhotoCopy.earlier: "Oudere foto",
    ProgressPhotoCopy.later: "Nieuwere foto",
    ProgressPhotoCopy.removeTitle: "Privékopie verwijderen?",
    ProgressPhotoCopy.removeBody: "Het origineel blijft in je fotobibliotheek.",
    ProgressPhotoCopy.shareTitle: "De geselecteerde foto’s delen?",
    ProgressPhotoCopy.shareBody:
        "De gekozen app ontvangt kopieën van de geselecteerde foto’s.",
    ProgressPhotoCopy.photoFailure:
        "De foto kon niet worden geopend of opgeslagen. Probeer het opnieuw.",
    ProgressPhotoCopy.noSavedWeight:
        "Voor deze datum is geen gewicht opgeslagen.",
  },
  'uk': {
    ProgressPhotoCopy.title: "Приватні фото прогресу",
    ProgressPhotoCopy.date: "Дата фото",
    ProgressPhotoCopy.linkSavedWeight:
        "Пов’язати з вагою, збереженою на цю дату",
    ProgressPhotoCopy.empty: "Додайте фото, щоб створити приватний альбом.",
    ProgressPhotoCopy.missing: "Ця копія недоступна на цьому пристрої.",
    ProgressPhotoCopy.compare: "Порівняти вибрані фото",
    ProgressPhotoCopy.earlier: "Раніше фото",
    ProgressPhotoCopy.later: "Пізніше фото",
    ProgressPhotoCopy.removeTitle: "Видалити приватну копію?",
    ProgressPhotoCopy.removeBody: "Оригінал залишиться у вашій фототеці.",
    ProgressPhotoCopy.shareTitle: "Поділитися вибраними фото?",
    ProgressPhotoCopy.shareBody:
        "Вибрана програма отримає копії вибраних фото.",
    ProgressPhotoCopy.photoFailure:
        "Не вдалося відкрити або зберегти фото. Спробуйте ще раз.",
    ProgressPhotoCopy.noSavedWeight: "На цю дату вагу не збережено.",
  },
};
