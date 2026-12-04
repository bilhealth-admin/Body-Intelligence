import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void>? _fontLoad;

/// Replaces Flutter test's block-shaped Ahem glyphs with the real Android
/// system typeface distributed inside the active Flutter SDK. The font is
/// loaded only for visual evidence; production still uses each platform's
/// native system family.
Future<void> loadVisualEvidenceFont() {
  return _fontLoad ??= _loadRobotoIntoTestFamily();
}

Future<void> loadVisualEvidenceFontWhenCapturing(String environmentKey) {
  // The code-only release suite still exercises these review fixtures. Load
  // a deterministic local face for those assertions too; the environment key
  // only controls PNG capture, not whether text should use Flutter's Ahem
  // placeholder font.
  return loadVisualEvidenceFont();
}

Future<void> _loadRobotoIntoTestFamily() async {
  var cursor = File(Platform.resolvedExecutable).parent;
  File? font;
  while (true) {
    final candidate = File(
      '${cursor.path}${Platform.pathSeparator}bin${Platform.pathSeparator}'
      'cache${Platform.pathSeparator}artifacts${Platform.pathSeparator}'
      'material_fonts${Platform.pathSeparator}Roboto-Regular.ttf',
    );
    if (candidate.existsSync()) {
      font = candidate;
      break;
    }
    final parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }
  // Match the SDK's actual case-sensitive filenames. Windows accepted the old
  // lowercase spellings, but Linux silently fell back to Montserrat Bold and
  // omitted Material icons. Never replace the reference typeface to pass CI.
  if (font == null || !font.existsSync()) {
    throw StateError(
      'SDK Roboto-Regular.ttf is missing; run flutter precache --universal. '
      'Visual evidence must not substitute a different font.',
    );
  }
  Future<ByteData> bytes(File source) =>
      source.readAsBytes().then((value) => ByteData.sublistView(value));
  final fontDirectory = font.parent;
  final flutterRoot = fontDirectory.parent.parent.parent.parent;
  final colorEmoji = File(
    '${flutterRoot.path}${Platform.pathSeparator}engine'
    '${Platform.pathSeparator}src${Platform.pathSeparator}flutter'
    '${Platform.pathSeparator}txt${Platform.pathSeparator}third_party'
    '${Platform.pathSeparator}fonts${Platform.pathSeparator}NotoColorEmoji.ttf',
  );
  final projectArabicRegular = File(
    '${Directory.current.path}${Platform.pathSeparator}assets'
    '${Platform.pathSeparator}fonts${Platform.pathSeparator}'
    'NotoNaskhArabic-Regular.ttf',
  );
  final projectArabicBold = File(
    '${Directory.current.path}${Platform.pathSeparator}assets'
    '${Platform.pathSeparator}fonts${Platform.pathSeparator}'
    'NotoNaskhArabic-Bold.ttf',
  );
  final robotoRegular = font;
  final robotoMedium = File('${fontDirectory.path}/Roboto-Medium.ttf');
  final robotoBold = File('${fontDirectory.path}/Roboto-Bold.ttf');
  FontLoader platformFace(String family) {
    final loader = FontLoader(family)..addFont(bytes(robotoRegular));
    if (robotoMedium.existsSync()) loader.addFont(bytes(robotoMedium));
    if (robotoBold.existsSync()) loader.addFont(bytes(robotoBold));
    return loader
      ..addFont(bytes(projectArabicRegular))
      ..addFont(bytes(projectArabicBold));
  }

  // The hosted test engine lacks the native Cupertino faces. More uses
  // Cupertino typography directly, outside the Material text-theme override.
  final platformLoaders = [
    for (final family in const [
      'RobotoEvidence',
      'Ahem',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
    ])
      platformFace(family),
  ];
  final materialIcons = File('${fontDirectory.path}/MaterialIcons-Regular.otf');
  final icons = FontLoader('MaterialIcons');
  if (materialIcons.existsSync()) icons.addFont(bytes(materialIcons));
  // Platform-aware production glyphs need their real font too; without this,
  // an iOS-themed golden can silently capture fallback/tofu instead of icons.
  final cupertinoIcons = FontLoader('packages/cupertino_icons/CupertinoIcons')
    ..addFont(
      rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
    );
  final arabic = FontLoader('NotoArabicEvidence')
    ..addFont(bytes(projectArabicRegular))
    ..addFont(bytes(projectArabicBold));
  final productionArabic = FontLoader('BILArabic')
    ..addFont(bytes(projectArabicRegular))
    ..addFont(bytes(projectArabicBold));
  // Widget-test screenshots run without iOS/Android system emoji fonts. Load
  // the Flutter SDK's Noto color font under the native family names used by
  // production so screenshots show the real Unicode glyphs rather than tofu.
  final colorEmojiLoaders = colorEmoji.existsSync()
      ? <FontLoader>[
          for (final family in const [
            'Apple Color Emoji',
            'Noto Color Emoji',
            'Segoe UI Emoji',
          ])
            FontLoader(family)..addFont(bytes(colorEmoji)),
        ]
      : const <FontLoader>[];
  final bilDisplay = FontLoader('BILDisplay')
    ..addFont(
      bytes(
        File(
          '${Directory.current.path}${Platform.pathSeparator}assets'
          '${Platform.pathSeparator}fonts${Platform.pathSeparator}'
          'Montserrat-Bold.ttf',
        ),
      ),
    );
  await Future.wait([
    for (final platformLoader in platformLoaders) platformLoader.load(),
    arabic.load(),
    productionArabic.load(),
    bilDisplay.load(),
    if (materialIcons.existsSync()) icons.load(),
    cupertinoIcons.load(),
    for (final emojiLoader in colorEmojiLoaders) emojiLoader.load(),
  ]);
}

Future<void> settleVisualAssetImages(WidgetTester tester) async {
  final pending = <(ImageProvider<Object>, Element)>[];
  final queued = <ImageProvider<Object>>{};

  void queue(ImageProvider<Object>? provider, Finder finder) {
    if (provider == null || !queued.add(provider)) return;
    final elements = finder.evaluate();
    if (elements.isEmpty) return;
    pending.add((provider, elements.first));
  }

  for (final imageWidget in tester.widgetList<Image>(find.byType(Image))) {
    queue(imageWidget.image, find.byWidget(imageWidget));
  }
  // Ink.image and background artwork render through DecorationImage rather
  // than an Image widget. If those assets are already in the global image
  // cache a full suite sees the photo, while an isolated golden can otherwise
  // capture only the gradient that sits above it. Resolve both production
  // paths explicitly so evidence never depends on test order or cache state.
  for (final ink in tester.widgetList<Ink>(find.byType(Ink))) {
    final decoration = ink.decoration;
    queue(
      decoration is BoxDecoration ? decoration.image?.image : null,
      find.byWidget(ink),
    );
  }
  for (final box in tester.widgetList<DecoratedBox>(
    find.byType(DecoratedBox),
  )) {
    final decoration = box.decoration;
    queue(
      decoration is BoxDecoration ? decoration.image?.image : null,
      find.byWidget(box),
    );
  }

  for (final entry in pending) {
    final provider = entry.$1;
    final isLocalAsset =
        provider is AssetImage ||
        (provider is ResizeImage && provider.imageProvider is AssetImage);
    if (!isLocalAsset) continue;

    var completed = false;
    Object? decodeError;
    final stream = provider.resolve(createLocalImageConfiguration(entry.$2));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, _) => completed = true,
      onError: (Object error, StackTrace? stackTrace) {
        decodeError = error;
        completed = true;
      },
    );
    stream.addListener(listener);
    try {
      // Large production artwork is decoded on an engine worker. Alternate a
      // small amount of real wall-clock time with a widget frame; waiting for
      // the stream wholly inside runAsync deadlocks because image delivery
      // itself requires the test binding to pump.
      for (var frame = 0; frame < 200 && !completed; frame++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
    } finally {
      stream.removeListener(listener);
    }
    if (decodeError != null) {
      throw StateError('Visual evidence asset failed to decode: $decodeError');
    }
    if (!completed) {
      throw StateError('Visual evidence asset decode timed out.');
    }
    await tester.pump();
  }
  await tester.pump();
}

Widget visualEvidenceTextSurface(
  Widget? child, {
  String fontFamily = 'RobotoEvidence',
}) {
  return DefaultTextStyle.merge(
    style: TextStyle(fontFamily: fontFamily),
    child: child ?? const SizedBox.shrink(),
  );
}

ThemeData visualEvidenceTheme(
  ThemeData theme, {
  String fontFamily = 'RobotoEvidence',
}) {
  TextStyle? face(TextStyle? style) => style?.copyWith(fontFamily: fontFamily);
  final snackBarContentStyle =
      (theme.snackBarTheme.contentTextStyle ??
              theme.textTheme.bodyMedium ??
              const TextStyle())
          .copyWith(
            fontFamily: fontFamily,
            color:
                theme.snackBarTheme.contentTextStyle?.color ??
                theme.colorScheme.onInverseSurface,
          );
  ButtonStyle? buttonFace(ButtonStyle? style) {
    if (style == null) return null;
    final inherited = style.textStyle;
    return style.copyWith(
      textStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
        return face(inherited?.resolve(states));
      }),
    );
  }

  final cupertino = MaterialBasedCupertinoThemeData(materialTheme: theme);
  // More reads this native text role directly. The host's synthetic
  // Cupertino alias can otherwise select a Latin-only face for Arabic.
  return theme.copyWith(
    cupertinoOverrideTheme: fontFamily == 'NotoArabicEvidence'
        ? (theme.cupertinoOverrideTheme ?? const NoDefaultCupertinoThemeData())
              .copyWith(
                textTheme: cupertino.textTheme.copyWith(
                  textStyle: face(cupertino.textTheme.textStyle),
                ),
              )
        : null,
    textTheme: theme.textTheme.apply(fontFamily: fontFamily),
    primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: fontFamily),
    appBarTheme: theme.appBarTheme.copyWith(
      titleTextStyle: face(theme.appBarTheme.titleTextStyle),
      toolbarTextStyle: face(theme.appBarTheme.toolbarTextStyle),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: buttonFace(theme.filledButtonTheme.style),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: buttonFace(theme.elevatedButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: buttonFace(theme.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: buttonFace(theme.textButtonTheme.style),
    ),
    snackBarTheme: theme.snackBarTheme.copyWith(
      contentTextStyle: snackBarContentStyle,
      actionTextColor:
          theme.snackBarTheme.actionTextColor ??
          theme.colorScheme.inversePrimary,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: buttonFace(theme.segmentedButtonTheme.style),
    ),
    chipTheme: theme.chipTheme.copyWith(
      labelStyle: face(theme.chipTheme.labelStyle),
      secondaryLabelStyle: face(theme.chipTheme.secondaryLabelStyle),
    ),
    listTileTheme: theme.listTileTheme.copyWith(
      titleTextStyle: face(theme.listTileTheme.titleTextStyle),
      subtitleTextStyle: face(theme.listTileTheme.subtitleTextStyle),
      leadingAndTrailingTextStyle: face(
        theme.listTileTheme.leadingAndTrailingTextStyle,
      ),
    ),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      labelStyle: face(theme.inputDecorationTheme.labelStyle),
      floatingLabelStyle: face(theme.inputDecorationTheme.floatingLabelStyle),
      helperStyle: face(theme.inputDecorationTheme.helperStyle),
      hintStyle: face(theme.inputDecorationTheme.hintStyle),
      errorStyle: face(theme.inputDecorationTheme.errorStyle),
      counterStyle: face(theme.inputDecorationTheme.counterStyle),
      prefixStyle: face(theme.inputDecorationTheme.prefixStyle),
      suffixStyle: face(theme.inputDecorationTheme.suffixStyle),
    ),
    tabBarTheme: theme.tabBarTheme.copyWith(
      labelStyle: face(theme.tabBarTheme.labelStyle),
      unselectedLabelStyle: face(theme.tabBarTheme.unselectedLabelStyle),
    ),
  );
}
