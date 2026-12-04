/// Localized terminal outcomes, separate from catalog and in-flight copy.
/// These messages never imply that cancelled or unconfirmed restoration
/// verified an empty purchase history or changed account access.
abstract final class BilStoreTerminalCopy {
  static String? text(String locale, String key) {
    final language = locale.split('-').first;
    final restoreOutcome = _restoreOutcomeCopy[key];
    if (restoreOutcome != null) {
      return restoreOutcome[locale] ??
          restoreOutcome[language] ??
          restoreOutcome['en']!;
    }
    if (key == 'purchase_verified') {
      return _extendedPurchaseVerifiedCopy[locale] ??
          _extendedPurchaseVerifiedCopy[language];
    }
    return null;
  }

  // Terminal verification copy is deliberately independent of the older
  // RuntimeCopy sentence that also claimed access was still updating.
  static const _extendedPurchaseVerifiedCopy = <String, String>{
    'de': 'Kauf verifiziert.',
    'it': 'Acquisto verificato.',
    'pt-br': 'Compra verificada.',
    'pt-pt': 'Compra verificada.',
    'ur': 'خریداری کی تصدیق ہو گئی۔',
    'fa': 'خرید تأیید شد.',
    'hi': 'खरीद सत्यापित.',
    'id': 'Pembelian terverifikasi.',
    'ms': 'Pembelian disahkan.',
    'ja': '購入確認済み。',
    'ko': '구매가 확인되었습니다.',
    'zh-hans': '购买已验证。',
    'zh-hant': '購買已驗證。',
    'ru': 'Покупка подтверждена.',
    'bn': 'ক্রয় যাচাই করা হয়েছে।',
    'vi': 'Đã xác minh mua hàng.',
    'th': 'ยืนยันการซื้อแล้ว',
    'pl': 'Zakup zweryfikowany.',
    'nl': 'Aankoop geverifieerd.',
    'uk': 'Покупка перевірена.',
  };

  static const _restoreOutcomeCopy = <String, Map<String, String>>{
    'restore_blocked_busy': {
      'en':
          'Restore is unavailable while a store transaction is processing. Try again when it finishes.',
      'ar':
          'لا تتاح الاستعادة أثناء معالجة معاملة في المتجر. أعد المحاولة بعد انتهائها.',
      'fr':
          'La restauration est indisponible pendant le traitement d’une transaction. Réessayez lorsqu’elle sera terminée.',
      'es':
          'La restauración no está disponible mientras se procesa una transacción. Inténtalo cuando termine.',
      'tr':
          'Bir mağaza işlemi sürerken geri yükleme kullanılamaz. İşlem bitince yeniden deneyin.',
      'de':
          'Während eine Store-Transaktion verarbeitet wird, ist die Wiederherstellung nicht verfügbar. Versuche es danach erneut.',
      'it':
          'Il ripristino non è disponibile mentre è in corso una transazione. Riprova al termine.',
      'pt-br':
          'A restauração fica indisponível enquanto uma transação está sendo processada. Tente novamente quando terminar.',
      'pt-pt':
          'O restauro não está disponível enquanto uma transação está a ser processada. Tente novamente quando terminar.',
      'ur':
          'اسٹور کی ٹرانزیکشن جاری ہونے پر بحالی دستیاب نہیں۔ مکمل ہونے پر دوبارہ کوشش کریں۔',
      'fa':
          'تا وقتی تراکنش فروشگاه در حال پردازش است، بازیابی در دسترس نیست. پس از پایان دوباره تلاش کنید.',
      'hi':
          'स्टोर लेनदेन के संसाधित होने तक पुनर्स्थापना उपलब्ध नहीं है। पूरा होने पर फिर प्रयास करें।',
      'id':
          'Pemulihan tidak tersedia saat transaksi toko sedang diproses. Coba lagi setelah selesai.',
      'ms':
          'Pemulihan tidak tersedia semasa transaksi kedai sedang diproses. Cuba lagi selepas selesai.',
      'ja': 'ストアの取引処理中は復元できません。処理の完了後にもう一度お試しください。',
      'ko': '스토어 거래를 처리하는 동안에는 복원할 수 없습니다. 처리가 끝나면 다시 시도하세요.',
      'zh-hans': '商店交易处理中，暂时无法恢复。交易完成后请重试。',
      'zh-hant': '商店交易處理中，暫時無法還原。交易完成後請重試。',
      'ru':
          'Восстановление недоступно, пока обрабатывается транзакция магазина. Повторите попытку после её завершения.',
      'bn':
          'স্টোর লেনদেন প্রক্রিয়াধীন থাকলে পুনরুদ্ধার করা যাবে না। শেষ হলে আবার চেষ্টা করুন।',
      'vi':
          'Không thể khôi phục khi giao dịch cửa hàng đang được xử lý. Hãy thử lại sau khi giao dịch hoàn tất.',
      'th':
          'ไม่สามารถกู้คืนได้ขณะกำลังดำเนินธุรกรรมของร้านค้า โปรดลองอีกครั้งเมื่อเสร็จสิ้น',
      'pl':
          'Przywracanie jest niedostępne podczas przetwarzania transakcji sklepu. Spróbuj ponownie po jej zakończeniu.',
      'nl':
          'Herstellen is niet beschikbaar zolang een winkeltransactie wordt verwerkt. Probeer het opnieuw zodra deze is afgerond.',
      'uk':
          'Відновлення недоступне під час обробки транзакції магазину. Спробуйте ще раз після її завершення.',
    },
    'restore_expired': {
      'en': 'We found a store purchase, but its subscription has expired.',
      'ar': 'عثرنا على عملية شراء في المتجر، لكن اشتراكها منتهٍ.',
      'fr': 'Un achat a été trouvé, mais son abonnement a expiré.',
      'es': 'Encontramos una compra, pero su suscripción ha caducado.',
      'tr': 'Bir mağaza satın alımı bulundu, ancak aboneliğinin süresi dolmuş.',
      'de': 'Ein Store-Kauf wurde gefunden, aber das Abo ist abgelaufen.',
      'it':
          'Abbiamo trovato un acquisto, ma il relativo abbonamento è scaduto.',
      'pt-br': 'Encontramos uma compra, mas a assinatura expirou.',
      'pt-pt': 'Foi encontrada uma compra, mas a subscrição expirou.',
      'ur': 'اسٹور کی خریداری ملی، لیکن اس کی رکنیت ختم ہو چکی ہے۔',
      'fa': 'خریدی از فروشگاه پیدا شد، اما اشتراک آن منقضی شده است.',
      'hi': 'स्टोर की खरीद मिली, लेकिन उसकी सदस्यता समाप्त हो गई है।',
      'id': 'Pembelian toko ditemukan, tetapi langganannya telah berakhir.',
      'ms': 'Pembelian kedai ditemui, tetapi langganannya telah tamat.',
      'ja': '購入履歴が見つかりましたが、サブスクリプションの期限が切れています。',
      'ko': '스토어 구매 내역을 찾았지만 구독이 만료되었습니다.',
      'zh-hans': '找到了商店购买记录，但其订阅已过期。',
      'zh-hant': '已找到商店購買記錄，但其訂閱已到期。',
      'ru': 'Покупка найдена, но срок действия подписки истёк.',
      'bn': 'স্টোরে কেনাকাটা পাওয়া গেছে, তবে এর সাবস্ক্রিপশনের মেয়াদ শেষ।',
      'vi': 'Đã tìm thấy giao dịch mua, nhưng gói đăng ký đã hết hạn.',
      'th': 'พบรายการซื้อจากร้านค้าแล้ว แต่การสมัครสมาชิกหมดอายุแล้ว',
      'pl': 'Znaleziono zakup, ale jego subskrypcja wygasła.',
      'nl': 'Er is een aankoop gevonden, maar het abonnement is verlopen.',
      'uk': 'Покупку знайдено, але термін дії підписки минув.',
    },
    'restore_inactive': {
      'en':
          'We found a store purchase, but it does not grant an active subscription.',
      'ar': 'عثرنا على عملية شراء في المتجر، لكنها لا تمنح اشتراكًا نشطًا.',
      'fr':
          'Un achat a été trouvé, mais il ne donne pas accès à un abonnement actif.',
      'es': 'Encontramos una compra, pero no concede una suscripción activa.',
      'tr':
          'Bir mağaza satın alımı bulundu, ancak etkin bir abonelik sağlamıyor.',
      'de': 'Ein Store-Kauf wurde gefunden, gewährt aber kein aktives Abo.',
      'it':
          'Abbiamo trovato un acquisto, ma non concede un abbonamento attivo.',
      'pt-br':
          'Encontramos uma compra, mas ela não concede uma assinatura ativa.',
      'pt-pt':
          'Foi encontrada uma compra, mas não dá acesso a uma subscrição ativa.',
      'ur': 'اسٹور کی خریداری ملی، لیکن اس سے فعال رکنیت نہیں ملتی۔',
      'fa': 'خریدی از فروشگاه پیدا شد، اما اشتراک فعالی ارائه نمی‌کند.',
      'hi': 'स्टोर की खरीद मिली, लेकिन इससे सक्रिय सदस्यता नहीं मिलती।',
      'id':
          'Pembelian toko ditemukan, tetapi tidak memberikan langganan aktif.',
      'ms': 'Pembelian kedai ditemui, tetapi tidak memberikan langganan aktif.',
      'ja': '購入履歴が見つかりましたが、有効なサブスクリプションは復元されません。',
      'ko': '스토어 구매 내역을 찾았지만 활성 구독은 제공되지 않습니다.',
      'zh-hans': '找到了商店购买记录，但该记录无法提供有效订阅。',
      'zh-hant': '已找到商店購買記錄，但該記錄無法提供有效訂閱。',
      'ru': 'Покупка найдена, но она не предоставляет действующую подписку.',
      'bn':
          'স্টোরে কেনাকাটা পাওয়া গেছে, তবে এটি সক্রিয় সাবস্ক্রিপশন দেয় না।',
      'vi':
          'Đã tìm thấy giao dịch mua, nhưng giao dịch này không cấp gói đăng ký đang hoạt động.',
      'th':
          'พบรายการซื้อจากร้านค้าแล้ว แต่ไม่ได้ให้สิทธิ์การสมัครสมาชิกที่ใช้งานอยู่',
      'pl': 'Znaleziono zakup, ale nie zapewnia on aktywnej subskrypcji.',
      'nl':
          'Er is een aankoop gevonden, maar deze geeft geen actief abonnement.',
      'uk': 'Покупку знайдено, але вона не надає активної підписки.',
    },
    'restore_cancelled': {
      'en': 'Restore was cancelled.',
      'ar': 'أُلغيت استعادة المشتريات.',
      'fr': 'La restauration a été annulée.',
      'es': 'Se canceló la restauración.',
      'tr': 'Geri yükleme iptal edildi.',
      'de': 'Die Wiederherstellung wurde abgebrochen.',
      'it': 'Il ripristino è stato annullato.',
      'pt-br': 'A restauração foi cancelada.',
      'pt-pt': 'O restauro foi cancelado.',
      'ur': 'بحالی منسوخ کر دی گئی۔',
      'fa': 'بازیابی لغو شد.',
      'hi': 'पुनर्स्थापना रद्द कर दी गई।',
      'id': 'Pemulihan dibatalkan.',
      'ms': 'Pemulihan dibatalkan.',
      'ja': '復元はキャンセルされました。',
      'ko': '복원이 취소되었습니다.',
      'zh-hans': '恢复已取消。',
      'zh-hant': '還原已取消。',
      'ru': 'Восстановление отменено.',
      'bn': 'পুনরুদ্ধার বাতিল করা হয়েছে।',
      'vi': 'Đã hủy khôi phục.',
      'th': 'ยกเลิกการกู้คืนแล้ว',
      'pl': 'Przywracanie zostało anulowane.',
      'nl': 'Herstellen is geannuleerd.',
      'uk': 'Відновлення скасовано.',
    },
    'restore_unconfirmed': {
      'en': 'Restoration was not confirmed. You can try again.',
      'ar': 'لم يتم تأكيد الاستعادة. يمكنك المحاولة مجددًا.',
      'fr': 'La restauration n’a pas été confirmée. Vous pouvez réessayer.',
      'es': 'No se confirmó la restauración. Puedes volver a intentarlo.',
      'tr': 'Geri yükleme doğrulanmadı. Yeniden deneyebilirsiniz.',
      'de':
          'Die Wiederherstellung wurde nicht bestätigt. Du kannst es erneut versuchen.',
      'it': 'Il ripristino non è stato confermato. Puoi riprovare.',
      'pt-br': 'A restauração não foi confirmada. Você pode tentar novamente.',
      'pt-pt': 'O restauro não foi confirmado. Pode tentar novamente.',
      'ur': 'بحالی کی تصدیق نہیں ہوئی۔ آپ دوبارہ کوشش کر سکتے ہیں۔',
      'fa': 'بازیابی تأیید نشد. می‌توانید دوباره تلاش کنید.',
      'hi': 'पुनर्स्थापना की पुष्टि नहीं हुई। आप फिर कोशिश कर सकते हैं।',
      'id': 'Pemulihan belum dikonfirmasi. Anda dapat mencoba lagi.',
      'ms': 'Pemulihan belum disahkan. Anda boleh cuba lagi.',
      'ja': '復元は確認されませんでした。もう一度お試しいただけます。',
      'ko': '복원이 확인되지 않았습니다. 다시 시도할 수 있습니다.',
      'zh-hans': '恢复尚未确认。您可以重试。',
      'zh-hant': '尚未確認還原。您可以再試一次。',
      'ru': 'Восстановление не подтверждено. Можно попробовать ещё раз.',
      'bn': 'পুনরুদ্ধার নিশ্চিত হয়নি। আপনি আবার চেষ্টা করতে পারেন।',
      'vi': 'Chưa xác nhận việc khôi phục. Bạn có thể thử lại.',
      'th': 'ยังไม่ได้ยืนยันการกู้คืน คุณสามารถลองอีกครั้งได้',
      'pl': 'Przywracanie nie zostało potwierdzone. Możesz spróbować ponownie.',
      'nl': 'Het herstel is niet bevestigd. Je kunt het opnieuw proberen.',
      'uk': 'Відновлення не підтверджено. Можна спробувати ще раз.',
    },
  };
}
