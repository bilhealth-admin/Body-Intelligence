/// Information about the submitted request. Credit state comes from a separate
/// owner-scoped receipt and cannot be inferred from a provider timeout.
abstract final class CoachProviderTimeout {
  static bool matches(int status, String? code) =>
      status == 503 && code == 'provider_timeout';

  static String message(String tag) {
    final normalized = tag.replaceAll('_', '-').toLowerCase();
    return _copy[normalized] ??
        _copy[normalized.split('-').first] ??
        _copy['en']!;
  }

  static const _copy = {
    'en':
        'The Coach ran out of time before it could answer. Check the request status before sending it again.',
    'ar':
        'انتهت المهلة قبل أن يجيب المدرب. تحقّق من حالة الطلب قبل إرساله مجددًا.',
    'fr':
        'Le Coach n’a pas pu répondre à temps. Vérifiez le statut de la demande avant de la renvoyer.',
    'es':
        'El Coach no pudo responder a tiempo. Comprueba el estado de la solicitud antes de volver a enviarla.',
    'tr':
        'Koç zamanında yanıt veremedi. Yeniden göndermeden önce isteğin durumunu kontrol edin.',
    'de':
        'Der Coach konnte nicht rechtzeitig antworten. Prüfe den Status der Anfrage, bevor du sie erneut sendest.',
    'it':
        'Il Coach non ha risposto in tempo. Controlla lo stato della richiesta prima di inviarla di nuovo.',
    'pt-br':
        'O Coach não respondeu a tempo. Confira o status da solicitação antes de enviá-la novamente.',
    'pt-pt':
        'O Coach não respondeu a tempo. Verifique o estado do pedido antes de o enviar novamente.',
    'ur':
        'کوچ مقررہ وقت میں جواب نہیں دے سکا۔ درخواست دوبارہ بھیجنے سے پہلے اس کی حالت دیکھیں۔',
    'fa':
        'مربی در زمان تعیین‌شده پاسخ نداد. پیش از ارسال دوباره، وضعیت درخواست را بررسی کنید.',
    'hi':
        'कोच समय पर जवाब नहीं दे सका। दोबारा भेजने से पहले अनुरोध की स्थिति जाँचें।',
    'id':
        'Coach tidak sempat menjawab. Periksa status permintaan sebelum mengirimnya kembali.',
    'ms':
        'Jurulatih tidak sempat menjawab. Semak status permintaan sebelum menghantarnya semula.',
    'ja': 'コーチは時間内に回答できませんでした。再送する前にリクエストの状態を確認してください。',
    'ko': '코치가 제한 시간 안에 답하지 못했습니다. 다시 보내기 전에 요청 상태를 확인하세요.',
    'zh-hans': '教练未能在时限内回答。请先查看请求状态，再决定是否重新发送。',
    'zh-hant': '教練未能在時限內回答。請先查看請求狀態，再決定是否重新傳送。',
    'ru':
        'Тренер не успел ответить. Проверьте статус запроса, прежде чем отправлять его ещё раз.',
    'bn':
        'কোচ নির্ধারিত সময়ে উত্তর দিতে পারেননি। আবার পাঠানোর আগে অনুরোধের অবস্থা দেখুন।',
    'vi':
        'Huấn luyện viên chưa kịp trả lời. Hãy kiểm tra trạng thái yêu cầu trước khi gửi lại.',
    'th': 'โค้ชตอบไม่ทันภายในเวลาที่กำหนด โปรดตรวจสอบสถานะคำขอก่อนส่งอีกครั้ง',
    'pl':
        'Trener nie zdążył odpowiedzieć. Sprawdź status prośby przed jej ponownym wysłaniem.',
    'nl':
        'De coach kon niet op tijd antwoorden. Controleer de status van je verzoek voordat je het opnieuw verstuurt.',
    'uk':
        'Тренер не встиг відповісти. Перевірте стан запиту, перш ніж надсилати його ще раз.',
  };
}
