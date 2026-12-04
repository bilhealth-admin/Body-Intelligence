import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/environment/app_environment.dart';
import '../../../data/database/database_provider.dart';
import '../../profile/providers/user_profile_provider.dart';
import '../domain/trusted_recipe.dart';
import '../repositories/trusted_recipe_repository.dart';
import '../services/account_recipe_link_reader.dart';
import '../services/recipe_link_reader.dart';

final recipeLinkReaderProvider = Provider<RecipeLinkReader>((ref) {
  final direct = createRecipeLinkReader();
  const relayEnabled = bool.fromEnvironment('BIL_RECIPE_LINK_RELAY_ENABLED');
  if (!relayEnabled || !AppEnvironment.supabaseRuntimeReady) return direct;
  final database = ref.watch(databaseProvider);
  final owner = database.localOwnerId;
  final supabase = Supabase.instance.client;
  if (owner == null || owner != supabase.auth.currentUser?.id) return direct;

  bool stillCurrent() =>
      ref.mounted && identical(database, ref.read(databaseProvider));

  return AccountRecipeLinkReader(
    direct: direct,
    relayAllLinks: kIsWeb,
    invoke: (url) async {
      final session = supabase.auth.currentSession;
      if (!stillCurrent() || session == null || session.user.id != owner) {
        throw const RecipeLinkReadException('invalid_session');
      }
      try {
        final response = await supabase.functions.invoke(
          'recipe-link-read-v1',
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
          body: {'url': url.toString()},
          abortSignal: Future<void>.delayed(const Duration(seconds: 21)),
        );
        if (!stillCurrent() || supabase.auth.currentUser?.id != owner) {
          throw const RecipeLinkReadException('invalid_session');
        }
        return response.data;
      } on FunctionException catch (error) {
        throw RecipeLinkReadException(switch (error.status) {
          400 => 'invalid_url',
          401 => 'invalid_session',
          403 => 'blocked_destination',
          429 => 'rate_limited',
          504 => 'timeout',
          _ => 'unavailable',
        });
      }
    },
  );
});

final trustedRecipeRepositoryProvider = Provider<TrustedRecipeRepository>((
  ref,
) {
  return TrustedRecipeRepository(ref.watch(preferencesRepositoryProvider));
});

final trustedRecipesProvider = StreamProvider<List<SavedTrustedRecipe>>((ref) {
  return ref.watch(trustedRecipeRepositoryProvider).watch();
});
