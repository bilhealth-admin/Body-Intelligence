import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/community/presentation/community_copy.dart';
import 'package:body_intelligence_log/features/community/presentation/community_food_correction_copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'food correction copy resolves for every supported production locale',
    () {
      for (final tag in BilLocalePolicy.productionTags) {
        for (final source in CommunityFoodCorrectionCopy.sources) {
          final expected = CommunityFoodCorrectionCopy.resolve(source, tag);
          expect(expected, isNotNull, reason: '$tag: $source');
          expect(expected, isNotEmpty, reason: '$tag: $source');
          expect(
            communityTextForLanguage(tag, source, 'نسخة عربية احتياطية'),
            expected,
            reason: '$tag: $source',
          );
          if (tag != 'en') {
            expect(expected, isNot(source), reason: '$tag: $source');
          }
        }
      }
    },
  );
}
