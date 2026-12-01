import 'dart:io';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dashboard typography hierarchy is explicit and presentation-only', () {
    final files = <String>[
      'lib/features/dashboard/widgets/personal_health_ai_panel.dart',
      'lib/features/dashboard/widgets/premium_dashboard_benchmark.dart',
      'lib/features/dashboard/widgets/daily_return_card.dart',
      'lib/features/dashboard/widgets/dashboard_grid.dart',
      'lib/features/dashboard/widgets/dashboard_section_heading.dart',
    ];
    final source = files
        .map((path) => File(path).readAsStringSync())
        .join('\n');
    // The approved compact fitness group emphasizes only its numeric weight
    // value. All headings, labels and body copy keep the lighter hierarchy.
    final numericWeightStyle = RegExp(
      r'_compactValueStyle\(BuildContext context\)\s*=>\s*Theme\.of\(\s*context,?\s*\)'
      r'\.textTheme\.labelMedium\?\.copyWith\(\s*fontWeight:\s*FontWeight\.w800,'
      r'\s*fontSize:\s*14\s*\)',
    );
    final dailyReturn = File(files[2]).readAsStringSync();
    expect(numericWeightStyle.allMatches(dailyReturn), hasLength(1));
    expect(
      dailyReturn,
      matches(
        RegExp(
          r'Text\(\s*value!,\s*textDirection:\s*TextDirection\.ltr,'
          r'\s*textAlign:\s*largeText\s*\?\s*TextAlign\.center\s*:\s*null,'
          r'\s*style:\s*_compactValueStyle\(context\),\s*\)',
        ),
      ),
    );
    expect(
      source.replaceAll(numericWeightStyle, ''),
      isNot(contains('FontWeight.w800')),
    );
    expect(source, isNot(contains('FontWeight.w900')));
    expect(source, contains('FontWeight.w700'));
    expect(source, contains('letterSpacing: -0.15'));
    expect(source, contains('height: 1.12'));
    expect(source, contains('height: 1.45'));
    expect(source, isNot(contains('Repository(')));
    expect(source, isNot(contains('ProviderScope(')));
  });

  test('flagship theme keeps the approved mobile typography and geometry', () {
    final source = File(
      'lib/app/theme/bil_flagship_theme.dart',
    ).readAsStringSync();
    final tokens = File(
      'lib/app/theme/bil_flagship_tokens.dart',
    ).readAsStringSync();

    expect(source, contains('centerTitle: true'));
    expect(source, isNot(contains('FontWeight.w300')));
    expect(source, isNot(contains('FontWeight.w500')));
    // The approved page-heading exception is confined to AppBar titleLarge.
    final pageHeading = RegExp(
      r'titleTextStyle:\s*textTheme\.titleLarge\?\.copyWith\(\s*'
      r'color:\s*scheme\.onSurface,\s*fontWeight:\s*FontWeight\.w800,\s*\),',
    );
    expect(pageHeading.allMatches(source), hasLength(1));
    expect(
      source.replaceAll(pageHeading, ''),
      isNot(contains('FontWeight.w800')),
    );
    for (final theme in [
      BilFlagshipTheme.light(),
      BilFlagshipTheme.dark(),
      BilFlagshipTheme.light(isArabic: true),
      BilFlagshipTheme.dark(isArabic: true),
    ]) {
      final heading = theme.appBarTheme.titleTextStyle!;
      final localizedTitle = theme.textTheme.titleLarge!;
      expect(heading.fontWeight, FontWeight.w800);
      expect(heading.fontFamily, localizedTitle.fontFamily);
      expect(heading.fontSize, localizedTitle.fontSize);
      expect(heading.height, localizedTitle.height);
    }
    expect(source, isNot(contains('FontWeight.w900')));
    expect(tokens, contains('static const double radiusMd = 12'));
    expect(
      tokens,
      contains('static const Color canvasLight = BilPearlFinish.lightCanvas;'),
    );
  });
}
