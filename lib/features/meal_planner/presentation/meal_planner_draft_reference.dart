part of 'meal_planner_page.dart';

/// Saved specialist notes shown alongside the owner's existing plan editor.
final class MealPlannerDraftReference {
  MealPlannerDraftReference({
    required this.ownerId,
    required this.title,
    required Iterable<String> actions,
    required this.isOwnerCurrent,
  }) : actions = List.unmodifiable(actions);

  final String ownerId;
  final String title;
  final List<String> actions;
  final bool Function() isOwnerCurrent;
}

final class _MealPlannerDraftReferenceCard extends StatelessWidget {
  const _MealPlannerDraftReferenceCard({required this.reference});

  final MealPlannerDraftReference reference;

  @override
  Widget build(BuildContext context) => BilPearlMaterialCard(
    child: ExpansionTile(
      key: const Key('meal-planner-specialist-draft-reference'),
      leading: const Icon(Icons.article_outlined),
      title: Text(reference.title),
      children: [
        for (final action in reference.actions) ListTile(title: Text(action)),
      ],
    ),
  );
}
