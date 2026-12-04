part of 'weekly_report_page.dart';

const _weeklyCalorieGoalColor = Color(0xFF8AA5AB);

class _Body extends ConsumerWidget {
  const _Body({required this.report});
  final WeeklyReportSnapshot report;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = report.days;
    final theme = Theme.of(context);
    final calorieColor = BilProgressPalette.color(
      BilProgressTone.calories,
      theme.brightness,
    );
    final localizations = MaterialLocalizations.of(context);
    final grams = FoodPresentationLocalizer.servingUnit(
      'g',
      Localizations.localeOf(context).toLanguageTag(),
    );
    final dailyStepGoal = ref.watch(storedDailyStepGoalProvider).asData?.value;
    final verifiedSubscription = ref.watch(verifiedSubscriptionAccessProvider);
    final presentation = ref.watch(verifiedSubscriptionPresentationProvider);
    final verified = verifiedSubscription.asData?.value;
    final premiumActive =
        verified?.authority == EntitlementAuthority.verifiedServer
        ? verified!.grants(CommerceEntitlement.advancedIntelligence)
        : ref.watch(verifiedFreePresentationProvider)
        ? false
        : null;
    final end = days.isEmpty ? '' : days.last.dayKey;
    final memberSince =
        ref.watch(accountCreatedAtProvider) ??
        ref
            .watch(userProfileProvider)
            .whenOrNull(data: (profile) => profile?.createdAt);
    final memberSinceCopy = memberSince == null
        ? _t(context, 'member_since_unavailable')
        : MaterialLocalizations.of(context).formatMediumDate(memberSince);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        const _WeeklyNutritionCover(),
        const SizedBox(height: 12),
        _WeeklyNumbersSummary(report: report),
        const SizedBox(height: 18),
        if (presentation.hasError)
          ListTile(
            key: const Key('weekly-entitlement-error'),
            leading: const Icon(Icons.cloud_off_rounded),
            title: Text(_t(context, 'subscription_check_unavailable')),
            trailing: TextButton(
              onPressed: () =>
                  ref.invalidate(verifiedSubscriptionStateProvider),
              child: Text(context.strings.text('Retry')),
            ),
          ),
        _Section(
          key: const Key('weekly-calories-section'),
          title: _t(context, 'calories'),
          icon: Icons.local_fire_department_outlined,
          children: [
            _Value(
              _weeklySurfaceText(
                context,
                'Average per day with complete calorie records',
              ),
              report.averageRecordedCalories == null
                  ? '—'
                  : '${localizations.formatDecimal(report.averageRecordedCalories!.round())} ${context.strings.text('kcal')}',
            ),
            Text(
              _weeklySurfaceText(
                    context,
                    'Saved food entries. Days with calories for every entry: {n} of {days} food days. Select a day on the chart for details.',
                  )
                  .replaceAll('{n}', '${report.completeCalorieDays}')
                  .replaceAll('{days}', '${report.foodDays}'),
              key: const Key('weekly-calorie-coverage'),
            ),
            const SizedBox(height: 8),
            _Bars(days: days, barsColor: calorieColor),
            const SizedBox(height: 8),
            _ChartLegend(
              items: [
                (_t(context, 'legend_logged'), calorieColor),
                if (report.weeklyCalorieGoal != null)
                  (_t(context, 'legend_goal'), _weeklyCalorieGoalColor),
                (
                  _t(context, 'legend_no_entry'),
                  theme.colorScheme.outlineVariant,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (premiumActive == true)
              Semantics(
                key: const Key('weekly-calories-premium-cta'),
                container: true,
                label: _t(context, 'premium_active'),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _t(context, 'premium_active'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (premiumActive == false)
              _ResponsiveAction(
                key: const Key('weekly-go-premium'),
                onPressed: () => context.push('/plans'),
                icon: Icons.workspace_premium_outlined,
                label: _t(context, 'unlock_calorie_insights'),
                filled: true,
              ),
            const SizedBox(height: 10),
          ],
        ),
        _Section(
          key: const Key('weekly-macros-section'),
          title: _t(context, 'macros'),
          icon: Icons.donut_large_rounded,
          children: [
            _Value(
              _t(context, 'protein'),
              '${report.totalProteinG.toStringAsFixed(0)} $grams',
            ),
            _Value(
              _t(context, 'carbs'),
              '${report.totalCarbsG.toStringAsFixed(0)} $grams',
            ),
            _Value(
              _t(context, 'fat'),
              '${report.totalFatG.toStringAsFixed(0)} $grams',
            ),
            const SizedBox(height: 12),
            _MacroDistribution(report: report),
            const SizedBox(height: 8),
            _ResponsiveAction(
              key: const Key('weekly-macro-importer-link'),
              onPressed: () => context.push('/nutrition'),
              icon: Icons.add_chart_rounded,
              label: _weeklySurfaceText(context, 'Open nutrition importer'),
            ),
          ],
        ),
        _Section(
          key: const Key('weekly-exercise-section'),
          title: _t(context, 'exercise_steps'),
          icon: Icons.directions_run_rounded,
          children: [
            Text(
              _weeklySurfaceText(
                context,
                'Connect a supported app or device to bring saved activity into your weekly picture.',
              ),
            ),
            const SizedBox(height: 6),
            _ResponsiveAction(
              key: const Key('weekly-connected-health-cta'),
              onPressed: () => context.push('/connected-health'),
              icon: Icons.devices_other,
              label: _weeklySurfaceText(context, 'Connect apps and devices'),
            ),
            _Value(
              _t(context, 'weekly_goal'),
              dailyStepGoal == null
                  ? '—'
                  : localizations.formatDecimal(dailyStepGoal * days.length),
              key: const Key('weekly-step-goal-value'),
            ),
            if (dailyStepGoal != null)
              Text(
                '${_t(context, 'daily_step_goal')} × ${localizations.formatDecimal(days.length)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            _Value(
              _t(context, 'exercise'),
              '${report.exerciseDays} ${_t(context, 'days')}',
            ),
            _Value(
              _t(context, 'steps'),
              report.totalSteps == null
                  ? '—'
                  : localizations.formatDecimal(report.totalSteps!),
            ),
            const SizedBox(height: 8),
            _ActivityChart(key: ValueKey('weekly-activity-$end'), days: days),
            _ChartLegend(
              items: [
                (_t(context, 'steps'), Theme.of(context).colorScheme.primary),
              ],
            ),
          ],
        ),
        _Section(
          key: const Key('weekly-frequent-section'),
          title: _t(context, 'frequent'),
          icon: Icons.restaurant_menu_rounded,
          children: report.frequentFoods.isEmpty
              ? [
                  Center(
                    child: Text(
                      _t(context, 'frequent_empty_action'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ]
              : [
                  for (final item in report.frequentFoods.entries)
                    _Value(item.key, '${item.value}\u00D7'),
                ],
        ),
        const SizedBox(height: 14),
        _Food(report: report),
        const SizedBox(height: 18),
        _WeeklyEvidenceDeck(report: report),
        const SizedBox(height: 16),
        _Section(
          title: _t(context, 'premium_insights'),
          icon: premiumActive == true
              ? Icons.workspace_premium_rounded
              : premiumActive == false
              ? Icons.lock_outline_rounded
              : Icons.insights_outlined,
          children: [
            Semantics(
              key: const Key('weekly-report-premium-state'),
              label: premiumActive == null
                  ? _t(context, 'premium_insights')
                  : _weeklyPremiumState(context, premiumActive),
              button: premiumActive == false,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: premiumActive == false
                    ? () => context.push('/plans')
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    premiumActive == true
                        ? _t(context, 'premium_truth')
                        : premiumActive == false
                        ? _weeklyPremiumState(context, false)
                        : _t(context, 'premium_insights'),
                  ),
                ),
              ),
            ),
          ],
        ),
        _Section(
          key: const Key('weekly-alltime-section'),
          title: _t(context, 'all_time'),
          icon: Icons.insights_rounded,
          children: [
            _Value(
              _weeklySurfaceText(context, 'Member since'),
              memberSinceCopy,
              key: const Key('weekly-member-since-value'),
            ),
            _Value(
              _weeklySurfaceText(context, 'Foods logged'),
              '${report.allTimeFoodCount}',
            ),
            _Value(_t(context, 'meals'), '${report.allTimeMealCount}'),
            _Value(_t(context, 'exercise'), '${report.allTimeExerciseDays}'),
            _Value(
              _t(context, 'steps'),
              report.allTimeSteps == null ? '—' : '${report.allTimeSteps}',
            ),
          ],
        ),
        _Section(
          key: const Key('weekly-keep-section'),
          title: _t(context, 'keep_it_up'),
          icon: Icons.local_fire_department_rounded,
          children: [
            Center(
              child: Text(
                _weeklySurfaceText(
                  context,
                  'Continue to log in every day to keep your streak going.',
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                '${report.loggingStreakDays} ${_t(context, 'days')}!',
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ],
    );
  }
}
