import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commerce/presentation/premium_route_glass_gate.dart';
import '../meal_planner/presentation/meal_planner_page.dart';
import 'specialist_proposal_draft_store.dart';
import 'specialist_share_page.dart';
import 'specialist_share_repository.dart';

Future<void> openSpecialistPlanReview(
  BuildContext context,
  String ownerId,
  SpecialistSavedProposalDraft draft,
  bool Function() isCurrent,
  Stream<void> sessionEnd,
) async {
  if (!context.mounted ||
      !isCurrent() ||
      draft.content.kind != SpecialistProposalKind.plan) {
    throw const SpecialistSessionChanged();
  }

  final reference = MealPlannerDraftReference(
    ownerId: ownerId,
    title: draft.content.title,
    actions: draft.content.lines,
    isOwnerCurrent: isCurrent,
  );
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final database = ref.watch(databaseProvider);
          return StreamBuilder<void>(
            stream: sessionEnd,
            builder: (context, _) {
              if (!isCurrent() || database.localOwnerId != ownerId) {
                return Scaffold(
                  appBar: AppBar(),
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        specialistText(
                          context,
                          'This action is unavailable. Check your account, access, and connection.',
                          'هذا الإجراء غير متاح الآن. تحقّق من الحساب والصلاحية والاتصال.',
                        ),
                      ),
                    ),
                  ),
                );
              }
              return PremiumRouteGlassGate(
                feature: PremiumGateFeature.mealPlanner,
                child: MealPlannerPage(draftReference: reference),
              );
            },
          );
        },
      ),
    ),
  );
}
