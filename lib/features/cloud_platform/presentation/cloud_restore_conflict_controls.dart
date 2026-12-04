import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import '../../../app/localization/cloud_custom_diary_conflict_copy.dart';
import '../../../app/localization/runtime_copy_cloud_restore.dart';
import '../../nutrition/presentation/printed_carbohydrate_review_copy.dart';
import '../providers/cloud_restore_conflict_provider.dart';
import '../providers/cloud_restore_providers.dart';
import '../services/cloud_restore_consent_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/cloud_manual_sync_status_provider.dart';
import '../services/cloud_nutrition_snapshot_codec.dart';
import 'cloud_custom_diary_conflict_details.dart';

class CloudRestoreConflictControls extends ConsumerStatefulWidget {
  const CloudRestoreConflictControls({super.key});
  @override
  ConsumerState<CloudRestoreConflictControls> createState() =>
      _ConflictControlsState();
}

class _ConflictControlsState
    extends ConsumerState<CloudRestoreConflictControls> {
  bool busy = false;
  String? message;
  String tr(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  @override
  Widget build(BuildContext context) {
    final syncing = ref.watch(cloudManualSyncStatusProvider).isSyncing;
    final baseOff = ref.watch(cloudRestoreBaseConsentOffProvider);
    final asyncConsent = ref.watch(cloudRestoreConsentStateProvider);
    final consent = asyncConsent.value;
    final canReview =
        !baseOff &&
        !asyncConsent.isLoading &&
        !asyncConsent.hasError &&
        consent?.availability == CloudRestoreConsentAvailability.available &&
        consent!.grantedScopes.isNotEmpty;
    final disabledReason = baseOff
        ? CloudRestoreCopy.baseRequired
        : asyncConsent.isLoading
        ? CloudRestoreCopy.checking
        : asyncConsent.hasError
        ? CloudRestoreCopy.unavailable
        : switch (consent?.availability) {
            CloudRestoreConsentAvailability.available => null,
            CloudRestoreConsentAvailability.baseConsentRequired =>
              CloudRestoreCopy.baseRequired,
            CloudRestoreConsentAvailability.signedOut =>
              CloudRestoreCopy.signIn,
            _ => CloudRestoreCopy.unavailable,
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const BilNavigationFeedback(
            child: Icon(Icons.compare_arrows),
          ),
          title: Text(
            tr('Review backup conflicts', 'مراجعة تعارضات النسخة الاحتياطية'),
          ),
          subtitle: Text(
            canReview
                ? tr(
                    'Choose a version; local changes remain saved until your decision.',
                    'اختر النسخة؛ تبقى تعديلاتك المحلية محفوظة حتى قرارك.',
                  )
                : disabledReason != null
                ? CloudRestoreCopy.text(context, disabledReason)
                : tr(
                    'Enable Nutrition backup or Goal backup before reviewing backup conflicts.',
                    'فعّل النسخ الاحتياطي للتغذية أو الأهداف قبل مراجعة تعارضات النسخ.',
                  ),
          ),
          onTap: busy || syncing || !canReview ? null : _review,
          key: const Key('cloud-restore-review-conflicts'),
        ),
        if (busy) const BilFeatureWelcomeStatus(),
        if (message != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(liveRegion: true, child: Text(message!)),
          ),
      ],
    );
  }

  Future<void> _review() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final service = ref.read(cloudRestoreConflictServiceProvider);
      final choices = await service.read();
      if (!mounted) return;
      setState(() => busy = false);
      if (choices.isEmpty) {
        setState(
          () => message = tr(
            'No unresolved conflicts.',
            'لا توجد تعارضات معلقة.',
          ),
        );
        return;
      }
      var skippedPrintedLabel = false;
      var skippedCustomDiary = false;
      for (final choice in choices) {
        if (!mounted) return;
        final customDiary = choice.isCustomLayout || choice.isCustomMeal;
        final keep = await showDialog<bool>(
          context: context,
          builder: (context) => BilPearlMaterialAlertDialog(
            scrollable: true,
            title: Text(tr('Choose the saved version', 'اختر النسخة المحفوظة')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (customDiary)
                  CloudCustomDiaryConflictDetails(
                    local: choice.local,
                    remote: choice.remote,
                    canUseCloud: choice.canUseCloud,
                  )
                else if (choice.canUseCloud) ...[
                  Text(_describe(choice.local, comparedWith: choice.remote)),
                  const SizedBox(height: 12),
                  Text(
                    tr('Cloud: ', 'السحابة: ') +
                        _describe(choice.remote, comparedWith: choice.local),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr(
                      'Your local version is retained in recovery history before replacement.',
                      'تُحفظ نسختك المحلية في سجل الاستعادة قبل استبدالها.',
                    ),
                  ),
                ] else
                  Text(
                    tr(
                      'These label versions cannot be compared. Sync and review the current food or meal first.',
                      'لا يمكن مقارنة نسختي الملصق. زامن أولًا ثم راجع الطعام أو الوجبة الحالية.',
                    ),
                  ),
              ],
            ),
            actionsOverflowDirection: VerticalDirection.down,
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Cancel', 'إلغاء')),
              ),
              TextButton(
                key: const Key('restore-keep-local'),
                onPressed: choice.canKeepLocal
                    ? () => Navigator.pop(context, true)
                    : null,
                child: Text(
                  tr('Keep this device’s version', 'الاحتفاظ بنسخة هذا الجهاز'),
                ),
              ),
              FilledButton(
                key: const Key('restore-use-cloud'),
                onPressed: choice.canUseCloud
                    ? () => Navigator.pop(context, false)
                    : null,
                child: Text(tr('Use cloud version', 'استخدام نسخة السحابة')),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (keep == null) {
          if (choice.canUseCloud || choice.canKeepLocal) return;
          if (customDiary) {
            skippedCustomDiary = true;
          } else {
            skippedPrintedLabel = true;
          }
          continue;
        }
        setState(() => busy = true);
        final result = await service.resolve(choice, keepLocal: keep);
        if (!mounted) return;
        if (!result.completed) {
          setState(
            () => message = tr(
              'The choice is saved; synchronization still needs a retry or review.',
              'حُفظ الاختيار؛ ما زالت المزامنة تحتاج إعادة محاولة أو مراجعة.',
            ),
          );
          return;
        }
        setState(() => busy = false);
      }
      if (mounted) {
        final pendingMessages = [
          if (skippedPrintedLabel)
            tr(
              'A printed label still needs review.',
              'لا يزال هناك ملصق غذائي يحتاج إلى المراجعة.',
            ),
          if (skippedCustomDiary)
            cloudCustomDiaryConflictCopy(
              Localizations.localeOf(context),
            ).unavailable,
        ];
        setState(
          () => message = pendingMessages.isEmpty
              ? tr('Saved versions verified.', 'تم التحقق من النسخ المحفوظة.')
              : pendingMessages.join('\n'),
        );
      }
    } on Object {
      if (mounted) {
        setState(
          () => message = tr(
            'Unable to complete the review. Refresh and try again; your data remains saved.',
            'تعذر إكمال المراجعة. حدّث وحاول مجددًا؛ بياناتك محفوظة.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _describe(
    CloudNutritionSnapshot? snapshot, {
    CloudNutritionSnapshot? comparedWith,
  }) {
    if (snapshot == null || snapshot.deleted) {
      return tr('Deleted record', 'سجل محذوف');
    }
    final data = snapshot.data;
    if (snapshot.type == 'printed_label') {
      final label = data['label']! as Map;
      final copy = PrintedCarbohydrateReviewCopy.of(context);
      final name =
          data['name'] ?? tr('Printed nutrition label', 'الملصق الغذائي');
      final day = data['dayKey'];
      final fiber = switch (label['carbohydrateBasis']) {
        'includesFiber' => copy.includesFiber,
        'excludesFiber' => copy.excludesFiber,
        _ => copy.unknown,
      };
      final serving = tr('Per serving', 'لكل حصة');
      final servingGrams = label['printedServingGrams'] as num?;
      final basis = label['printedBasis'] == 'perServing'
          ? servingGrams != null
                ? "$serving · ${_labelNumber(servingGrams)} ${tr('g', 'غ')}"
                : serving
          : "${_labelNumber(label['basisQuantity'] as num)} ${label['basisUnit']}";
      return [
        [name, ?day].join(' · '),
        basis,
        if (label['declaredCarbohydratesGrams'] case final num grams)
          "${tr('Carbohydrate', 'الكربوهيدرات')} · ${_labelNumber(grams)} ${tr('g', 'غ')}",
        if (label['carbohydrateBasis'] != null ||
            label['declaredCarbohydratesGrams'] != null)
          '${copy.basis} · $fiber',
        if (label['netCarbohydratesGrams'] case final num grams)
          "${copy.printedNet} · ${_labelNumber(grams)} ${tr('g', 'غ')}",
        if (label['polyolsGrams'] case final num grams)
          "${copy.polyols} · ${_labelNumber(grams)} ${tr('g', 'غ')}",
        if (label['marketDeclaration'] case final String market)
          '${copy.market} · $market',
        if (label['preparationState'] case final String state) state,
      ].join('\n');
    }
    if (snapshot.type == 'food') {
      return ((data['food'] as Map?)?['name'] ?? tr('Food', 'غذاء')).toString();
    }
    if (snapshot.type == 'recipe') {
      return (((data['recipe'] as Map?)?['recipe'] as Map?)?['name'] ??
              tr('Recipe', 'وصفة'))
          .toString();
    }
    if (snapshot.type == 'meal') {
      return '${(data['meal'] as Map?)?['dayKey']} · ${(data['meal'] as Map?)?['name']}';
    }
    if (snapshot.type == 'closed_day') {
      final day = data['dayKey'];
      if (data['lifecycleState'] != 'closed') {
        return '$day · ${tr('Open diary', 'يومية مفتوحة')}';
      }
      final totals = data['totals'] as Map?;
      return '$day · ${tr('Closed diary', 'يومية مغلقة')} · ${_goalText(totals?['calories'])} kcal';
    }
    final values = data['values'] as Map?;
    final other = comparedWith?.data['values'] as Map?;
    final lines = [
      '${tr('Nutrition goals', 'أهداف التغذية')} · ${_goalText(values?['goal.calories'])} kcal',
    ];
    for (final (macro, en, ar) in const [
      ('carbs', 'Carbohydrate', 'الكربوهيدرات'),
      ('protein', 'Protein', 'البروتين'),
      ('fat', 'Fat', 'الدهون'),
    ]) {
      final grams = values?['goal.${macro}Grams'];
      final percent = values?['goal.${macro}Percent'];
      if (_sameGoal(grams, other?['goal.${macro}Grams']) &&
          _sameGoal(percent, other?['goal.${macro}Percent'])) {
        continue;
      }
      lines.add(
        '${tr(en, ar)}: ${_goalText(grams)} ${tr('g', 'غ')} · ${_goalText(percent)}%',
      );
    }
    return lines.join('\n');
  }

  bool _sameGoal(Object? a, Object? b) {
    final left = double.tryParse(a?.toString() ?? '');
    final right = double.tryParse(b?.toString() ?? '');
    if (left != null && right != null && left.isFinite && right.isFinite) {
      return left == right;
    }
    return a == b;
  }

  String _labelNumber(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0$'), '');

  String _goalText(Object? raw) {
    final value = double.tryParse(raw?.toString() ?? '');
    if (value == null || !value.isFinite) return '—';
    return value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  }
}
