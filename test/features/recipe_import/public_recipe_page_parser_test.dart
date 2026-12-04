import 'dart:convert';

import 'package:body_intelligence_log/features/recipe_import/services/public_recipe_page_parser.dart';
import 'package:flutter_test/flutter_test.dart';

String _ld(Object data) {
  final json = jsonEncode(data).replaceAll('<', r'\u003c');
  return '<script type="application/ld+json">$json</script>';
}

Map<String, Object?> _recipe(
  String name, [
  Map<String, Object?> fields = const {},
]) => {
  '@type': 'Recipe',
  'name': name,
  'recipeIngredient': ['1 cup rice'],
  'recipeInstructions': ['Cook the rice.'],
  ...fields,
};

const _microdata = '''
  <article itemscope itemtype="https://schema.org/Recipe">
    <div itemprop="author" itemscope itemtype="https://schema.org/Person">
      <span itemprop="name">Someone else</span>
    </div>
    <h2 itemprop="name">Rice &amp; lentils</h2>
    <meta itemprop="recipeYield" content="6 servings">
    <time itemprop="prepTime" datetime="PT10M">10 minutes</time>
    <ul>
      <li itemprop="recipeIngredient">1 cup
        <b>lentils</b></li>
      <li itemprop="recipeIngredient">salt to taste</li>
    </ul>
    <ol itemprop="recipeInstructions">
      <li>Step 1: Soak the lentils.</li>
      <li>2. Simmer with 250 ml water.<script>Do not retain.</script></li>
    </ol>
  </article>
''';

void main() {
  test('reads typed JSON-LD, preserves amounts and normalizes instructions', () {
    final structured = _ld(
      _recipe('Soup &amp; Rice', {
        '@type': ['Thing', 'https://schema.org/Recipe'],
        'recipeYield': 'Serves 4',
        'prepTime': 'PT15M',
        'cookTime': 'PT1H5M',
        'recipeIngredient': [
          '1 1/2 tbsp oil',
          '١/٢ كوب أرز',
          'salt to taste',
          '2 eggs',
        ],
        'recipeInstructions': [
          {
            '@type': 'HowToStep',
            'text':
                '<b>Step 1:</b> Mix the oil at 180°C.'
                '<script>Do not retain.</script>',
          },
          {
            '@type': 'HowToSection',
            'name': 'Serve',
            'itemListElement': [
              {
                '@type': 'HowToStep',
                'itemListElement': [
                  {'@type': 'HowToDirection', 'text': '2. Divide into bowls.'},
                ],
              },
            ],
          },
        ],
        'nutrition': {'calories': '800 kcal'},
        'image': 'https://example.invalid/recipe.jpg',
        'url': 'https://example.invalid/recipe',
      }),
    );
    final result = PublicRecipePageParser.parse(
      '<script>window.fakeRecipe = "Ordinary scripts are not recipes";</script>'
      '$structured',
    ).single;

    expect(result.name, 'Soup & Rice');
    expect(result.servings, 4);
    expect(result.prepMinutes, 15);
    expect(result.cookMinutes, 65);
    expect(
      result.ingredients.map((row) => (row.name, row.quantity, row.unit)),
      [
        ('oil', 1.5, 'tbsp'),
        ('أرز', .5, 'cup'),
        ('salt to taste', null, null),
        ('2 eggs', null, null),
      ],
    );
    expect(result.steps, ['Mix the oil at 180°C.', 'Divide into bowls.']);
  });

  test('reads lists, graphs and main entity, retaining unknown values', () {
    final results = PublicRecipePageParser.parse(
      _ld([
        {'@type': 'Recipe', 'name': 'Metadata alone'},
        {
          '@graph': [
            {
              '@type': 'WebPage',
              'MainEntity': _recipe('Unknown quantities', {
                '@type': 'schema:Recipe',
                '@id': '#recipe',
                'recipeYield': '4–6 servings',
                'prepTime': 'PT45S',
                'cookTime': 'about 10 minutes',
                'recipeIngredient': ['salt to taste'],
                'recipeInstructions':
                    '<ol><li>الخطوة ١: Fold.</li><li>۲. Rest.</li></ol>',
              }),
            },
            _recipe('Second recipe', {
              'recipeYield': [4.0, '4 portions'],
              'prepTime': 'PT0M',
              'cookTime': 'PT120S',
            }),
          ],
        },
      ]),
    );
    expect(results.map((candidate) => candidate.name), [
      'Unknown quantities',
      'Second recipe',
    ]);
    expect(results.first.servings, isNull);
    expect(results.first.prepMinutes, isNull);
    expect(results.first.cookMinutes, isNull);
    expect(results.first.ingredients.single.quantity, isNull);
    expect(results.first.steps, ['Fold.', 'Rest.']);
    expect(results.last.servings, 4);
    expect(results.last.prepMinutes, 0);
    expect(results.last.cookMinutes, 2);
  });

  test('falls back to scoped microdata after malformed JSON-LD', () {
    final candidate = PublicRecipePageParser.parse(
      '<script type="application/ld+json">{invalid}</script>$_microdata',
    ).single;
    expect(candidate.name, 'Rice & lentils');
    expect(candidate.servings, 6);
    expect(candidate.prepMinutes, 10);
    expect(candidate.cookMinutes, isNull);
    expect(candidate.ingredients.map((row) => row.name), [
      'lentils',
      'salt to taste',
    ]);
    expect(candidate.steps, ['Soak the lentils.', 'Simmer with 250 ml water.']);
  });

  test(
    'reads nested microdata instructions and suppresses restricted steps',
    () {
      final candidate = PublicRecipePageParser.parse('''
      <article itemscope itemtype="https://schema.org/Recipe">
        <h1 itemprop="name">Soup</h1>
        <li itemprop="recipeIngredient">1 cup lentils</li>
        <div itemprop="recipeInstructions" itemscope itemtype="https://schema.org/HowToSection">
          <div itemprop="itemListElement" itemscope itemtype="https://schema.org/HowToStep">
            <span itemprop="text">Step 1: Stir.</span>
          </div>
          <div itemprop="itemListElement" itemscope itemtype="https://schema.org/HowToStep">
            <meta itemprop="isAccessibleForFree" content="false">
            <span itemprop="text">Reserved instructions.</span>
          </div>
          <div itemprop="itemListElement" itemscope itemtype="https://schema.org/HowToStep">
            <span itemprop="text">3. Simmer.</span>
          </div>
        </div>
      </article>
    ''').single;
      expect(candidate.steps, ['Stir.', 'Simmer.']);
    },
  );

  test('rejects explicitly restricted pages without falling back', () {
    final structuredPage = _ld({
      '@graph': [
        {
          '@type': 'WebPage',
          'isAccessibleForFree': {'@value': 'false'},
          'mainEntity': _recipe('Summary only', {'@id': '#recipe'}),
        },
        _recipe('Repeated recipe', {'@id': '#recipe'}),
      ],
    });
    expect(PublicRecipePageParser.parse('$structuredPage$_microdata'), isEmpty);
    expect(
      PublicRecipePageParser.parse(
        '<head><meta name="requiresSubscription" content="true"></head>'
        '$_microdata',
      ),
      isEmpty,
    );
    final repeatedOutsideScope = _ld(_recipe('Repeated outside the scope'));
    expect(
      PublicRecipePageParser.parse(
        '<main itemscope itemtype="https://schema.org/WebPage">'
        '<meta itemprop="isAccessibleForFree" content="false">'
        '$_microdata</main>$repeatedOutsideScope',
      ),
      isEmpty,
    );
  });

  test('skips a restricted recipe or restricted duplicate on a mixed page', () {
    final results = PublicRecipePageParser.parse(
      _ld([
        _recipe('Restricted', {'@id': '#hidden', 'requiresSubscription': true}),
        _recipe('Duplicate of restricted', {'@id': '#hidden'}),
        _recipe('Public', {
          'recipeYield': {'value': 2, 'unitText': 'loaves'},
          'recipeInstructions': [
            '1. Stir.',
            {
              '@type': 'HowToStep',
              'isAccessibleForFree': false,
              'text': 'Hidden.',
            },
          ],
        }),
      ]),
    );
    expect(results.map((candidate) => candidate.name), ['Public']);
    expect(results.single.servings, isNull);
    expect(results.single.steps, ['Stir.']);
  });

  test('bounds document, nested records and ingredient counts', () {
    expect(PublicRecipePageParser.parse('x' * (1024 * 1024 + 1)), isEmpty);
    Object deep = _recipe('Too deep');
    for (var level = 0; level < 40; level++) {
      deep = [deep];
    }
    final results = PublicRecipePageParser.parse(
      _ld(deep) +
          _ld([
            _recipe('Too many ingredients', {
              'recipeIngredient': List.filled(101, '1 cup rice'),
            }),
            _recipe('Usable'),
          ]),
    );
    expect(results.map((candidate) => candidate.name), ['Usable']);
  });
}
