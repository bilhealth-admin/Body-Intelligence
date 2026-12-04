import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../app/environment/app_environment.dart';
import '../../app/localization/diary_recorded_wake_copy.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../cloud_platform/providers/cloud_sync_providers.dart';
import '../cloud_platform/services/aes_gcm_cloud_payload_cipher.dart';
import '../cloud_platform/services/cloud_account_key_repository.dart';
import '../cloud_platform/services/diary_day_policy_backup.dart';
import '../cloud_platform/services/supabase_diary_day_policy_backup.dart';
import '../commerce/providers/commerce_providers.dart';
import '../daily_log/domain/diary_day_policy.dart';
import '../daily_log/providers/diary_day_policy_provider.dart';

typedef DiaryDayBackupClientFactory =
    Future<DiaryDayPolicyBackupClient> Function(bool Function() isCurrent);

typedef LocalDiaryDayBackupSource = ({String? raw, DiaryDayPolicy policy});

final mobileDiaryDayBackupFactoryProvider =
    Provider<DiaryDayBackupClientFactory?>((ref) {
      if (kIsWeb ||
          (defaultTargetPlatform != TargetPlatform.iOS &&
              defaultTargetPlatform != TargetPlatform.android) ||
          !AppEnvironment.supabaseRuntimeReady) {
        return null;
      }
      final owner = ref.watch(verifiedEntitlementOwnerProvider).asData?.value;
      if (owner == null) return null;
      final boundary = ref.watch(localDataAccountBoundaryProvider);
      return (isCurrent) async {
        final boundOwner = await boundary.readBoundOwnerId();
        if (!isCurrent() || boundOwner != owner) {
          throw StateError('Diary policy backup account is unavailable.');
        }
        final zones = await ref.read(diaryDayTimeZonesProvider.future);
        if (!isCurrent()) {
          throw StateError('Diary policy backup account is unavailable.');
        }
        final client = Supabase.instance.client;
        return supabaseDiaryDayPolicyBackupClient(
          client: client,
          ownerId: owner,
          isCurrent: isCurrent,
          keys: CloudAccountKeyRepository(client: client),
          crypto: const MethodChannelSystemAesGcmPrimitive(),
          locationForId: zones.get,
        );
      };
    });

class DiaryDayBackupControls extends StatefulWidget {
  const DiaryDayBackupControls({
    required this.openClient,
    required this.isCurrent,
    required this.localIsSaved,
    required this.readLocal,
    required this.applyLocal,
    super.key,
  });

  final DiaryDayBackupClientFactory openClient;
  final bool Function() isCurrent;
  final bool localIsSaved;
  final Future<LocalDiaryDayBackupSource> Function() readLocal;
  final Future<bool> Function(String? expected, DiaryDayPolicy policy)
  applyLocal;

  @override
  State<DiaryDayBackupControls> createState() => _DiaryDayBackupControlsState();
}

class _DiaryDayBackupControlsState extends State<DiaryDayBackupControls>
    with AutomaticKeepAliveClientMixin<DiaryDayBackupControls> {
  @override
  bool get wantKeepAlive => true;

  DiaryDayPolicyBackupClient? _client;
  DiaryDayPolicyBackupState? _state;
  DiaryDayPolicyBackupWrite? _pending;
  String? _pendingRaw;
  String? _status;
  bool _busy = false;

  bool get _current => mounted && widget.isCurrent();

  String _text(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  Future<void> _run(Future<void> Function() operation) async {
    if (!_current || _busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await operation();
    } on DiaryDayPolicyBackupConflict {
      if (!_current) return;
      _state = null;
      _pending = null;
      _status = _text(
        'Backup changed. Check again.',
        'تغيّرت النسخة الاحتياطية. تحقّق مجددًا.',
      );
    } on Object {
      if (!_current) return;
      _status = _pending == null || _state == null
          ? _text(
              'Backup is unavailable right now. Check again to retry.',
              'النسخ الاحتياطي غير متاح حاليًا. تحقّق مجددًا للمحاولة.',
            )
          : _text(
              'Could not confirm the backup. Retry the same save.',
              'تعذّر تأكيد النسخ الاحتياطي. أعد محاولة الحفظ نفسها.',
            );
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _check() => _run(() async {
    _state = null;
    final client = _client ?? await widget.openClient(() => _current);
    if (!_current) return;
    final state = await client.readState();
    if (!_current) return;
    _client = client;
    _state = state;
    _pending = null;
  });

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => BilPearlMaterialAlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_text('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _consent(bool granted) => _run(() async {
    final expected = _state!, client = _client!;
    final accept = await _confirm(
      granted
          ? _text('Allow diary day backup?', 'السماح بنسخ إعداد يوم السجل؟')
          : _text('Remove account backup?', 'إزالة نسخة الحساب الاحتياطية؟'),
      granted
          ? _text(
              'BIL encrypts only your saved mode, start time and time zone for this account.',
              'يحفظ BIL وضع يوم السجل ووقت بدايته ومنطقته الزمنية فقط، مشفّرةً لهذا الحساب.',
            )
          : _text(
              'This removes the encrypted account backup. Your setting stays on this device.',
              'يؤدي هذا إلى إزالة النسخة المشفّرة من الحساب. يبقى إعدادك محفوظًا على هذا الجهاز.',
            ),
      granted ? _text('Allow', 'سماح') : _text('Remove backup', 'إزالة النسخة'),
    );
    if (!_current || !accept) return;
    final updated = await client.setConsent(
      expected: expected,
      granted: granted,
    );
    if (!_current) return;
    _state = updated;
    _pending = null;
    if (!updated.granted) {
      _status = _text('Account backup removed.', 'أُزيلت نسخة الحساب.');
    }
  });

  Future<void> _backup() => _run(() async {
    final client = _client!, expected = _state!;
    final local = await widget.readLocal();
    if (!_current || !widget.localIsSaved) return;
    if (_pending != null && _pendingRaw != local.raw) {
      throw const DiaryDayPolicyBackupConflict();
    }
    final pending =
        _pending ??
        await client.prepareWrite(
          expected: expected,
          confirmedPolicy: local.policy,
          operationId: const Uuid().v4(),
        );
    if (!_current || !widget.localIsSaved) return;
    final after = await widget.readLocal();
    if (!_current || !widget.localIsSaved) return;
    if (after.raw != local.raw) throw const DiaryDayPolicyBackupConflict();
    _pending = pending;
    _pendingRaw = local.raw;
    final revision = await client.submit(pending);
    if (!_current) return;
    _state = await client.readState();
    if (!_current) return;
    _pending = null;
    if (_state?.hasSavedPolicy != true ||
        _state?.consentEpoch != expected.consentEpoch ||
        _state?.recordRevision != revision) {
      throw const DiaryDayPolicyBackupConflict();
    }
    _status = _text('Saved to account backup.', 'حُفظ الإعداد في نسخة الحساب.');
  });

  Future<void> _restore() => _run(() async {
    final client = _client!;
    final local = await widget.readLocal();
    if (!_current || !widget.localIsSaved) return;
    final backup = await client.restore();
    if (!mounted || !_current) return;
    _state = backup.state;
    final policy = backup.policy;
    if (policy == null) throw const DiaryDayPolicyBackupConflict();
    final time = TimeOfDay(
      hour: policy.cutoffMinutes ~/ 60,
      minute: policy.cutoffMinutes % 60,
    );
    final summary = policy.usesDeviceCalendar
        ? _text('Device calendar · midnight', 'تقويم الجهاز · منتصف الليل')
        : [
            if (policy.followsRecordedWake)
              DiaryRecordedWakeCopy.forLocale(
                Localizations.localeOf(context),
              ).title,
            time.format(context),
            policy.zoneId!,
          ].join(' · ');
    final accepted = await _confirm(
      _text('Restore this diary setting?', 'استعادة إعداد يوم السجل؟'),
      summary,
      _text('Restore on this device', 'استعادة على هذا الجهاز'),
    );
    if (!_current || !accepted || !widget.localIsSaved) return;
    final current = await client.readState();
    if (!_current || !widget.localIsSaved) return;
    if (current.consentRevision != backup.state.consentRevision ||
        current.consentEpoch != backup.state.consentEpoch ||
        current.recordRevision != backup.state.recordRevision) {
      throw const DiaryDayPolicyBackupConflict();
    }
    final applied = await widget.applyLocal(local.raw, policy);
    if (!_current) return;
    _status = applied
        ? _text('Restored on this device.', 'تمت الاستعادة على هذا الجهاز.')
        : _text(
            'This device’s setting changed. Review it and try again.',
            'تغيّر إعداد هذا الجهاز. راجعه وحاول مجددًا.',
          );
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = _state;
    return BilPearlMaterialCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _text('Account backup', 'نسخة الحساب الاحتياطية'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_status case final status?)
              Semantics(liveRegion: true, child: Text(status)),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  key: const Key('diary-backup-check'),
                  onPressed: _busy ? null : _check,
                  child: Text(_text('Check backup', 'تحقّق من النسخة')),
                ),
                if (state != null)
                  TextButton(
                    key: const Key('diary-backup-consent'),
                    onPressed: _busy ? null : () => _consent(!state.granted),
                    child: Text(
                      state.granted
                          ? _text('Turn off backup', 'إيقاف النسخ الاحتياطي')
                          : _text('Allow backup', 'السماح بالنسخ الاحتياطي'),
                    ),
                  ),
                if (state?.granted == true)
                  TextButton(
                    key: const Key('diary-backup-save'),
                    onPressed: _busy || !widget.localIsSaved ? null : _backup,
                    child: Text(
                      _pending == null
                          ? _text(
                              'Back up saved setting',
                              'انسخ الإعداد المحفوظ',
                            )
                          : _text('Retry backup', 'أعد محاولة النسخ'),
                    ),
                  ),
                if (state?.hasSavedPolicy == true)
                  TextButton(
                    key: const Key('diary-backup-restore'),
                    onPressed: _busy || !widget.localIsSaved ? null : _restore,
                    child: Text(_text('Review backup', 'راجع النسخة')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
