import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

String? indicEvidenceFamily(String language) => switch (language) {
  'hi' => 'BILTestNotoDevanagari',
  'bn' => 'BILTestNotoBengali',
  _ => null,
};

final _loads = <String, Future<void>>{};

// Test-only faces. Production deliberately retains the native OS fallback.
Future<void> loadIndicEvidenceFont(
  String language, {
  required Iterable<String> displayedText,
}) async {
  final family = indicEvidenceFamily(language);
  if (family == null) throw ArgumentError.value(language);
  final script = language == 'hi' ? 'Devanagari' : 'Bengali';
  final files = <Uint8List>[];
  for (final weight in ['Regular', 'Medium']) {
    final bytes = await File(
      'test/visual_closure/fonts/NotoSans$script-$weight.ttf',
    ).readAsBytes();
    final data = ByteData.sublistView(bytes);
    final missing = <int>{
      for (final text in displayedText)
        for (final point in text.runes)
          if (!_isShapingControl(point) && !_hasGlyph(data, point)) point,
    };
    if (missing.isNotEmpty) {
      throw StateError(
        'Pinned $script $weight lacks displayed glyphs: '
        '${missing.map((point) => point.toRadixString(16)).join(',')}',
      );
    }
    files.add(bytes);
  }
  await (_loads[family] ??= () async {
    final loader = FontLoader(family);
    for (final bytes in files) {
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }());
}

bool _isShapingControl(int point) =>
    point == 0x200c || point == 0x200d || point == 0x2068 || point == 0x2069;

// Verify the actual localized strings against the pinned font's Unicode cmap,
// rather than accepting a font that silently renders a missing-glyph box.
bool _hasGlyph(ByteData data, int point) {
  final tables = data.getUint16(4);
  int? cmap;
  for (var index = 0; index < tables; index++) {
    final at = 12 + 16 * index;
    if (data.getUint32(at) == 0x636d6170) cmap = data.getUint32(at + 8);
  }
  if (cmap == null) return false;
  final count = data.getUint16(cmap + 2);
  for (var index = 0; index < count; index++) {
    final record = cmap + 4 + index * 8;
    final platform = data.getUint16(record);
    final encoding = data.getUint16(record + 2);
    if (platform != 0 &&
        !(platform == 3 && (encoding == 1 || encoding == 10))) {
      continue;
    }
    final table = cmap + data.getUint32(record + 4);
    final format = data.getUint16(table);
    if (format == 4 && point <= 0xffff) {
      final segments = data.getUint16(table + 6) ~/ 2;
      final ends = table + 14;
      final starts = ends + 2 * segments + 2;
      final deltas = starts + 2 * segments;
      final ranges = deltas + 2 * segments;
      for (var segment = 0; segment < segments; segment++) {
        final end = data.getUint16(ends + 2 * segment);
        final start = data.getUint16(starts + 2 * segment);
        if (point < start || point > end) continue;
        final delta = data.getInt16(deltas + 2 * segment);
        final rangeAt = ranges + 2 * segment;
        final range = data.getUint16(rangeAt);
        if (range == 0) {
          if (((point + delta) & 0xffff) != 0) return true;
        } else {
          final glyph = data.getUint16(rangeAt + range + 2 * (point - start));
          if (glyph != 0 && ((glyph + delta) & 0xffff) != 0) return true;
        }
      }
    } else if (format == 12) {
      final groups = data.getUint32(table + 12);
      for (var group = 0; group < groups; group++) {
        final at = table + 16 + 12 * group;
        final first = data.getUint32(at);
        final last = data.getUint32(at + 4);
        if (point >= first && point <= last) {
          if (data.getUint32(at + 8) + point - first != 0) return true;
        }
      }
    }
  }
  return false;
}
