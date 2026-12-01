import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _librarySource(String path) {
  final library = File(path);
  final entrypoint = library.readAsStringSync();
  final parts = RegExp(r"part '([^']+)';")
      .allMatches(entrypoint)
      .map((match) => File('${library.parent.path}/${match.group(1)!}'));
  return <String>[
    entrypoint,
    for (final part in parts) part.readAsStringSync(),
  ].join('\n');
}

void main() {
  test('unknown barcode requires photo evidence before existing Vision path', () {
    final backend = File(
      'supabase/functions/barcode-lookup/index.ts',
    ).readAsStringSync();
    final foodPage = _librarySource('lib/features/nutrition/food_page.dart');
    final router = [
      File('lib/app/router/app_router.dart').readAsStringSync(),
      File('lib/app/router/app_community_routes.dart').readAsStringSync(),
    ].join('\n');
    final coach = _librarySource(
      'lib/features/intelligence_center/presentation/'
      'intelligence_center_page.dart',
    );
    final vision = File(
      'lib/features/nutrition/services/meal_image_analysis_service.dart',
    ).readAsStringSync();
    final usage = File(
      'lib/features/nutrition/repositories/meal_vision_usage_repository.dart',
    ).readAsStringSync();

    // Digits alone never invoke or invent a Gemini result. A genuine validated
    // cache/USDA miss explicitly asks for product-label evidence.
    expect(backend, contains('bil_get_cached_barcode'));
    expect(backend, contains('api.nal.usda.gov'));
    expect(
      backend,
      matches(RegExp(r'''next_step\s*:\s*['"]capture_product_label['"]''')),
    );
    expect(backend, isNot(contains('image_base64')));

    // The miss UI hands off only after the user accepts the label-photo guide.
    expect(
      foodPage,
      matches(
        RegExp(
          r'enum\s+_UnverifiedBarcodeAction\s*\{[\s\S]*?'
          r'\bscanProductLabel\s*,[\s\S]*?\}',
        ),
      ),
    );
    expect(
      foodPage,
      matches(RegExp(r'_UnverifiedBarcodeAction\s*\.\s*scanProductLabel')),
    );
    expect(
      foodPage,
      matches(
        RegExp(
          r'else if \(action == _UnverifiedBarcodeAction\.scanProductLabel\) \{\s*'
          r'[\s\S]*?final accepted = await Navigator\.of\(context\)\.push<bool>\([\s\S]*?'
          r'const MealImageGuidePage\(\)[\s\S]*?'
          r'if \(accepted == true && mounted && sameOwner\(\)\) \{\s*'
          r"await context\.push\(\s*'/intelligence-center\?vision=capture&barcode=",
        ),
      ),
    );
    expect(
      router,
      contains("state.uri.queryParameters['vision'] == 'capture'"),
    );
    expect(router, contains("state.uri.queryParameters['barcode']"));

    // Existing Vision performs the provider call, preserves server quota/
    // idempotency telemetry, and requires review without auto logging.
    expect(coach, contains('startWithVisionCapture'));
    expect(coach, contains('initialBarcode'));
    expect(coach, contains('await _analyzeFoodImageInChat()'));
    expect(coach, contains('showMealImageReviewDialog'));
    expect(coach, contains('Nothing was logged'));
    // The former copy literal moved behind Food V2. Check the actual two
    // review gates and the guarded repository commit instead of stale copy.
    expect(coach, contains('selections.isEmpty'));
    expect(coach, contains('CoachFoodReviewCard('));
    expect(coach, contains('if (!writeAllowed())'));
    expect(coach, contains('commitCoachMeal('));
    expect(vision, contains("'x-idempotency-key': idempotencyKey"));
    expect(usage, contains("rpc('bil_get_ai_usage_status')"));
    expect(usage, isNot(contains("rpc('bil_get_vision_usage')")));
  });
}
