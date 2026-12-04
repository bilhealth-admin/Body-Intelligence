import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/localization/bil_locale_policy.dart';
import '../../../../app/services/wearable_diary_phone_provider.dart';
import '../../../../shared/widgets/premium_surface.dart';

class WearableDiaryRuntime extends ConsumerStatefulWidget {
  const WearableDiaryRuntime({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<WearableDiaryRuntime> createState() =>
      _WearableDiaryRuntimeState();
}

class _WearableDiaryRuntimeState extends ConsumerState<WearableDiaryRuntime> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(wearableDiaryPhoneProvider).start());
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class WearableDiaryControl extends ConsumerWidget {
  const WearableDiaryControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.watch(wearableDiaryPhoneProvider);
    final tag = BilLocalePolicy.canonicalTag(Localizations.localeOf(context));
    final (link, directions, linked, unlink) =
        wearableDiaryPairingCopy[tag] ?? wearableDiaryPairingCopy['en']!;
    return ListenableBuilder(
      listenable: phone,
      builder: (context, _) {
        if (!phone.canPair) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: PremiumSurface(
            child: ListTile(
              leading: const Icon(Icons.watch_outlined),
              title: Text(phone.paired ? linked : link),
              subtitle: phone.pairing ? Text(directions) : null,
              onTap: phone.paired || phone.pairing
                  ? null
                  : phone.openPairingWindow,
              trailing: phone.paired
                  ? TextButton(
                      onPressed: () async {
                        final success = await phone.unlink();
                        if (!success && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(context.strings.text('Try again')),
                            ),
                          );
                        }
                      },
                      child: Text(unlink),
                    )
                  : null,
            ),
          ),
        );
      },
    );
  }
}

const wearableDiaryPairingCopy = <String, (String, String, String, String)>{
  'ar': (
    'اربط ساعة',
    'افتح BIL على ساعتك واختر «ربط» خلال دقيقتين.',
    'الساعة مرتبطة',
    'إلغاء ربط الساعة',
  ),
  'en': (
    'Link a watch',
    'Open BIL on your watch and select Pair within two minutes.',
    'Watch linked',
    'Unlink watch',
  ),
  'fr': (
    'Associer une montre',
    'Ouvrez BIL sur votre montre et choisissez Associer dans les deux minutes.',
    'Montre associée',
    'Dissocier la montre',
  ),
  'es': (
    'Vincular un reloj',
    'Abre BIL en tu reloj y elige Vincular en los próximos dos minutos.',
    'Reloj vinculado',
    'Desvincular reloj',
  ),
  'tr': (
    'Saat bağla',
    'Saatinde BIL’i aç ve iki dakika içinde Eşleştir’i seç.',
    'Saat bağlı',
    'Saat bağlantısını kaldır',
  ),
  'de': (
    'Uhr koppeln',
    'Öffne BIL auf deiner Uhr und wähle innerhalb von zwei Minuten Koppeln.',
    'Uhr gekoppelt',
    'Uhr entkoppeln',
  ),
  'it': (
    'Collega un orologio',
    'Apri BIL sull’orologio e seleziona Abbina entro due minuti.',
    'Orologio collegato',
    'Scollega orologio',
  ),
  'pt-BR': (
    'Vincular um relógio',
    'Abra o BIL no relógio e selecione Parear em até dois minutos.',
    'Relógio vinculado',
    'Desvincular relógio',
  ),
  'pt-PT': (
    'Associar um relógio',
    'Abre o BIL no relógio e escolhe Emparelhar no prazo de dois minutos.',
    'Relógio associado',
    'Desassociar relógio',
  ),
  'ur': (
    'گھڑی منسلک کریں',
    'اپنی گھڑی پر BIL کھولیں اور دو منٹ کے اندر جوڑنے کا اختیار منتخب کریں۔',
    'گھڑی منسلک ہے',
    'گھڑی منقطع کریں',
  ),
  'fa': (
    'اتصال ساعت',
    'BIL را روی ساعت باز کنید و ظرف دو دقیقه «جفت‌سازی» را بزنید.',
    'ساعت متصل است',
    'قطع اتصال ساعت',
  ),
  'hi': (
    'घड़ी जोड़ें',
    'अपनी घड़ी पर BIL खोलें और दो मिनट के भीतर जोड़ने का विकल्प चुनें।',
    'घड़ी जुड़ गई',
    'घड़ी हटाएँ',
  ),
  'id': (
    'Hubungkan jam tangan',
    'Buka BIL di jam tangan dan pilih Pasangkan dalam dua menit.',
    'Jam tangan terhubung',
    'Putuskan hubungan jam tangan',
  ),
  'ms': (
    'Pautkan jam tangan',
    'Buka BIL pada jam tangan dan pilih Pasangkan dalam masa dua minit.',
    'Jam tangan dipautkan',
    'Nyahpaut jam tangan',
  ),
  'ja': (
    'ウォッチを接続',
    'ウォッチでBILを開き、2分以内に「ペアリング」を選択してください。',
    'ウォッチ接続済み',
    'ウォッチの接続を解除',
  ),
  'ko': ('워치 연결', '워치에서 BIL을 열고 2분 이내에 페어링을 선택하세요.', '워치 연결됨', '워치 연결 해제'),
  'zh-Hans': ('连接手表', '在手表上打开 BIL，并在两分钟内选择“配对”。', '手表已连接', '取消连接手表'),
  'zh-Hant': ('連結手錶', '在手錶上開啟 BIL，並在兩分鐘內選擇「配對」。', '手錶已連結', '取消連結手錶'),
  'ru': (
    'Подключить часы',
    'Откройте BIL на часах и выберите сопряжение в течение двух минут.',
    'Часы подключены',
    'Отключить часы',
  ),
  'bn': (
    'ঘড়ি সংযুক্ত করুন',
    'ঘড়িতে BIL খুলে দুই মিনিটের মধ্যে জোড়া লাগানোর অপশন বেছে নিন।',
    'ঘড়ি সংযুক্ত হয়েছে',
    'ঘড়ির সংযোগ বিচ্ছিন্ন করুন',
  ),
  'vi': (
    'Liên kết đồng hồ',
    'Mở BIL trên đồng hồ và chọn Ghép đôi trong vòng hai phút.',
    'Đã liên kết đồng hồ',
    'Hủy liên kết đồng hồ',
  ),
  'th': (
    'เชื่อมต่อนาฬิกา',
    'เปิด BIL บนนาฬิกาแล้วเลือกจับคู่ภายในสองนาที',
    'เชื่อมต่อนาฬิกาแล้ว',
    'ยกเลิกการเชื่อมต่อนาฬิกา',
  ),
  'pl': (
    'Połącz zegarek',
    'Otwórz BIL na zegarku i wybierz Paruj w ciągu dwóch minut.',
    'Zegarek połączony',
    'Rozłącz zegarek',
  ),
  'nl': (
    'Horloge koppelen',
    'Open BIL op je horloge en kies binnen twee minuten Koppelen.',
    'Horloge gekoppeld',
    'Horloge ontkoppelen',
  ),
  'uk': (
    'Підключити годинник',
    'Відкрийте BIL на годиннику й виберіть сполучення протягом двох хвилин.',
    'Годинник підключено',
    'Від’єднати годинник',
  ),
};
