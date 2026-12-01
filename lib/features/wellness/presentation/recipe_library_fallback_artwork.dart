part of 'recipe_library_page.dart';

class _RecipeFallbackArtwork extends StatelessWidget {
  const _RecipeFallbackArtwork({required this.recipe});

  final RecipeCatalogSummary recipe;

  @override
  Widget build(BuildContext context) {
    const palettes = <(Color, Color, Color)>[
      (Color(0xff173f38), Color(0xff4f9a78), Color(0xffd7f2df)),
      (Color(0xff57311f), Color(0xffc77845), Color(0xffffe2bf)),
      (Color(0xff253a67), Color(0xff6c8cc9), Color(0xffdce8ff)),
      (Color(0xff5b294b), Color(0xffb46891), Color(0xffffdfef)),
      (Color(0xff38421b), Color(0xff8ca14c), Color(0xffedf3bf)),
    ];
    final seed = recipe.id.codeUnits.fold<int>(0, (a, b) => a + b);
    final palette = palettes[seed % palettes.length];
    final icon = recipe.mealTypes.contains('breakfast')
        ? Icons.wb_sunny_outlined
        : recipe.mealTypes.contains('dinner')
        ? Icons.nights_stay_outlined
        : Icons.soup_kitchen_outlined;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [palette.$1, palette.$2],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            PositionedDirectional(
              top: -34,
              end: -18,
              child: Container(
                width: 116,
                height: 116,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.$3.withValues(alpha: .16),
                  border: Border.all(color: palette.$3.withValues(alpha: .24)),
                ),
              ),
            ),
            PositionedDirectional(
              bottom: -52,
              start: -34,
              child: Container(
                width: 138,
                height: 138,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.$3.withValues(alpha: .1),
                ),
              ),
            ),
            Center(
              child: Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.$3.withValues(alpha: .92),
                  border: Border.all(color: Colors.white.withValues(alpha: .5)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x30000000),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: BilNavigationFeedback(
                  child: Icon(icon, color: palette.$1, size: 29),
                ),
              ),
            ),
            PositionedDirectional(
              end: 12,
              bottom: 10,
              child: Text(
                'BIL',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .42),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.4,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
