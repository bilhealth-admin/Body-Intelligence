import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/environment/app_environment.dart';
import '../../../data/database/database_provider.dart';
import '../domain/recipe_share_link.dart';
import '../services/recipe_share_client.dart';
import '../services/recipe_share_owner_store.dart';
import 'trusted_recipe_providers.dart';

final recipeShareConfigurationProvider = Provider<RecipeShareConfiguration?>(
  (_) => RecipeShareConfiguration.current,
);

final recipeShareSessionOwnerProvider = Provider<String? Function()>((_) {
  return () => AppEnvironment.supabaseRuntimeReady
      ? Supabase.instance.client.auth.currentUser?.id
      : null;
});

final recipeShareClientProvider = Provider<RecipeShareClient?>((ref) {
  final configuration = ref.watch(recipeShareConfigurationProvider);
  if (configuration == null || !AppEnvironment.supabaseRuntimeReady) {
    return null;
  }
  final transport = http.Client();
  ref.onDispose(transport.close);
  return RecipeShareClient(
    configuration: configuration,
    httpClient: transport,
    publishableKey: AppEnvironment.supabaseAnonKey,
    accessToken: (owner) {
      final session = Supabase.instance.client.auth.currentSession;
      return session?.user.id == owner ? session?.accessToken : null;
    },
  );
});

final recipeShareOwnerProvider = Provider<RecipeShareOwnerStore?>((ref) {
  final client = ref.watch(recipeShareClientProvider);
  if (client == null) return null;
  final database = ref.watch(databaseProvider);
  final owner = database.localOwnerId;
  if (owner == null || client.accessToken(owner) == null) return null;
  return RecipeShareOwnerStore(
    owner: owner,
    client: client,
    recipes: ref.watch(trustedRecipeRepositoryProvider),
    stillCurrent: () =>
        ref.mounted &&
        identical(database, ref.read(databaseProvider)) &&
        client.accessToken(owner) != null,
    storage: const FlutterSecureStorage(
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.unlocked_this_device,
      ),
    ),
  );
});
