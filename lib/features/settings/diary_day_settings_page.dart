import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../app/localization/diary_recorded_wake_copy.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../shared/widgets/bil_modal_bottom_sheet.dart';
import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/secondary_page_app_bar.dart';
import '../commerce/providers/commerce_providers.dart';
import '../connected_health/providers/connected_health_provider.dart';
import '../daily_log/domain/diary_day_policy.dart';
import '../daily_log/providers/daily_log_provider.dart';
import '../daily_log/providers/diary_day_policy_provider.dart';
import '../profile/providers/user_profile_provider.dart';
import 'diary_day_backup_controls.dart';
import 'diary_wake_suggestion.dart';

enum DiaryDaySettingsMode { deviceCalendar, custom, recordedWake }

final class DiaryDaySettingsDraft {
  const DiaryDaySettingsDraft.deviceCalendar()
    : mode = DiaryDaySettingsMode.deviceCalendar,
      cutoffMinutes = 0,
      zoneId = null;

  const DiaryDaySettingsDraft.custom({
    required this.cutoffMinutes,
    this.zoneId,
    bool followsRecordedWake = false,
  }) : mode = followsRecordedWake
           ? DiaryDaySettingsMode.recordedWake
           : DiaryDaySettingsMode.custom;

  factory DiaryDaySettingsDraft.fromPolicy(DiaryDayPolicy policy) =>
      policy.usesDeviceCalendar
      ? const DiaryDaySettingsDraft.deviceCalendar()
      : DiaryDaySettingsDraft.custom(
          cutoffMinutes: policy.cutoffMinutes,
          zoneId: policy.zoneId,
          followsRecordedWake: policy.followsRecordedWake,
        );

  final DiaryDaySettingsMode mode;
  final int cutoffMinutes;
  final String? zoneId;
  bool get usesFixedZone => mode != DiaryDaySettingsMode.deviceCalendar;
  bool get followsRecordedWake => mode == DiaryDaySettingsMode.recordedWake;

  bool matches(DiaryDaySettingsDraft other) =>
      mode == other.mode &&
      cutoffMinutes == other.cutoffMinutes &&
      zoneId == other.zoneId;

  DiaryDayPolicy toPolicy({tz.LocationDatabase? locations}) {
    if (mode == DiaryDaySettingsMode.deviceCalendar) {
      return const DiaryDayPolicy.calendar();
    }
    final timeZone = zoneId;
    if (locations == null || timeZone == null) {
      throw const FormatException('A supported diary time zone is required.');
    }
    return DiaryDayPolicy.custom(
      zoneId: timeZone,
      cutoffMinutes: cutoffMinutes,
      followsRecordedWake: followsRecordedWake,
      locationForId: locations.get,
    );
  }
}

class DiaryDaySettingsPage extends ConsumerStatefulWidget {
  const DiaryDaySettingsPage({super.key});

  @override
  ConsumerState<DiaryDaySettingsPage> createState() => _DiaryDaySettingsState();
}

class _DiaryDaySettingsState extends ConsumerState<DiaryDaySettingsPage> {
  late final PreferencesRepository _repository;
  late final int _ownerVisit;
  var _draft = const DiaryDaySettingsDraft.deviceCalendar();
  var _baseline = const DiaryDaySettingsDraft.deviceCalendar();
  String? _stored;
  bool _loading = true;
  bool _saving = false;
  bool _loadFailed = false;
  bool _reloadRequired = false;
  bool _suggestingZone = false;

  String _text(String english, String arabic) =>
      _diaryDayText(context, english, arabic);

  bool get _current =>
      mounted &&
      identical(_repository, ref.read(preferencesRepositoryProvider)) &&
      _ownerVisit == ref.read(verifiedEntitlementOwnerVisitProvider);

  @override
  void initState() {
    super.initState();
    _repository = ref.read(preferencesRepositoryProvider);
    _ownerVisit = ref.read(verifiedEntitlementOwnerVisitProvider);
    _load();
  }

  Future<void> _load() async {
    if (!_current) return;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _reloadRequired = false;
    });
    try {
      final raw = await _repository.get(diaryDayPolicyPreferenceKey);
      if (!_current) return;
      final top = raw == null ? null : jsonDecode(raw);
      final locations =
          top is Map &&
              const {'customCutoff', 'recordedWake'}.contains(top['mode'])
          ? await ref.read(diaryDayTimeZonesProvider.future)
          : null;
      if (!_current) return;
      final policy = DiaryDayPolicy.decode(raw, locationForId: locations?.get);
      final draft = DiaryDaySettingsDraft.fromPolicy(policy);
      setState(() {
        _stored = raw;
        _draft = draft;
        _baseline = draft;
        _loading = false;
      });
    } on Object {
      if (_current) {
        setState(() {
          _loadFailed = true;
          _loading = false;
        });
      }
    }
  }

  void _changeMode(DiaryDaySettingsMode? mode) {
    if (!_current || _saving || mode == null || mode == _draft.mode) return;
    setState(() {
      _draft = switch (mode) {
        DiaryDaySettingsMode.deviceCalendar =>
          const DiaryDaySettingsDraft.deviceCalendar(),
        DiaryDaySettingsMode.custom ||
        DiaryDaySettingsMode.recordedWake => DiaryDaySettingsDraft.custom(
          cutoffMinutes: _draft.cutoffMinutes,
          zoneId: _draft.zoneId,
          followsRecordedWake: mode == DiaryDaySettingsMode.recordedWake,
        ),
      };
    });
    if (_draft.usesFixedZone && _draft.zoneId == null) _suggestKnownZone();
  }

  Future<void> _suggestKnownZone() async {
    if (_suggestingZone) return;
    _suggestingZone = true;
    try {
      final locations = await ref.read(diaryDayTimeZonesProvider.future);
      if (!_current) return;
      final configured = await _repository.get('timezoneName');
      if (!_current) return;
      String? suggestion = configured;
      if (!locations.locations.containsKey(suggestion)) {
        suggestion = (await FlutterTimezone.getLocalTimezone()).identifier;
      }
      if (!_current ||
          !_draft.usesFixedZone ||
          _draft.zoneId != null ||
          !locations.locations.containsKey(suggestion)) {
        return;
      }
      setState(() {
        _draft = DiaryDaySettingsDraft.custom(
          cutoffMinutes: _draft.cutoffMinutes,
          zoneId: suggestion,
          followsRecordedWake: _draft.followsRecordedWake,
        );
      });
    } on Exception {
      // A zone can still be chosen from the bundled list.
    } finally {
      _suggestingZone = false;
    }
  }

  TimeOfDay get _time => TimeOfDay(
    hour: _draft.cutoffMinutes ~/ 60,
    minute: _draft.cutoffMinutes % 60,
  );

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (_current && picked != null && !_saving) {
      setState(() {
        _draft = DiaryDaySettingsDraft.custom(
          cutoffMinutes: picked.hour * 60 + picked.minute,
          zoneId: _draft.zoneId,
          followsRecordedWake: _draft.followsRecordedWake,
        );
      });
    }
  }

  Future<void> _pickZone(tz.LocationDatabase locations) async {
    final options = locations.locations.keys.toList()..sort();
    final zone = await showBilModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) =>
          _DiaryTimeZonePicker(options: options, selected: _draft.zoneId),
    );
    if (_current && zone != null && !_saving) {
      setState(() {
        _draft = DiaryDaySettingsDraft.custom(
          cutoffMinutes: _draft.cutoffMinutes,
          zoneId: zone,
          followsRecordedWake: _draft.followsRecordedWake,
        );
      });
    }
  }

  Future<void> _save(tz.LocationDatabase? locations) async {
    if (!_current || _saving || _draft.matches(_baseline)) return;
    final saving = _draft;
    setState(() => _saving = true);
    try {
      final encoded = saving.toPolicy(locations: locations).encode();
      final applied = await _repository.mutateIfUnchanged(
        expected: {diaryDayPolicyPreferenceKey: _stored},
        set: {diaryDayPolicyPreferenceKey: encoded},
        isCurrent: () => _current,
      );
      if (!_current) return;
      if (!applied) {
        setState(() => _reloadRequired = true);
        return;
      }
      setState(() {
        _stored = encoded;
        _baseline = saving;
      });
      _notice(
        _text(
          'Diary day saved on this device.',
          'تم حفظ بداية يوم السجل على هذا الجهاز.',
        ),
      );
    } on Object {
      if (_current) {
        _notice(
          _text(
            'Could not save the diary day. Try again.',
            'تعذّر حفظ بداية يوم السجل. حاول مرة أخرى.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool get _localIsSaved =>
      _current && !_saving && !_reloadRequired && _draft.matches(_baseline);

  Future<LocalDiaryDayBackupSource> _readBackupLocal() async {
    if (!_localIsSaved) throw StateError('Save the diary setting first.');
    final expected = _stored, saved = _baseline;
    final actual = await _repository.get(diaryDayPolicyPreferenceKey);
    if (!_localIsSaved || _stored != expected) {
      throw StateError('Diary settings changed.');
    }
    if (actual != expected) {
      setState(() => _reloadRequired = true);
      throw StateError('Diary settings changed.');
    }
    final locations = saved.usesFixedZone
        ? await ref.read(diaryDayTimeZonesProvider.future)
        : null;
    if (!_localIsSaved || _stored != expected) {
      throw StateError('Diary settings changed.');
    }
    return (raw: expected, policy: saved.toPolicy(locations: locations));
  }

  Future<bool> _applyBackupLocal(
    String? expected,
    DiaryDayPolicy policy,
  ) async {
    if (!_localIsSaved || expected != _stored) return false;
    final encoded = policy.encode();
    final applied = await _repository.mutateIfUnchanged(
      expected: {diaryDayPolicyPreferenceKey: expected},
      set: {diaryDayPolicyPreferenceKey: encoded},
      isCurrent: () => _localIsSaved && expected == _stored,
    );
    if (!_current) return false;
    if (!applied) {
      if (_draft.matches(_baseline)) {
        setState(() => _reloadRequired = true);
      }
      return false;
    }
    final restored = DiaryDaySettingsDraft.fromPolicy(policy);
    setState(() {
      _stored = encoded;
      _draft = restored;
      _baseline = restored;
    });
    return true;
  }

  void _notice(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(preferencesRepositoryProvider);
    ref.watch(verifiedEntitlementOwnerVisitProvider);
    final current = _current;
    final backup = current
        ? ref.watch(mobileDiaryDayBackupFactoryProvider)
        : null;
    final usesZone = _draft.usesFixedZone;
    final wakeCopy = DiaryRecordedWakeCopy.forLocale(
      Localizations.localeOf(context),
    );
    final locations = current && !_loading && usesZone
        ? ref.watch(diaryDayTimeZonesProvider)
        : null;
    final database = locations?.asData?.value;
    final zoneId = _draft.zoneId;
    final zone = database?.locations[zoneId];
    // Observe only already available state. No connection or refresh is
    // started by opening this page or by applying a suggested time.
    final health = zone == null || _draft.followsRecordedWake
        ? null
        : ref.watch(connectedHealthProvider).asData?.value;
    final wake = zone == null || health == null
        ? null
        : diaryWakeSuggestion(
            snapshot: health,
            zone: zone,
            now: ref.watch(dailyLogCalendarClockProvider)(),
          );
    final canSave =
        current &&
        !_loading &&
        !_saving &&
        !_loadFailed &&
        !_reloadRequired &&
        !_draft.matches(_baseline) &&
        (!usesZone || database?.locations.containsKey(_draft.zoneId) == true);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: SecondaryPageAppBar(
          title: Text(_text('Diary day', 'يوم السجل')),
          showDashboardAction: false,
          onBack: () {
            if (!_saving) Navigator.maybePop(context);
          },
        ),
        body: SafeArea(
          top: false,
          child: !current
              ? Center(
                  child: Text(
                    _text(
                      'Account changed. Reopen Diary settings.',
                      'تغيّر الحساب. افتح إعدادات السجل مجددًا.',
                    ),
                  ),
                )
              : _loading
              ? const Center(child: BilFeatureWelcomeStatus())
              : _loadFailed || _reloadRequired
              ? Center(
                  child: TextButton(
                    key: const Key('diary-day-reload'),
                    onPressed: _load,
                    child: Text(
                      _reloadRequired
                          ? _text(
                              'Settings changed. Reload.',
                              'تغيّرت الإعدادات. أعد تحميلها.',
                            )
                          : _text(
                              'Could not load diary settings. Retry.',
                              'تعذّر تحميل إعدادات السجل. أعد المحاولة.',
                            ),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 24),
                  children: [
                    BilPearlMaterialCard(
                      child: RadioGroup<DiaryDaySettingsMode>(
                        groupValue: _draft.mode,
                        onChanged: _changeMode,
                        child: Column(
                          children: [
                            RadioListTile<DiaryDaySettingsMode>(
                              key: const Key('diary-day-mode-calendar'),
                              value: DiaryDaySettingsMode.deviceCalendar,
                              enabled: !_saving,
                              title: Text(
                                _text('Device calendar', 'تقويم الجهاز'),
                              ),
                              subtitle: Text(
                                _text(
                                  'Starts at midnight in your device’s time zone.',
                                  'يبدأ عند منتصف الليل حسب توقيت جهازك.',
                                ),
                              ),
                            ),
                            const Divider(height: 1),
                            RadioListTile<DiaryDaySettingsMode>(
                              key: const Key('diary-day-mode-custom'),
                              value: DiaryDaySettingsMode.custom,
                              enabled: !_saving,
                              title: Text(
                                _text('Custom start time', 'وقت بداية مخصّص'),
                              ),
                              subtitle: Text(
                                _text(
                                  'Set a start time in a time zone you choose.',
                                  'حدّد وقت البداية في منطقة زمنية تختارها.',
                                ),
                              ),
                            ),
                            const Divider(height: 1),
                            RadioListTile<DiaryDaySettingsMode>(
                              key: const Key('diary-day-mode-recorded-wake'),
                              value: DiaryDaySettingsMode.recordedWake,
                              enabled: !_saving,
                              title: Text(wakeCopy.title),
                              subtitle: Text(wakeCopy.detail),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (usesZone) ...[
                      const SizedBox(height: 12),
                      BilPearlMaterialCard(
                        child: Column(
                          children: [
                            ListTile(
                              key: const Key('diary-day-time'),
                              leading: const Icon(Icons.access_time_rounded),
                              title: Text(
                                _draft.followsRecordedWake
                                    ? wakeCopy.fallback
                                    : _text('Day starts at', 'يبدأ اليوم عند'),
                              ),
                              subtitle: Text(_time.format(context)),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: _saving ? null : _pickTime,
                            ),
                            const Divider(height: 1),
                            ListTile(
                              key: const Key('diary-day-zone'),
                              leading: const Icon(Icons.public_rounded),
                              title: Text(
                                _text('Time zone', 'المنطقة الزمنية'),
                              ),
                              subtitle: Text(
                                _draft.zoneId ??
                                    (locations?.isLoading == true
                                        ? _text(
                                            'Loading time zones…',
                                            'جارٍ تحميل المناطق الزمنية…',
                                          )
                                        : _text(
                                            'Choose a time zone',
                                            'اختر منطقة زمنية',
                                          )),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: database == null || _saving
                                  ? null
                                  : () => _pickZone(database),
                            ),
                            if (wake != null) ...[
                              const Divider(height: 1),
                              ListTile(
                                key: const Key('diary-day-use-sleep-end'),
                                leading: const Icon(Icons.bedtime_outlined),
                                title: Text(
                                  _text(
                                    'Use last recorded sleep end',
                                    'استخدم آخر وقت انتهاء نوم مسجّل',
                                  ),
                                ),
                                subtitle: Text(
                                  '${MaterialLocalizations.of(context).formatMediumDate(wake)} · '
                                  '${TimeOfDay.fromDateTime(wake).format(context)}',
                                ),
                                onTap: _saving
                                    ? null
                                    : () {
                                        if (!_current ||
                                            _saving ||
                                            _draft.zoneId != zoneId ||
                                            !identical(
                                              ref
                                                  .read(connectedHealthProvider)
                                                  .asData
                                                  ?.value,
                                              health,
                                            )) {
                                          return;
                                        }
                                        setState(() {
                                          _draft = DiaryDaySettingsDraft.custom(
                                            zoneId: zoneId,
                                            cutoffMinutes:
                                                wake.hour * 60 + wake.minute,
                                          );
                                        });
                                      },
                              ),
                            ],
                            if (locations?.hasError == true)
                              TextButton(
                                onPressed: () =>
                                    ref.invalidate(diaryDayTimeZonesProvider),
                                child: Text(
                                  _text(
                                    'Could not load time zones. Retry.',
                                    'تعذّر تحميل المناطق الزمنية. أعد المحاولة.',
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      _text(
                        'Applies to new diary entries on this device. Saved entries keep their dates.',
                        'ينطبق على الإدخالات الجديدة في السجل على هذا الجهاز. تحتفظ الإدخالات المحفوظة بتواريخها.',
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('diary-day-save'),
                      onPressed: canSave ? () => _save(database) : null,
                      child: Text(
                        _saving
                            ? _text('Saving…', 'جارٍ الحفظ…')
                            : _text('Save', 'حفظ'),
                      ),
                    ),
                    if (backup != null) ...[
                      const SizedBox(height: 20),
                      DiaryDayBackupControls(
                        key: const Key('diary-day-backup-controls'),
                        openClient: backup,
                        isCurrent: () => _current,
                        localIsSaved: _localIsSaved,
                        readLocal: _readBackupLocal,
                        applyLocal: _applyBackupLocal,
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _DiaryTimeZonePicker extends StatefulWidget {
  const _DiaryTimeZonePicker({required this.options, required this.selected});

  final List<String> options;
  final String? selected;

  @override
  State<_DiaryTimeZonePicker> createState() => _DiaryTimeZonePickerState();
}

class _DiaryTimeZonePickerState extends State<_DiaryTimeZonePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = widget.options
        .where((zone) {
          return zone.replaceAll('_', ' ').toLowerCase().contains(_query);
        })
        .toList(growable: false);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .55,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 12),
              child: TextField(
                key: const Key('diary-day-zone-search'),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  labelText: _diaryDayText(
                    context,
                    'Search time zones',
                    'ابحث عن منطقة زمنية',
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? Center(
                      child: Text(
                        _diaryDayText(
                          context,
                          'No time zones found.',
                          'لم تُعثر على مناطق زمنية.',
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final zone = matches[index];
                        return ListTile(
                          title: Text(zone),
                          selected: zone == widget.selected,
                          trailing: zone == widget.selected
                              ? const Icon(Icons.check_rounded)
                              : null,
                          onTap: () => Navigator.of(context).pop(zone),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

String _diaryDayText(BuildContext context, String english, String arabic) =>
    Localizations.localeOf(context).languageCode == 'ar' ? arabic : english;
