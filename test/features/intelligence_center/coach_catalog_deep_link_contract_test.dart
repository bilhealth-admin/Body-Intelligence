import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catalog chips resolve to gated local recipe and workout details', () {
    final bubble = File(
      'lib/features/intelligence_center/presentation/'
      'intelligence_center_message_widgets.dart',
    ).readAsStringSync();
    final router = [
      [
        File('lib/app/router/app_router.dart').readAsStringSync(),
        File('lib/app/router/app_community_routes.dart').readAsStringSync(),
      ].join('\n'),
      File('lib/app/router/app_wellness_routes.dart').readAsStringSync(),
    ].join('\n');
    final linkDomain = File(
      'lib/features/intelligence_center/domain/intelligence_message.dart',
    ).readAsStringSync();
    final recipes = File(
      'lib/features/wellness/presentation/recipe_library_page.dart',
    ).readAsStringSync();
    final workouts = File(
      'lib/features/wellness/presentation/bil_workout_routines_page.dart',
    ).readAsStringSync();
    final workoutDetails = File(
      'lib/features/wellness/presentation/bil_workout_routine_details.dart',
    ).readAsStringSync();
    final gate = File(
      'lib/features/commerce/presentation/premium_route_glass_gate.dart',
    ).readAsStringSync();

    expect(bubble, contains('link.isTrustedLocalRoute'));
    expect(bubble, contains('onPressed: () => context.push(link.route)'));
    expect(bubble, contains('IntelligenceMessageLinkKind.recipe'));
    expect(linkDomain, contains('IntelligenceMessageLinkKind.workout'));
    expect(linkDomain, contains("'/wellness/workouts/routines'"));
    expect(bubble, contains('TextDirection.rtl'));
    expect(router, contains("queryParameters['recipe']"));
    expect(router, contains("queryParameters['item']"));
    expect(recipes, contains('recipe.id == requested'));
    // Actual delayed server-repository route tests cover Premium/Free behavior.
    // A raw plan check would mistake unresolved access for Free and ignore
    // expiry; deep links and manual detail opens must share the verified gate.
    expect(
      recipes,
      matches(
        RegExp(
          r'builder: \([^)]*\) => PremiumRouteGlassGate\(\s*'
          r"key: const ValueKey\('recipe-detail-access-gate'\),\s*"
          r'feature: PremiumGateFeature\.recipeLibrary,\s*'
          r'child: _RecipeLibraryDetailVisit\(',
        ),
      ),
    );
    expect(recipes, contains('ownerVisit: openingVisit'));
    expect(recipes, contains('load: () => _repository.loadDetail(summary)'));
    expect(gate, contains('verifiedSubscriptionAccessProvider'));
    expect(recipes, isNot(contains('subscription.plan == CommercePlan.free')));
    expect(recipes, contains('_open(recipe);'));
    expect(workouts, contains('item.stableId == requested'));
    expect(workouts, contains('unawaited(_openInitialItemDetails(item));'));
    expect(workouts, contains('await _openDetails(item);'));
    expect(
      workouts,
      contains('latest?.authority != EntitlementAuthority.verifiedServer'),
    );
    expect(
      workouts,
      contains(
        'A deep link opens its requested detail, never an unsolicited paywall.',
      ),
    );
    expect(
      workoutDetails,
      contains('final locked = !workoutItemAccessGranted'),
    );
    expect(workoutDetails, contains('if (locked)'));
    expect(workoutDetails, contains('_LockedWorkoutPanel'));
  });
}
