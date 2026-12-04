import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/app/theme/bil_semantic_icons.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import '../../data/repositories/preferences_repository.dart';
import '../commerce/presentation/premium_route_glass_gate.dart';
import '../recipe_import/presentation/recipe_draft_form.dart';
import '../recipe_import/presentation/trusted_recipe_import_page.dart';
import '../recipe_import/services/trusted_recipe_parser.dart';
import 'package:body_intelligence_log/shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'specialist_plan_review.dart';
import 'specialist_share_adapters.dart';
import 'specialist_proposal_draft_store.dart';
import 'specialist_share_page.dart';
import 'specialist_share_repository.dart';

final class SpecialistShareSettingsTile extends ConsumerWidget {
  const SpecialistShareSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!specialistSharingEnabled) return const SizedBox.shrink();
    return ListTile(
      key: const Key('sharing-privacy-specialist-sharing'),
      leading: const BilSemanticIconBadge(kind: BilSemanticIconKind.profile),
      title: Text(
        specialistText(context, 'Specialist sharing', 'المشاركة مع الأخصائي'),
      ),
      trailing: const BilNavigationFeedback(
        child: Icon(Icons.chevron_right_rounded),
      ),
      onTap: AppEnvironment.supabaseRuntimeReady
          ? () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SpecialistSharePage(
                  gateway: SupabaseSpecialistShareGateway(
                    Supabase.instance.client,
                  ),
                  openPlanDraft: openSpecialistPlanReview,
                  openRecipeDraft:
                      (pageContext, owner, draft, isCurrent) async {
                        bool ownsDraft() =>
                            context.mounted &&
                            isCurrent() &&
                            ref.read(databaseProvider).localOwnerId == owner;
                        if (!ownsDraft() ||
                            draft.content.kind !=
                                SpecialistProposalKind.recipe) {
                          throw const SpecialistSessionChanged();
                        }
                        final ingredients =
                            TrustedRecipeParser.pasteIngredientLines(
                              draft.content.lines.join('\n'),
                              availableRows:
                                  TrustedRecipeParser.ingredientLimit,
                            );
                        final seed = RecipeDraftFormSeed(
                          name: draft.content.title,
                          ingredients: ingredients,
                          steps: draft.content.steps,
                          isOwnerCurrent: ownsDraft,
                        );
                        await Navigator.of(pageContext).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => PremiumRouteGlassGate(
                              feature: PremiumGateFeature.recipeImport,
                              child: TrustedRecipeImportPage(formSeed: seed),
                            ),
                          ),
                        );
                      },
                  loadDraftStore: (owner, isCurrent) async {
                    if (!context.mounted || !isCurrent()) {
                      throw const SpecialistSessionChanged();
                    }
                    final database = ref.read(databaseProvider);
                    if (database.localOwnerId != owner) {
                      throw const SpecialistSessionChanged();
                    }
                    return SpecialistProposalDraftStore(
                      PreferencesRepository(database),
                    );
                  },
                  loadSnapshot: (owner, period, scopes, isCurrent) async {
                    if (!context.mounted || !isCurrent()) {
                      throw const SpecialistSessionChanged();
                    }
                    return loadSpecialistJournalSnapshot(
                      ref.read(databaseProvider),
                      owner,
                      period,
                      scopes,
                      isCurrent,
                    );
                  },
                ),
              ),
            )
          : null,
    );
  }
}
