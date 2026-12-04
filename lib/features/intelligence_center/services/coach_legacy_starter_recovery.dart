import '../../../app/localization/runtime_copy_reference_delta.dart';
import 'coach_cloud_privacy_boundary.dart';

enum _Starter {
  day(ReferenceDeltaRuntimeCopy.reviewDayStarter),
  nutrition(ReferenceDeltaRuntimeCopy.reviewNutritionStarter),
  sleep(ReferenceDeltaRuntimeCopy.explainSleepStarter),
  focus(ReferenceDeltaRuntimeCopy.nextFocusStarter);

  const _Starter(this.prompt);

  final String prompt;
}

const _legacyEnglish =
    'An empty diary was not verified for this request. Missing or unshared data does not mean that records are absent. You can review your saved history in BIL.';
const _legacyArabic =
    'لم يتم التحقق من أن هذه السجلات فارغة في هذا الطلب. البيانات غير المشاركة أو غير المتاحة لا تعني عدم وجود سجلات. يمكنك مراجعة السجل المحفوظ داخل BIL.';
const _nutritionHistory = 'nutritionHistory';
const _activityHistory = 'activityHistory';
final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Reuses only the context sent on this turn. A newer Edge response, even a
/// starter-specific response without evidence, must keep its own wording.
({String text, List<String> evidence})? recoverLegacyCoachStarter({
  required Map<Object?, Object?> response,
  required String latestUserText,
  required CoachCloudContextProjection projection,
  required bool Function() canUseProjection,
}) {
  final reply = response['reply'];
  final evidence = response['evidence'];
  final citations = response['citations'];
  final actions = response['proposed_actions'];
  if (response['quality_recovery'] != 'record_availability' ||
      (reply != _legacyEnglish && reply != _legacyArabic) ||
      response['spoken_reply'] != reply ||
      response['requires_health_citation'] != false ||
      evidence is! List ||
      evidence.isNotEmpty ||
      citations is! List ||
      citations.isNotEmpty ||
      actions is! List ||
      actions.isNotEmpty) {
    return null;
  }

  final prompt = latestUserText.trim().replaceAll("'", '’');
  for (final starter in _Starter.values) {
    final english = prompt == starter.prompt;
    if (english ||
        prompt == ReferenceDeltaRuntimeCopy.resolve(starter.prompt, 'ar')) {
      return canUseProjection()
          ? _recoverStarter(starter, projection, arabic: !english)
          : null;
    }
  }
  return null;
}

({String text, List<String> evidence}) _recoverStarter(
  _Starter starter,
  CoachCloudContextProjection projection, {
  required bool arabic,
}) {
  String tr(String en, String ar) => arabic ? ar : en;
  final disclosure = projection.disclosure;
  final categories = disclosure['categories'];
  final fields = disclosure['included_context_fields'];
  final allowedCategories = CoachCloudContextCategory.values.map(
    (category) => category.wireName,
  );
  final validScope =
      disclosure['schema'] == 'bil.coach-context-disclosure.v1' &&
      categories is List &&
      categories.every(allowedCategories.contains) &&
      fields is List &&
      fields.every((field) => field is String);

  bool includes(CoachCloudContextCategory category) =>
      validScope && categories.contains(category.wireName);

  Iterable<Map<Object?, Object?>> rows(
    CoachCloudContextCategory category,
    String field,
  ) {
    final value = projection.context[field];
    if (!includes(category) ||
        !(fields as List).contains(field) ||
        value is! List) {
      return const [];
    }
    return value.whereType<Map<Object?, Object?>>();
  }

  ({String day, String field, String text})? latest;
  void consider(
    Object? day,
    String field,
    String Function(String day) describe,
  ) {
    if (day is! String || !_dayPattern.hasMatch(day)) return;
    final date = DateTime.tryParse('${day}T00:00:00Z');
    if (date == null || !date.toIso8601String().startsWith('${day}T')) return;
    // For records on the same day, keep the first qualifying record, as the
    // server does with its stable newest-day sort.
    if (latest == null || day.compareTo(latest!.day) > 0) {
      latest = (day: day, field: field, text: describe(day));
    }
  }

  if (starter != _Starter.sleep) {
    for (final row in rows(
      CoachCloudContextCategory.nutritionAndWater,
      _nutritionHistory,
    )) {
      if (!_hasRecordedMealItem(row['meals'])) continue;
      consider(
        row['day'],
        _nutritionHistory,
        (day) => tr(
          'Your shared meal history includes an entry for $day.',
          'يتضمن سجل الوجبات الذي شاركته وجبة بتاريخ $day.',
        ),
      );
    }
  }
  if (starter != _Starter.nutrition) {
    for (final row in rows(
      CoachCloudContextCategory.sleepAndHabits,
      _activityHistory,
    )) {
      final hours = row['sleepHours'];
      final source = row['sleepSource'];
      if (hours is! num ||
          !hours.isFinite ||
          hours <= 0 ||
          hours > 24 ||
          (source != 'manual' && source != 'connected_health')) {
        continue;
      }
      final value = hours % 1 == 0 ? hours.toInt() : hours;
      consider(
        row['day'],
        '$_activityHistory.sleepHours',
        (day) => tr(
          'Your shared sleep record for $day shows $value hours.',
          'يظهر سجل النوم الذي شاركته $value ساعات بتاريخ $day.',
        ),
      );
    }
  }
  if (starter == _Starter.day || starter == _Starter.focus) {
    for (final row in rows(
      CoachCloudContextCategory.trainingAndActivity,
      _activityHistory,
    )) {
      final steps = row['steps'];
      if (!_isPositiveSafeInteger(steps)) continue;
      final count = (steps as num).toInt();
      consider(
        row['day'],
        '$_activityHistory.steps',
        (day) => tr(
          'Your shared activity record for $day shows $count steps.',
          'يظهر سجل النشاط الذي شاركته $count خطوة بتاريخ $day.',
        ),
      );
    }
  }

  final (missing, next) = switch (starter) {
    _Starter.day => (
      tr(
        'I can’t verify a day summary from the records shared here.',
        'لا أستطيع تلخيص يومك من السجلات التي شاركتها هنا.',
      ),
      tr(
        'Open today’s diary to review the entries for that day.',
        'افتح يومية اليوم لمراجعة السجلات الخاصة به.',
      ),
    ),
    _Starter.nutrition => (
      validScope && !includes(CoachCloudContextCategory.nutritionAndWater)
          ? tr(
              'Nutrition wasn’t shared in this request.',
              'لم تُشارك بيانات التغذية في هذا الطلب.',
            )
          : tr(
              'I can’t verify a meal for today from the information available here.',
              'لم أتمكن من تأكيد وجبة لليوم من البيانات المتاحة هنا.',
            ),
      tr(
        'Open today’s meals to check which foods are recorded.',
        'افتح وجبات اليوم لمراجعة الأطعمة المسجّلة.',
      ),
    ),
    _Starter.sleep => (
      validScope && !includes(CoachCloudContextCategory.sleepAndHabits)
          ? tr(
              'Sleep wasn’t shared in this request.',
              'لم تُشارك بيانات النوم في هذا الطلب.',
            )
          : tr(
              'I can’t verify a sleep trend from the records shared here.',
              'لم أتمكن من تأكيد اتجاه نومك من السجلات التي شاركتها هنا.',
            ),
      tr(
        'Compare your dated sleep entries in BIL to look for a pattern.',
        'قارن سجلات النوم المؤرخة في BIL للبحث عن نمط.',
      ),
    ),
    _Starter.focus => (
      tr(
        'The shared records don’t establish a priority for today.',
        'لا تحدد السجلات التي شاركتها أولوية واضحة لليوم.',
      ),
      tr(
        'Which part of your day would you like to focus on first?',
        'أي جانب من يومك ترغب في التركيز عليه أولًا؟',
      ),
    ),
  };
  final record = latest;
  return (
    text: '${record?.text ?? missing} $next',
    evidence: record == null ? const [] : [record.field],
  );
}

bool _hasRecordedMealItem(Object? value) {
  if (value is! List) return false;
  for (final meal in value.whereType<Map<Object?, Object?>>()) {
    final items = meal['items'];
    if (items is List &&
        items.whereType<Map<Object?, Object?>>().any(
          (item) => _isPositiveSafeInteger(item['itemId']),
        )) {
      return true;
    }
  }
  return false;
}

bool _isPositiveSafeInteger(Object? value) =>
    value is num && value > 0 && value <= 9007199254740991 && value % 1 == 0;
