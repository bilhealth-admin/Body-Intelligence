import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'trusted_recipe_parser.dart';

final class PublicRecipeCandidate {
  PublicRecipeCandidate({
    required this.name,
    required this.servings,
    required this.prepMinutes,
    required this.cookMinutes,
    required List<PastedRecipeIngredient> ingredients,
    required List<String> steps,
  }) : ingredients = List.unmodifiable(ingredients),
       steps = List.unmodifiable(steps);

  final String name;
  final int? servings;
  final int? prepMinutes;
  final int? cookMinutes;
  final List<PastedRecipeIngredient> ingredients;
  final List<String> steps;
}

/// Reads recipe markup from supplied HTML without rendering or network access.
abstract final class PublicRecipePageParser {
  static const _htmlLimit = 1024 * 1024;
  static const _scriptLimit = 256 * 1024;
  static const _scriptCountLimit = 24;
  static const _elementLimit = 16000;
  static const _recordLimit = 4096;
  static const _depthLimit = 32;
  static const _candidateLimit = 12;
  static const _fieldLimit = 24000;
  static const _lineLimit = 1000;
  static const _stepLimit = 100;
  static const _restrictedFields = {
    'isAccessibleForFree',
    'requiresSubscription',
  };
  static const _recipeFields = {
    'name',
    'recipeYield',
    'prepTime',
    'cookTime',
    'recipeIngredient',
    'recipeInstructions',
    ..._restrictedFields,
  };
  static const _inertTags = {
    'script',
    'style',
    'template',
    'noscript',
    'iframe',
    'svg',
  };
  static final _space = RegExp(r'\s+');
  static final _linePrefix = RegExp(
    r'^\s*(?:(?:step|الخطوة|خطوة)\s+[0-9٠-٩۰-۹]+\s*[:.)\-–—]\s*|[0-9٠-٩۰-۹]+\s*[:.)]\s+)',
    caseSensitive: false,
    unicode: true,
  );

  static List<PublicRecipeCandidate> parse(String html) {
    if (html.isEmpty || html.length > _htmlLimit) return const [];
    final document = html_parser.parse(html);
    final elements = <dom.Element>[];
    final records = <(Map<String, Object?>, bool)>[];
    var scriptCount = 0;
    var pageScopeCount = 0;
    for (final element in _elements(document)) {
      if (elements.length == _elementLimit) return const [];
      elements.add(element);
      if (element.localName == 'meta' && element.parentNode == document.head) {
        final field =
            element.attributes['name'] ?? element.attributes['itemprop'];
        if (field != null &&
            _restricted({field: element.attributes['content']})) {
          return const [];
        }
      }
      if (_isMicrodataType(element, 'WebPage') &&
          (++pageScopeCount > _scriptCountLimit ||
              _restricted(_microdataFields(element, _restrictedFields)))) {
        return const [];
      }
      if (element.localName != 'script' ||
          element.attributes['type']?.split(';').first.trim().toLowerCase() !=
              'application/ld+json') {
        continue;
      }
      if (++scriptCount > _scriptCountLimit) return const [];
      final source = element.text;
      if (source.length > _scriptLimit || !_withinJsonDepth(source)) continue;
      try {
        for (final record in _records(jsonDecode(source))) {
          if (records.length == _recordLimit) return const [];
          records.add(record);
        }
      } on FormatException {
        // Another JSON-LD record or the microdata may still be usable.
      }
    }

    final deniedIds = <String>{};
    var hasRestrictedRecipe = false;
    for (final (fields, inheritedRestriction) in records) {
      if (!inheritedRestriction && !_restricted(fields)) continue;
      if (_isSchemaType(fields['@type'], 'WebPage') ||
          (!_isSchemaType(fields['@type'], 'Recipe') &&
              (fields.containsKey('mainEntity') ||
                  fields.containsKey('MainEntity')))) {
        return const [];
      }
      if (_isSchemaType(fields['@type'], 'Recipe')) {
        hasRestrictedRecipe = true;
        final id = fields['@id'];
        if (id is String) deniedIds.add(id);
      }
    }

    final candidates = <PublicRecipeCandidate>[];
    final recipeIds = <String>{};
    for (final (fields, inheritedRestriction) in records) {
      if (!_isSchemaType(fields['@type'], 'Recipe') ||
          inheritedRestriction ||
          _restricted(fields) ||
          deniedIds.contains(fields['@id'])) {
        continue;
      }
      final candidate = _fromFields(fields);
      if (candidate == null) continue;
      final id = fields['@id'];
      if (id is String && !recipeIds.add(id)) continue;
      candidates.add(candidate);
      if (candidates.length == _candidateLimit) break;
    }
    if (candidates.isNotEmpty || hasRestrictedRecipe) {
      return List.unmodifiable(candidates);
    }

    var microdataCount = 0;
    for (final element in elements) {
      if (!_isMicrodataType(element, 'Recipe')) continue;
      if (++microdataCount > _scriptCountLimit) break;
      if (_hasRestrictedScope(element)) continue;
      final fields = _microdataFields(element, _recipeFields);
      final candidate = _fromFields({
        for (final field in ['name', 'recipeYield', 'prepTime', 'cookTime'])
          field: fields[field]?.first,
        'recipeIngredient': fields['recipeIngredient'],
        'recipeInstructions': fields['recipeInstructions'],
      }, plainText: true);
      if (candidate == null) continue;
      candidates.add(candidate);
      if (candidates.length == _candidateLimit) break;
    }
    return List.unmodifiable(candidates);
  }

  static Iterable<(Map<String, Object?>, bool)> _records(
    Object? value, [
    bool inheritedRestriction = false,
  ]) sync* {
    if (value is List) {
      for (final item in value) {
        yield* _records(item, inheritedRestriction);
      }
    } else if (value is Map<String, Object?>) {
      yield (value, inheritedRestriction);
      final restricted = inheritedRestriction || _restricted(value);
      yield* _records(value['@graph'], restricted);
      yield* _records(value['mainEntity'], restricted);
      yield* _records(value['MainEntity'], restricted);
    }
  }

  static bool _isSchemaType(Object? value, String type) {
    if (value is List) return value.any((item) => _isSchemaType(item, type));
    return value == type ||
        value == 'schema:$type' ||
        value == 'https://schema.org/$type' ||
        value == 'http://schema.org/$type';
  }

  static bool _restricted(Map<String, Object?> fields) =>
      _isFlag(fields['isAccessibleForFree'], false) ||
      _isFlag(fields['requiresSubscription'], true);

  static bool _isFlag(Object? value, bool expected) {
    if (value is Map) return _isFlag(value['@value'], expected);
    if (value is List) return value.any((item) => _isFlag(item, expected));
    return value == expected ||
        value is String && value.trim().toLowerCase() == '$expected';
  }

  static bool _withinJsonDepth(String source) {
    var depth = 0;
    var quoted = false;
    var escaped = false;
    for (final code in source.codeUnits) {
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (code == 92) {
          escaped = true;
        } else if (code == 34) {
          quoted = false;
        }
      } else if (code == 34) {
        quoted = true;
      } else if (code == 123 || code == 91) {
        if (++depth > _depthLimit) return false;
      } else if (code == 125 || code == 93) {
        if (--depth < 0) return false;
      }
    }
    return !quoted && depth == 0;
  }

  static Iterable<dom.Element> _elements(dom.Node node, [int depth = 0]) sync* {
    if (depth >= _depthLimit) return;
    for (final child in node.children) {
      if (child.attributes.containsKey('hidden')) continue;
      yield child;
      if (!_inertTags.contains(child.localName)) {
        yield* _elements(child, depth + 1);
      }
    }
  }

  static bool _isMicrodataType(dom.Element element, String type) =>
      element.attributes.containsKey('itemscope') &&
      _isSchemaType(element.attributes['itemtype']?.split(_space), type);

  static bool _hasRestrictedScope(dom.Element element) {
    for (dom.Node? node = element; node != null; node = node.parentNode) {
      if (node is dom.Element && node.attributes.containsKey('itemscope')) {
        if (_restricted(_microdataFields(node, _restrictedFields))) return true;
      }
    }
    return false;
  }

  static Map<String, List<String>> _microdataFields(
    dom.Element scope,
    Set<String> accepted, [
    int scopeDepth = 0,
  ]) {
    final values = <String, List<String>>{};
    void visit(dom.Element node, int depth) {
      if (depth >= _depthLimit ||
          _inertTags.contains(node.localName) ||
          node.attributes.containsKey('hidden')) {
        return;
      }
      final properties = node.attributes['itemprop']?.split(_space) ?? const [];
      final nestedScope = node.attributes.containsKey('itemscope');
      for (final property in properties) {
        if (!accepted.contains(property)) continue;
        if (nestedScope) {
          if (property != 'recipeInstructions' &&
              property != 'itemListElement') {
            continue;
          }
          if (_restricted(
            _microdataFields(node, _restrictedFields, depth + 1),
          )) {
            continue;
          }
          final sections = _microdataFields(node, const {
            'text',
            'itemListElement',
          }, depth + 1);
          for (final lines in sections.values) {
            values.putIfAbsent(property, () => []).addAll(lines);
          }
        } else {
          final value =
              node.attributes['content'] ??
              node.attributes['datetime'] ??
              _nodeText(node);
          if (value.length <= _fieldLimit) {
            values.putIfAbsent(property, () => []).add(value);
          }
        }
      }
      if (!nestedScope) {
        for (final child in node.children) {
          visit(child, depth + 1);
        }
      }
    }

    for (final child in scope.children) {
      visit(child, scopeDepth);
    }
    return values;
  }

  static PublicRecipeCandidate? _fromFields(
    Map<String, Object?> fields, {
    bool plainText = false,
  }) {
    final rawName = _string(fields['name']);
    if (rawName == null || rawName.length > _fieldLimit) return null;
    final name = _singleLine(plainText ? rawName : _text(rawName));
    if (name.isEmpty || name.length > 120) return null;

    final ingredientLines = <String>[];
    final rawIngredients = fields['recipeIngredient'];
    for (final ingredient
        in rawIngredients is List ? rawIngredients : [rawIngredients]) {
      final text = _string(ingredient);
      if (text == null) continue;
      for (final line in _lines(text, plainText: plainText)) {
        if (line.length > _lineLimit ||
            ingredientLines.length == TrustedRecipeParser.ingredientLimit) {
          return null;
        }
        ingredientLines.add(line);
      }
    }
    final ingredients = TrustedRecipeParser.pasteIngredientLines(
      ingredientLines.join('\n'),
      availableRows: TrustedRecipeParser.ingredientLimit,
    );
    if (ingredients.isEmpty) return null;

    final steps = <String>[];
    for (final text in _stepText(fields['recipeInstructions'])) {
      for (final line in _lines(text, plainText: plainText)) {
        final step = line.replaceFirst(_linePrefix, '').trim();
        if (step.isEmpty) continue;
        if (steps.length == _stepLimit || step.length > _lineLimit) return null;
        steps.add(step);
      }
    }
    if (steps.isEmpty) return null;

    return PublicRecipeCandidate(
      name: name,
      servings: _servings(fields['recipeYield']),
      prepMinutes: _minutes(fields['prepTime'], 1440),
      cookMinutes: _minutes(fields['cookTime'], 2880),
      ingredients: ingredients,
      steps: steps,
    );
  }

  static Iterable<String> _stepText(Object? value) sync* {
    final text = _string(value);
    if (text != null) {
      yield text;
    } else if (value is List) {
      for (final item in value) {
        yield* _stepText(item);
      }
    } else if (value is Map<String, Object?> && !_restricted(value)) {
      final children =
          value['itemListElement'] ?? value['@list'] ?? value['item'];
      if (_isSchemaType(value['@type'], 'HowToSection') ||
          value['text'] == null) {
        yield* _stepText(children);
      } else {
        yield* _stepText(value['text']);
      }
    }
  }

  static String? _string(Object? value) => switch (value) {
    final String text => text,
    {'@value': final String text}
        when !_restricted(value as Map<String, Object?>) =>
      text,
    _ => null,
  };

  static int? _servings(Object? value) {
    if (value is List) {
      final values = value.map(_servings).whereType<int>().toSet();
      return values.length == 1 ? values.single : null;
    }
    if (value is Map<String, Object?>) {
      final unit = _string(value['unitText']);
      if (unit != null && !_servingUnits.hasMatch(unit.trim())) return null;
      return _servings(value['@value'] ?? value['value']);
    }
    if (value is num && value >= 1 && value <= 100) {
      return value == value.toInt() ? value.toInt() : null;
    }
    if (value is! String || value.length > 120) return null;
    final normalized = value.replaceAllMapped(_arabicDigit, (match) {
      final code = match[0]!.codeUnitAt(0);
      return (code - (code >= 0x6f0 ? 0x6f0 : 0x660)).toString();
    });
    final match = _servingCount.firstMatch(_singleLine(normalized));
    final count = int.tryParse(match?[1] ?? '');
    return count != null && count >= 1 && count <= 100 ? count : null;
  }

  static final _arabicDigit = RegExp(r'[٠-٩۰-۹]');
  static final _servingUnits = RegExp(
    r'^(?:servings?|portions?|people|حصص|حصة|أشخاص)$',
    caseSensitive: false,
  );
  static final _servingCount = RegExp(
    r'^(?:(?:serves|يكفي)\s+)?(\d{1,3})(?:\s+(?:servings?|portions?|people|حصص|حصة|أشخاص))?$',
    caseSensitive: false,
  );

  static int? _minutes(Object? value, int maxMinutes) {
    final text = _string(value)?.trim();
    if (text == null || text.length > 64) return null;
    final match = _duration.firstMatch(text);
    if (match == null ||
        [
          match[1],
          match[2],
          match[3],
          match[4],
        ].every((part) => part == null)) {
      return null;
    }
    final days = int.parse(match[1] ?? '0');
    final hours = int.parse(match[2] ?? '0');
    final minutes = int.parse(match[3] ?? '0');
    final seconds = int.parse(match[4] ?? '0');
    final total = days * 1440 + hours * 60 + minutes + seconds ~/ 60;
    return seconds % 60 == 0 && total <= maxMinutes ? total : null;
  }

  static final _duration = RegExp(
    r'^P(?:(\d{1,4})D)?(?:T(?=\d)(?:(\d{1,4})H)?(?:(\d{1,4})M)?(?:(\d{1,4})S)?)?$',
    caseSensitive: false,
  );

  static Iterable<String> _lines(
    String value, {
    required bool plainText,
  }) sync* {
    if (value.length > _fieldLimit) return;
    for (final line in const LineSplitter().convert(
      plainText ? value : _text(value),
    )) {
      final text = _singleLine(line);
      if (text.isNotEmpty) yield text;
    }
  }

  static String _singleLine(String value) =>
      value.replaceAll('\u00a0', ' ').replaceAll(_space, ' ').trim();

  static String _text(String value) {
    if (!value.contains('<') && !value.contains('&')) return value;
    return _nodeText(
      html_parser.parseFragment(value),
      collapseTextWhitespace: value.contains('<'),
    );
  }

  static String _nodeText(dom.Node root, {bool collapseTextWhitespace = true}) {
    final buffer = StringBuffer();
    void visit(dom.Node node, int depth) {
      if (depth >= _depthLimit || buffer.length > _fieldLimit) return;
      if (node is dom.Text) {
        final text = node.data;
        buffer.write(
          collapseTextWhitespace ? text.replaceAll(_space, ' ') : text,
        );
        return;
      }
      final tag = node is dom.Element ? node.localName : null;
      if (_inertTags.contains(tag) ||
          node is dom.Element && node.attributes.containsKey('hidden')) {
        return;
      }
      if (tag == 'br' || tag == 'li' || tag == 'p') buffer.writeln();
      for (final child in node.nodes) {
        visit(child, depth + 1);
      }
      if (tag == 'li' || tag == 'p') buffer.writeln();
    }

    visit(root, 0);
    return buffer.toString();
  }
}
