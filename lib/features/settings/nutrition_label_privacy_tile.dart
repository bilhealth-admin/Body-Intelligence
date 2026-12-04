import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/localization/app_localizations.dart';
import '../community/services/community_owner_operation.dart';
import '../nutrition/presentation/meal_vision_consent_gate.dart';

class NutritionLabelPrivacyTile extends StatefulWidget {
  const NutritionLabelPrivacyTile({super.key});

  @override
  State<NutritionLabelPrivacyTile> createState() =>
      _NutritionLabelPrivacyTileState();
}

class _NutritionLabelPrivacyTileState extends State<NutritionLabelPrivacyTile> {
  late final SupabaseClient? _client = mealVisionConsentClient();
  StreamSubscription<AuthState>? _auth;
  String? _owner;
  int _visit = 0;
  bool? _granted;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final client = _client;
    if (client == null) return;
    _owner = client.auth.currentUser?.id;
    unawaited(_load(client, _owner, _visit));
    _auth = client.auth.onAuthStateChange.listen((event) {
      final next = event.session?.user.id;
      if (!mounted || next == _owner) return;
      setState(() {
        _owner = next;
        _visit++;
        _granted = null;
        _saving = false;
      });
      unawaited(_load(client, next, _visit));
    });
  }

  bool _isCurrent(String owner, int visit) =>
      mounted &&
      _owner == owner &&
      _visit == visit &&
      _client?.auth.currentUser?.id == owner;

  Future<void> _load(SupabaseClient client, String? owner, int visit) async {
    if (owner == null) return;
    try {
      final receipt = await CommunityOwnerOperation.run(
        client: client,
        ownerId: owner,
        isCurrentOwner: () => _isCurrent(owner, visit),
        action: (operation) => client
            .from('bil_consent_receipts')
            .select('granted')
            .eq('user_id', operation.ownerId!)
            .eq('purpose', 'nutrition_label_ocr')
            .eq('policy_version', '1')
            .maybeSingle()
            .timeout(const Duration(seconds: 8)),
      );
      if (_isCurrent(owner, visit)) {
        setState(() => _granted = receipt?['granted'] as bool?);
      }
    } on Object {
      // An unknown or failed read never displays another account's receipt.
    }
  }

  Future<void> _withdraw() async {
    final owner = _owner;
    final visit = _visit;
    final client = _client;
    if (_saving ||
        _granted != true ||
        client == null ||
        owner == null ||
        !_isCurrent(owner, visit)) {
      return;
    }
    setState(() => _saving = true);
    var withdrawn = false;
    try {
      withdrawn = await CommunityOwnerOperation.run(
        client: client,
        ownerId: owner,
        isCurrentOwner: () => _isCurrent(owner, visit),
        action: (_) async =>
            await client
                .rpc(
                  'bil_record_nutrition_label_consent_v1',
                  params: {'p_allowed': false, 'p_policy_version': '1'},
                )
                .timeout(const Duration(seconds: 8)) ==
            true,
      );
    } on Object {
      // A failed write stays retryable for the captured account.
    }
    if (!mounted || !_isCurrent(owner, visit)) return;
    setState(() {
      _saving = false;
      if (withdrawn) _granted = false;
    });
    if (!withdrawn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.strings.text('Could not save changes.')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final granted = _granted;
    if (granted == null) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context);
    final localeKey = locale.scriptCode == 'Hant'
        ? 'zh-Hant'
        : locale.languageCode;
    final (withdraw, withdrawn) = _copy[localeKey] ?? _copy['en']!;
    return ListTile(
      key: const Key('nutrition-label-withdraw-consent'),
      leading: const Icon(Icons.document_scanner_outlined),
      title: Text(granted ? withdraw : withdrawn),
      trailing: _saving
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: granted && !_saving ? _withdraw : null,
    );
  }

  @override
  void dispose() {
    unawaited(_auth?.cancel());
    super.dispose();
  }
}

const _copy = <String, (String, String)>{
  'ar': (
    'اسحب موافقة إرسال صورة الملصق الغذائي',
    'تم سحب موافقة إرسال صورة الملصق الغذائي',
  ),
  'en': (
    'Withdraw nutrition label photo consent',
    'Nutrition label photo consent withdrawn',
  ),
  'fr': (
    'Retirer le consentement pour les photos d’étiquettes nutritionnelles',
    'Consentement pour les photos d’étiquettes nutritionnelles retiré',
  ),
  'es': (
    'Retirar el consentimiento para fotos de etiquetas nutricionales',
    'Consentimiento para fotos de etiquetas nutricionales retirado',
  ),
  'tr': (
    'Besin etiketi fotoğrafı iznini geri çek',
    'Besin etiketi fotoğrafı izni geri çekildi',
  ),
  'de': (
    'Einwilligung für Fotos von Nährwertetiketten widerrufen',
    'Einwilligung für Fotos von Nährwertetiketten widerrufen',
  ),
  'it': (
    'Revoca il consenso per le foto delle etichette nutrizionali',
    'Consenso per le foto delle etichette nutrizionali revocato',
  ),
  'pt': (
    'Retirar consentimento para fotos de rótulos nutricionais',
    'Consentimento para fotos de rótulos nutricionais retirado',
  ),
  'ur': (
    'غذائی لیبل کی تصویر بھیجنے کی رضامندی واپس لیں',
    'غذائی لیبل کی تصویر بھیجنے کی رضامندی واپس لے لی گئی',
  ),
  'fa': (
    'پس گرفتن رضایت ارسال عکس برچسب تغذیه',
    'رضایت ارسال عکس برچسب تغذیه پس گرفته شد',
  ),
  'hi': (
    'पोषण लेबल की फ़ोटो भेजने की सहमति वापस लें',
    'पोषण लेबल की फ़ोटो भेजने की सहमति वापस ले ली गई',
  ),
  'id': (
    'Tarik persetujuan untuk foto label gizi',
    'Persetujuan untuk foto label gizi telah ditarik',
  ),
  'ms': (
    'Tarik balik persetujuan untuk foto label pemakanan',
    'Persetujuan untuk foto label pemakanan telah ditarik balik',
  ),
  'ja': ('栄養成分表示の写真送信への同意を撤回', '栄養成分表示の写真送信への同意を撤回しました'),
  'ko': ('영양 성분 라벨 사진 전송 동의 철회', '영양 성분 라벨 사진 전송 동의를 철회했습니다'),
  'zh': ('撤回发送营养标签照片的同意', '已撤回发送营养标签照片的同意'),
  'zh-Hant': ('撤回傳送營養標籤照片的同意', '已撤回傳送營養標籤照片的同意'),
  'ru': (
    'Отозвать согласие на отправку фото этикетки пищевой ценности',
    'Согласие на отправку фото этикетки пищевой ценности отозвано',
  ),
  'bn': (
    'পুষ্টি লেবেলের ছবি পাঠানোর সম্মতি প্রত্যাহার করুন',
    'পুষ্টি লেবেলের ছবি পাঠানোর সম্মতি প্রত্যাহার করা হয়েছে',
  ),
  'vi': (
    'Rút lại đồng ý gửi ảnh nhãn dinh dưỡng',
    'Đã rút lại đồng ý gửi ảnh nhãn dinh dưỡng',
  ),
  'th': (
    'ถอนความยินยอมในการส่งรูปฉลากโภชนาการ',
    'ถอนความยินยอมในการส่งรูปฉลากโภชนาการแล้ว',
  ),
  'pl': (
    'Wycofaj zgodę na przesyłanie zdjęć etykiet żywieniowych',
    'Zgoda na przesyłanie zdjęć etykiet żywieniowych wycofana',
  ),
  'nl': (
    'Trek toestemming voor foto’s van voedingsetiketten in',
    'Toestemming voor foto’s van voedingsetiketten ingetrokken',
  ),
  'uk': (
    'Відкликати згоду на надсилання фото етикетки харчової цінності',
    'Згоду на надсилання фото етикетки харчової цінності відкликано',
  ),
};
