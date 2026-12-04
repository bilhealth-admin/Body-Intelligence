import 'package:flutter/material.dart';

import '../../../app/localization/cloud_custom_diary_conflict_copy.dart';
import '../../../app/localization/diary_meal_slot_copy.dart';
import '../services/cloud_nutrition_snapshot_codec.dart';

/// Shows the visible effects of a choice without exposing sync identifiers.
class CloudCustomDiaryConflictDetails extends StatelessWidget {
  const CloudCustomDiaryConflictDetails({
    required this.local,
    required this.remote,
    required this.canUseCloud,
    super.key,
  });

  final CloudNutritionSnapshot? local;
  final CloudNutritionSnapshot remote;
  final bool canUseCloud;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final copy = cloudCustomDiaryConflictCopy(locale);
    final sectionStyle = Theme.of(context).textTheme.titleSmall;
    final isLayout = remote.type == 'slot_layout';
    final slotTitle = diaryMealSlotCopy(locale).title;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isLayout) ...[
          Text(slotTitle, style: sectionStyle),
          const SizedBox(height: 8),
        ],
        Text(copy.device, style: sectionStyle),
        _summary(local, copy),
        const SizedBox(height: 12),
        Text(copy.cloud, style: sectionStyle),
        _summary(remote, copy),
        if (isLayout || !canUseCloud) const SizedBox(height: 16),
        if (isLayout) Text(copy.layoutChoice),
        if (!canUseCloud) Text(copy.unavailable),
      ],
    );
  }

  Widget _summary(
    CloudNutritionSnapshot? snapshot,
    CloudCustomDiaryConflictCopy copy,
  ) {
    if (snapshot == null || snapshot.deleted) return Text(copy.empty);
    if (snapshot.type == 'slot_layout') {
      final slots = snapshot.data['slots'];
      final lines = [
        if (slots is List)
          for (final slot in slots)
            if (slot case {
              'name': final String name,
              'archived': final bool archived,
            })
              archived ? '$name · ${copy.archived}' : name,
      ];
      return Text(lines.isEmpty ? copy.empty : lines.join('\n'));
    }
    final meal = snapshot.data['meal'];
    if (meal is! Map) return Text(copy.empty);
    final lines = [
      if (meal['name'] case final String name when name.isNotEmpty) name,
      if (meal['dayKey'] case final String day when day.isNotEmpty) day,
      if (meal['slotName'] case final String name when name.isNotEmpty)
        meal['slotArchived'] == true ? '$name · ${copy.archived}' : name,
    ];
    return Text(lines.isEmpty ? copy.empty : lines.join('\n'));
  }
}
