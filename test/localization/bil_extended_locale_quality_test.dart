import 'package:body_intelligence_log/app/localization/bil_extended_locale_quality.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_extended.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('20 extended catalogs cover the complete runtime surface', () {
    final report = BilExtendedLocaleQuality.audit();
    expect(report.catalogCount, 20);
    expect(report.keyCount, greaterThanOrEqualTo(270));
    expect(report.errors, isEmpty, reason: report.errors.take(20).join('\n'));
    expect(report.passed, isTrue);
    expect(RuntimeCopy.balanced, isTrue);
    expect(ExtendedRuntimeCopy.values, hasLength(report.keyCount));
  });

  test('local setup restore failure resolves directly in all 25 locales', () {
    const key = 'Could not restore your local setup';
    const baseCopy = <String, String>{
      'ar': 'تعذرت استعادة إعدادك المحلي',
      'en': key,
      'fr': 'Impossible de restaurer votre configuration locale.',
      'es': 'No se pudo restaurar tu configuración local.',
      'tr': 'Yerel kurulumunuz geri yüklenemedi.',
    };
    final expected = {...baseCopy, ...ExtendedRuntimeCopy.values[key]!};
    expect(expected.keys.toSet(), RuntimeCopy.supported);
    for (final entry in expected.entries) {
      expect(
        RuntimeCopy.resolve(key, entry.key),
        entry.value,
        reason: entry.key,
      );
    }
  });
}
