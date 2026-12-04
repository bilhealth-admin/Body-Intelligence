part of 'web_diary_app.dart';

extension _WebDiaryRestoreDayAction on _WebDiaryPageState {
  Widget _restoreDaySettingButton(BuildContext context) => TextButton(
    key: const Key('web-diary-restore-day-setting'),
    onPressed: _busy ? null : _restoreDaySetting,
    child: Text(_text(context, 'Restore day setting', 'استعد إعداد اليوم')),
  );

  Future<void> _restoreDaySetting() => _act(() async {
    final zones = await ref.read(diaryDayTimeZonesProvider.future);
    if (!_current || !mounted) return null;
    final review = await _sync.reviewDayPolicy(locationForId: zones.get);
    if (!_current || !mounted) return null;
    if (review == null) {
      return _message('No saved day setting.', 'لا يوجد إعداد يوم محفوظ.');
    }
    final policy = review.policy;
    final time = TimeOfDay(
      hour: policy.cutoffMinutes ~/ 60,
      minute: policy.cutoffMinutes % 60,
    );
    final summary = policy.usesDeviceCalendar
        ? _text(
            context,
            'Midnight in the device time zone',
            'منتصف الليل حسب توقيت الجهاز',
          )
        : [
            if (policy.followsRecordedWake)
              DiaryRecordedWakeCopy.forLocale(
                Localizations.localeOf(context),
              ).fallback,
            time.format(context),
            policy.zoneId,
          ].join(' · ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text(
          _text(dialogContext, 'Restore day setting?', 'استعادة إعداد اليوم؟'),
        ),
        content: Text(
          [
            summary,
            _text(
              dialogContext,
              'This applies to new entries. Existing entries keep their assigned dates.',
              'يُطبّق على الإدخالات الجديدة. وتحتفظ السجلات المحفوظة بتواريخها.',
            ),
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_text(dialogContext, 'Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_text(dialogContext, 'Restore', 'استعادة')),
          ),
        ],
      ),
    );
    if (confirmed != true || !_current || !mounted) return null;
    final applied = await review.apply();
    if (!_current || !mounted) return null;
    return applied
        ? _message('Day setting restored.', 'تمت استعادة إعداد اليوم.')
        : _message(
            'The setting changed. Review it again.',
            'تغيّر الإعداد. راجعه مجددًا.',
          );
  });
}
