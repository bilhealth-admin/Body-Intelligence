import '../../../app/localization/bil_locale_policy.dart';

abstract final class CommunityReportReceiptCopy {
  static const alreadyReported =
      'You already reported this item. Your new note was not added.';
  static const onFile = 'Your report is on file.';
  static const retainedNote =
      'Moderators can review the report and the original note on file. Submitting again keeps that note.';

  static const values = <String, String>{
    'en': alreadyReported,
    'ar': 'سبق أن أبلغت عن هذا العنصر. لم تُضف ملاحظتك الجديدة.',
    'fr':
        'Vous avez déjà signalé cet élément. Votre nouvelle note n’a pas été ajoutée.',
    'es': 'Ya denunciaste este elemento. Tu nueva nota no se añadió.',
    'tr': 'Bu öğeyi zaten bildirdiniz. Yeni notunuz eklenmedi.',
    'de':
        'Du hast diesen Inhalt bereits gemeldet. Deine neue Notiz wurde nicht hinzugefügt.',
    'it':
        'Hai già segnalato questo elemento. La nuova nota non è stata aggiunta.',
    'pt-BR':
        'Você já denunciou este item. Sua nova observação não foi adicionada.',
    'pt-PT': 'Já denunciou este item. A sua nova nota não foi adicionada.',
    'ur':
        'آپ اس آئٹم کی پہلے ہی رپورٹ کر چکے ہیں۔ آپ کا نیا نوٹ شامل نہیں ہوا۔',
    'fa': 'قبلاً این مورد را گزارش کرده‌اید. یادداشت جدید شما اضافه نشد.',
    'hi':
        'आप इस आइटम की रिपोर्ट पहले ही कर चुके हैं। आपका नया नोट नहीं जोड़ा गया।',
    'id':
        'Anda sudah melaporkan item ini. Catatan baru Anda tidak ditambahkan.',
    'ms': 'Anda sudah melaporkan item ini. Nota baharu anda tidak ditambahkan.',
    'ja': 'この項目はすでに報告済みです。新しいメモは追加されませんでした。',
    'ko': '이미 신고한 항목입니다. 새 메모는 추가되지 않았습니다.',
    'zh-Hans': '你已举报此内容。新备注未添加。',
    'zh-Hant': '你已檢舉此內容。新備註未新增。',
    'ru': 'Вы уже пожаловались на этот элемент. Новое примечание не добавлено.',
    'bn':
        'আপনি ইতিমধ্যে এই আইটেমটি রিপোর্ট করেছেন। আপনার নতুন নোট যোগ করা হয়নি।',
    'vi': 'Bạn đã báo cáo mục này. Ghi chú mới của bạn chưa được thêm.',
    'th': 'คุณรายงานรายการนี้แล้ว ระบบไม่ได้เพิ่มหมายเหตุใหม่ของคุณ',
    'pl':
        'Ten element został już przez Ciebie zgłoszony. Nowa notatka nie została dodana.',
    'nl': 'Je hebt dit item al gemeld. Je nieuwe notitie is niet toegevoegd.',
    'uk': 'Ви вже поскаржилися на цей елемент. Нову примітку не додано.',
  };

  static const recorded = <String, (String receipt, String notice)>{
    'en': (onFile, retainedNote),
    'ar': (
      'بلاغك مسجّل.',
      'يمكن للمشرفين مراجعة البلاغ وملاحظته الأصلية. تبقى تلك الملاحظة عند تكرار البلاغ.',
    ),
    'fr': (
      'Votre signalement est enregistré.',
      'Les modérateurs peuvent consulter le signalement et sa note initiale. Un nouvel envoi conserve cette note.',
    ),
    'es': (
      'Tu denuncia está registrada.',
      'El equipo de moderación puede revisar la denuncia y la nota original. Al volver a enviarla, esa nota se conserva.',
    ),
    'tr': (
      'Bildiriminiz kayıtlı.',
      'Moderatörler bildirimi ve ilk notu inceleyebilir. Tekrar göndermek bu notu korur.',
    ),
    'de': (
      'Deine Meldung ist erfasst.',
      'Das Moderationsteam kann die Meldung und die ursprüngliche Notiz prüfen. Beim erneuten Senden bleibt diese Notiz erhalten.',
    ),
    'it': (
      'La tua segnalazione è registrata.',
      'I moderatori possono esaminare la segnalazione e la nota originale. Un nuovo invio mantiene quella nota.',
    ),
    'pt-BR': (
      'Sua denúncia está registrada.',
      'A moderação pode analisar a denúncia e a observação original. Um novo envio mantém essa observação.',
    ),
    'pt-PT': (
      'A sua denúncia está registada.',
      'A moderação pode analisar a denúncia e a nota inicial. Um novo envio mantém essa nota.',
    ),
    'ur': (
      'آپ کی رپورٹ درج ہے۔',
      'نگران رپورٹ اور اصل نوٹ دیکھ سکتے ہیں۔ دوبارہ بھیجنے پر یہی نوٹ برقرار رہتا ہے۔',
    ),
    'fa': (
      'گزارش شما ثبت شده است.',
      'ناظران می‌توانند گزارش و یادداشت اولیه را بررسی کنند. با ارسال دوباره، همان یادداشت حفظ می‌شود.',
    ),
    'hi': (
      'आपकी रिपोर्ट दर्ज है।',
      'मॉडरेटर रिपोर्ट और उसका मूल नोट देख सकते हैं। दोबारा भेजने पर वही नोट रहता है।',
    ),
    'id': (
      'Laporan Anda tercatat.',
      'Moderator dapat meninjau laporan dan catatan awalnya. Pengiriman ulang mempertahankan catatan itu.',
    ),
    'ms': (
      'Laporan anda telah direkodkan.',
      'Moderator boleh menyemak laporan dan nota asal. Menghantar semula akan mengekalkan nota itu.',
    ),
    'ja': ('報告は記録されています。', 'モデレーターは報告と最初のメモを確認できます。再送信してもそのメモは保持されます。'),
    'ko': (
      '신고가 기록되어 있습니다.',
      '관리자는 신고와 최초 메모를 검토할 수 있습니다. 다시 제출해도 해당 메모가 유지됩니다.',
    ),
    'zh-Hans': ('你的举报已记录。', '审核人员可以查看举报及原始备注。再次提交时会保留原备注。'),
    'zh-Hant': ('你的檢舉已記錄。', '審核人員可以查看檢舉及原始備註。再次提交時會保留原備註。'),
    'ru': (
      'Ваша жалоба зарегистрирована.',
      'Модераторы могут проверить жалобу и исходное примечание. Повторная отправка сохраняет это примечание.',
    ),
    'bn': (
      'আপনার রিপোর্ট নথিভুক্ত আছে।',
      'মডারেটররা রিপোর্ট ও মূল নোট পর্যালোচনা করতে পারেন। আবার পাঠালেও সেই নোটটি থাকে।',
    ),
    'vi': (
      'Báo cáo của bạn đã được ghi nhận.',
      'Nhóm kiểm duyệt có thể xem báo cáo và ghi chú ban đầu. Gửi lại sẽ giữ nguyên ghi chú đó.',
    ),
    'th': (
      'ระบบบันทึกรายงานของคุณแล้ว',
      'ผู้ดูแลสามารถตรวจสอบรายงานและหมายเหตุเดิมได้ การส่งซ้ำจะคงหมายเหตุเดิมไว้',
    ),
    'pl': (
      'Twoje zgłoszenie jest zapisane.',
      'Moderatorzy mogą sprawdzić zgłoszenie i pierwotną notatkę. Ponowne wysłanie zachowuje tę notatkę.',
    ),
    'nl': (
      'Je melding is geregistreerd.',
      'Moderators kunnen de melding en de oorspronkelijke notitie bekijken. Bij opnieuw verzenden blijft die notitie staan.',
    ),
    'uk': (
      'Вашу скаргу зареєстровано.',
      'Модератори можуть переглянути скаргу й початкову примітку. Повторне надсилання зберігає цю примітку.',
    ),
  };

  static String? resolve(String source, String localeTag) {
    if (!const {alreadyReported, onFile, retainedNote}.contains(source)) {
      return null;
    }
    final tag = BilLocalePolicy.canonicalSupportedTag(localeTag);
    if (tag == null) return null;
    return switch (source) {
      alreadyReported => values[tag],
      onFile => recorded[tag]?.$1,
      retainedNote => recorded[tag]?.$2,
      _ => null,
    };
  }
}
