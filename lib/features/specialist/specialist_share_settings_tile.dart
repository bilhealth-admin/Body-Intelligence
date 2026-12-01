import 'package:body_intelligence_log/app/environment/app_environment.dart';
import 'package:body_intelligence_log/app/theme/bil_semantic_icons.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'specialist_share_adapters.dart';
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
