import 'package:flutter/material.dart';

import '../../../app/localization/bil_locale_policy.dart';

void showCommunityPushTapUnavailable(BuildContext context) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      key: const Key('verified-community-notification-unavailable'),
      content: Text(
        _unavailable[BilLocalePolicy.canonicalTag(
              Localizations.localeOf(context),
            )] ??
            _unavailable['en']!,
      ),
    ),
  );
}

const _unavailable = <String, String>{
  'ar': 'هذا الإشعار غير متاح.',
  'en': 'This notification is unavailable.',
  'fr': 'Cette notification n’est pas disponible.',
  'es': 'Esta notificación no está disponible.',
  'tr': 'Bu bildirim kullanılamıyor.',
  'de': 'Diese Benachrichtigung ist nicht verfügbar.',
  'it': 'Questa notifica non è disponibile.',
  'pt-BR': 'Esta notificação não está disponível.',
  'pt-PT': 'Esta notificação está indisponível.',
  'ur': 'یہ اطلاع دستیاب نہیں ہے۔',
  'fa': 'این اعلان در دسترس نیست.',
  'hi': 'यह सूचना उपलब्ध नहीं है।',
  'id': 'Notifikasi ini tidak tersedia.',
  'ms': 'Pemberitahuan ini tidak tersedia.',
  'ja': 'この通知は利用できません。',
  'ko': '이 알림은 사용할 수 없습니다.',
  'zh-Hans': '此通知不可用。',
  'zh-Hant': '此通知無法使用。',
  'ru': 'Это уведомление недоступно.',
  'bn': 'এই বিজ্ঞপ্তিটি উপলভ্য নয়।',
  'vi': 'Thông báo này không khả dụng.',
  'th': 'ไม่สามารถเปิดการแจ้งเตือนนี้ได้',
  'pl': 'To powiadomienie jest niedostępne.',
  'nl': 'Deze melding is niet beschikbaar.',
  'uk': 'Це сповіщення недоступне.',
};
