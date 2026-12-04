import 'dart:math' as math;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import '../../../app/theme/bil_pearl_finish.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../core/units/measurement_units.dart';
import '../../../data/database/database_provider.dart';
import '../../analytics/weekly_report_provider.dart'
    show computeWeeklyLoggingStreak;
import '../../connected_health/connected_health_copy.dart';
import '../../connected_health/connected_health_model.dart';
import '../../connected_health/providers/connected_health_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../../weight/providers/weight_provider.dart';
import '../domain/daily_body_context_codec.dart';
import '../daily_body_context_copy.dart';
import '../providers/daily_log_provider.dart';
import 'diary_route_day_scope.dart';
import '../../../data/database/date_keys.dart';

class DailyLogTodayBackground extends StatelessWidget {
  const DailyLogTodayBackground({
    super.key,
    required this.child,
    this.enabled = true,
  });
  final Widget child;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    return DecoratedBox(
      decoration: BoxDecoration(gradient: BilPearlFinish.background(context)),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class DailyLogTodayCard extends StatelessWidget {
  const DailyLogTodayCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BilPearlFinish.panel(
      context,
      radius: BorderRadius.circular(18),
    ),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

String dailyLogHabitsTitle(BuildContext context) {
  final locale = Localizations.localeOf(context);
  final key = locale.languageCode == 'zh'
      ? 'zh-${locale.scriptCode}'
      : locale.languageCode;
  return const {
        'ar': 'عادات صحية',
        'en': 'Healthy habits',
        'fr': 'Habitudes saines',
        'es': 'Hábitos saludables',
        'tr': 'Sağlıklı alışkanlıklar',
        'de': 'Gesunde Gewohnheiten',
        'it': 'Abitudini sane',
        'pt': 'Hábitos saudáveis',
        'ur': 'صحت مند عادات',
        'fa': 'عادت‌های سالم',
        'hi': 'स्वस्थ आदतें',
        'id': 'Kebiasaan sehat',
        'ms': 'Tabiat sihat',
        'ja': '健康的な習慣',
        'ko': '건강한 습관',
        'zh-Hans': '健康习惯',
        'zh-Hant': '健康習慣',
        'ru': 'Здоровые привычки',
        'bn': 'স্বাস্থ্যকর অভ্যাস',
        'vi': 'Thói quen lành mạnh',
        'th': 'นิสัยที่ดีต่อสุขภาพ',
        'pl': 'Zdrowe nawyki',
        'nl': 'Gezonde gewoonten',
        'uk': 'Здорові звички',
      }[key] ??
      'Healthy habits';
}

/// Counts dates that contain a current food item in the owner's local diary.
final dailyLogFoodStreakProvider = StreamProvider.autoDispose
    .family<int, DateTime>((ref, today) {
      final database = ref.watch(databaseProvider);
      final todayKey = dayKeyFor(today);
      return database
          .customSelect(
            'SELECT DISTINCT m.day_key FROM meals m JOIN meal_items i '
            'ON m.id = i.meal_id WHERE m.deleted_at IS NULL '
            'AND i.deleted_at IS NULL AND m.day_key <= ?',
            variables: [Variable.withString(todayKey)],
            readsFrom: {database.meals, database.mealItems},
          )
          .watch()
          .map((rows) {
            final loggedFoodDays = rows
                .map((row) => row.read<String>('day_key'))
                .toSet();
            // Keep yesterday's streak until the end of today's local date.
            final start = loggedFoodDays.contains(todayKey)
                ? today
                : DateTime(today.year, today.month, today.day - 1);
            return computeWeeklyLoggingStreak(start, loggedFoodDays);
          });
    });

/// Date selection, actual food evidence and the local current day are independent.
class DailyLogWeekStrip extends StatelessWidget {
  const DailyLogWeekStrip({
    super.key,
    required this.date,
    required this.onSelected,
    this.today,
    this.firstDate,
    this.lastDate,
    this.loggedFoodDays = const {},
    this.loggingStreak,
  });
  final DateTime date;
  final DateTime? today;
  final ValueChanged<DateTime>? onSelected;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final Set<String> loggedFoodDays;

  /// Null while the owner's streak is unavailable. Zero is a measured result.
  final int? loggingStreak;

  @override
  Widget build(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    final copy = context.strings;
    final currentDate = today ?? DateTime.now();
    // A rolling seven-day window keeps the selected date in the middle.
    // Construct calendar dates rather than adding 24h across DST boundaries.
    const offset = 3;
    final scheme = Theme.of(context).colorScheme;
    final markerColor = scheme.brightness == Brightness.dark
        ? const Color(0xFF92D5FF)
        : const Color(0xFF0C64A6);
    final week = Row(
      key: const Key('daily-log-week-strip'),
      children: List.generate(7, (index) {
        final day = DateTime(date.year, date.month, date.day - offset + index);
        final selected = DateUtils.isSameDay(day, date);
        final isToday = DateUtils.isSameDay(day, currentDate);
        final key = dayKeyFor(day);
        final logged = loggedFoodDays.contains(key);
        final enabled =
            onSelected != null &&
            (firstDate == null ||
                !day.isBefore(DateUtils.dateOnly(firstDate!))) &&
            (lastDate == null || !day.isAfter(DateUtils.dateOnly(lastDate!)));
        final onTap = enabled ? () => onSelected!(day) : null;
        return Expanded(
          child: Semantics(
            selected: selected,
            enabled: enabled,
            button: true,
            onTap: onTap,
            label: [
              material.formatFullDate(day),
              if (isToday) copy.text('Today'),
              if (logged) copy.text('Food logged'),
            ].join(', '),
            excludeSemantics: true,
            child: InkWell(
              key: ValueKey('daily-log-week-${day.toIso8601String()}'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Column(
                  children: [
                    SizedBox(
                      height: 8,
                      child: isToday
                          ? Center(
                              child: Container(
                                key: const Key('daily-log-week-today-dot'),
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: markerColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : null,
                    ),
                    Text(
                      material.narrowWeekdays[day.weekday % 7],
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontWeight: selected ? FontWeight.w700 : null,
                      ),
                    ),
                    const SizedBox(height: 5),
                    SizedBox.square(
                      key: selected
                          ? const Key('daily-log-selected-date-circle')
                          : null,
                      dimension: 26,
                      child: logged
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                color: markerColor,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.check_rounded,
                                  key: ValueKey('diary-week-food-$key'),
                                  color: scheme.brightness == Brightness.dark
                                      ? scheme.surface
                                      : Colors.white,
                                  size: 16,
                                ),
                              ),
                            )
                          : selected
                          ? CustomPaint(
                              painter: _DailyLogPendingDayPainter(markerColor),
                            )
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: scheme.outline,
                                  width: 1.4,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );

    return Row(
      mainAxisSize: MainAxisSize.max,
      children: [
        Expanded(child: week),
        SizedBox(
          width: 36,
          child: switch (loggingStreak) {
            final count? => Padding(
              padding: const EdgeInsetsDirectional.only(start: 2),
              child: _DailyLogStreakBadge(count: count),
            ),
            null => null,
          },
        ),
      ],
    );
  }
}

class _DailyLogPendingDayPainter extends CustomPainter {
  const _DailyLogPendingDayPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(1.25);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const segment = math.pi / 4;
    for (var index = 0; index < 8; index++) {
      canvas.drawArc(bounds, index * segment, segment * .55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DailyLogPendingDayPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DailyLogStreakBadge extends StatelessWidget {
  const _DailyLogStreakBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final copy = context.strings;
    final countLabel = copy.number(count);
    final label = switch (copy.locale.languageCode) {
      'ar' => 'سلسلة التسجيل الحالية',
      'fr' => 'Série de suivi actuelle',
      'es' => 'Racha de registro actual',
      'tr' => 'Mevcut kayıt serisi',
      _ => copy.text('Current logging streak'),
    };
    final typography = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('daily-log-food-streak'),
      label: '$label, $countLabel',
      excludeSemantics: true,
      child: SizedBox(
        width: 34,
        height: 42,
        child: CustomPaint(
          painter: _StreakFlamePainter(active: count > 0),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 23, 6, 5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                countLabel,
                style: typography.labelSmall?.copyWith(
                  color: const Color(0xFF321E14),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StreakFlamePainter extends CustomPainter {
  const _StreakFlamePainter({required this.active});

  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final flame = Path()
      ..moveTo(w * .52, h * .03)
      ..cubicTo(w * .48, h * .22, w * .73, h * .29, w * .73, h * .48)
      ..cubicTo(w * .82, h * .44, w * .86, h * .37, w * .85, h * .30)
      ..cubicTo(w * .90, h * .46, w * .98, h * .56, w * .98, h * .71)
      ..cubicTo(w * .98, h * .88, w * .78, h * .99, w * .51, h * .99)
      ..cubicTo(w * .24, h * .99, w * .05, h * .89, w * .05, h * .71)
      ..cubicTo(w * .05, h * .58, w * .12, h * .47, w * .22, h * .38)
      ..cubicTo(w * .22, h * .49, w * .27, h * .54, w * .34, h * .57)
      ..cubicTo(w * .31, h * .37, w * .39, h * .17, w * .52, h * .03)
      ..close();
    final gradient = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: active
          ? const [Color(0xFFBB3D2B), Color(0xFFF7953D), Color(0xFFFFD283)]
          : const [Color(0xFF9A6453), Color(0xFFCD966B), Color(0xFFE9B983)],
    );
    canvas.drawPath(
      flame,
      Paint()..shader = gradient.createShader(Offset.zero & size),
    );

    final ember = Path()
      ..moveTo(w * .50, h * .48)
      ..cubicTo(w * .58, h * .59, w * .82, h * .64, w * .82, h * .77)
      ..cubicTo(w * .82, h * .88, w * .70, h * .95, w * .50, h * .95)
      ..cubicTo(w * .31, h * .95, w * .20, h * .88, w * .20, h * .77)
      ..cubicTo(w * .20, h * .66, w * .41, h * .61, w * .50, h * .48)
      ..close();
    canvas.drawPath(ember, Paint()..color = const Color(0xFFFCE8BE));
  }

  @override
  bool shouldRepaint(_StreakFlamePainter oldDelegate) =>
      oldDelegate.active != active;
}

/// Reads the same canonical projections as BIL's existing pages. Opening Today
/// does not start native synchronization, request permissions or synthesize zero.
class DailyLogStepsShortcut extends ConsumerWidget {
  const DailyLogStepsShortcut({super.key, required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(connectedHealthProvider).value;
    final steps = connectedHealthDailyStepTotals(
      snapshot,
      date,
    )[DateUtils.dateOnly(date)];
    return ListTile(
      key: const Key('daily-log-steps-shortcut'),
      minTileHeight: 64,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: Text(
        connectedHealthDataTypeText(context, 'steps'),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        steps == null
            ? '—'
            : MaterialLocalizations.of(context).formatDecimal(steps.round()),
        key: const Key('daily-log-steps-value'),
      ),
      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
      onTap: () => context.push('/connected-health/steps/history'),
    );
  }
}

class DailyLogWeightShortcut extends ConsumerWidget {
  const DailyLogWeightShortcut({super.key, required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(weightHistoryProvider);
    final system =
        ref.watch(measurementSystemProvider).value ?? MeasurementSystem.metric;
    // An older diary must never display a later measurement as its own.
    final end = DateTime(date.year, date.month, date.day + 1);
    final rows = history.value?.where((row) => row.date.isBefore(end)).toList()
      ?..sort((a, b) => b.date.compareTo(a.date));
    final weight = rows?.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            context.strings.text('Weight'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        DailyLogTodayCard(
          key: const Key('daily-log-weight-shortcut'),
          child: ListTile(
            minTileHeight: 64,
            title: Text(
              weight == null
                  ? '—'
                  : '${UnitConverter.weightFromKg(weight.weight, system).toStringAsFixed(1)} ${UnitConverter.weightUnit(system)}',
              key: const Key('daily-log-weight-value'),
            ),
            subtitle: weight == null
                ? null
                : Text(
                    MaterialLocalizations.of(
                      context,
                    ).formatMediumDate(weight.date.toLocal()),
                  ),
            trailing: const Icon(Icons.chevron_right_rounded, size: 18),
            onTap: () => context.push(
              Uri(
                path: '/weight-history',
                queryParameters: {'date': dayKeyFor(date)},
              ).toString(),
            ),
          ),
        ),
      ],
    );
  }
}

class DailyLogNotesShortcut extends ConsumerWidget {
  const DailyLogNotesShortcut({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(selectedDailyLogProvider);
    final selection = DailyBodyContextCodec.decode(
      log.isLoading ? null : log.value?.notes,
    );
    final contextLabels = selection.selected
        .map((key) => _dailyContextLabel(context, key))
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    final summary = <String>[
      if (selection.note.trim().isNotEmpty) selection.note.trim(),
      if (contextLabels.isNotEmpty) contextLabels.join(' · '),
      if (selection.other.trim().isNotEmpty) selection.other.trim(),
    ].join('\n');
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            dailyBodyContextCopy(context, 'title'),
            key: const Key('daily-log-body-context-title'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          KeyedSubtree(
            key: const Key('daily-log-notes-shortcut'),
            child: DailyLogTodayCard(
              key: const Key('daily-log-body-context-link'),
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                horizontalTitleGap: 12,
                minTileHeight: 64,
                title: Text(
                  summary.isNotEmpty
                      ? summary
                      : dailyBodyContextCopy(context, 'nothingNotable'),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
                // The saved selection/note above is the only changing copy on
                // this shortcut. A fixed fallback sentence could remain in
                // English for an incomplete locale and made the card look
                // editable even though editing belongs on the focused page.
                trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                onTap: () => context.push(
                  '/daily-log/body-context',
                  extra: DiaryRouteDay.fromSelection(context, ref),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _dailyContextLabel(BuildContext context, String key) {
  if (!dailyBodyContextEnglishCopy.containsKey(key)) return '';
  return dailyBodyContextCopy(context, key);
}
