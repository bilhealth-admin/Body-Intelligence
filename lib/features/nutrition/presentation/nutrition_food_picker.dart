import 'dart:async';

import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'food_translation_attribution.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/database/app_database.dart';
import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../foods/providers/food_provider.dart';
import '../services/food_runtime_search_authority.dart';
import '../services/food_presentation_localizer.dart';
import '../services/nutrition_picker_search_models.dart';
import 'nutrition_copy.dart';

Future<Food?> selectNutritionFood(
  BuildContext context, {
  String initialQuery = '',
}) => showDialog<Food>(
  context: context,
  builder: (_) => NutritionFoodPicker(initialQuery: initialQuery),
);

/// The same authority used by Food Log; no separate approximate recipe catalog.
class NutritionFoodPicker extends ConsumerStatefulWidget {
  const NutritionFoodPicker({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  ConsumerState<NutritionFoodPicker> createState() =>
      _NutritionFoodPickerState();
}

class _NutritionFoodPickerState extends ConsumerState<NutritionFoodPicker> {
  late final _query = TextEditingController(text: widget.initialQuery);
  FoodRuntimeSearchAuthority? _authority;
  Stream<List<NutritionPickerSearchRow>>? _results;
  List<NutritionPickerSearchRow>? _receivedRows;
  String? _selectingId;
  bool _selectionUnavailable = false;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().isEmpty) {
      unawaited(
        ref.read(activeMobileCatalogResolverProvider).prepareBundledCore(),
      );
    }
    _search();
  }

  void _search() {
    _generation++;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final query = _query.text.trim();
    final retained = identical(_authority, authority)
        ? authority.retainPickerMatches(_receivedRows ?? const [], query)
        : const <NutritionPickerSearchRow>[];
    _receivedRows = retained.isEmpty ? null : retained;
    _selectingId = null;
    _selectionUnavailable = false;
    _authority = authority;
    _results = authority.searchPickerProgressively(query);
  }

  Future<void> _select(NutritionPickerSearchRow row) async {
    final authority = _authority;
    if (authority == null || _selectingId != null) return;
    final generation = _generation;
    bool current() =>
        mounted &&
        generation == _generation &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        (ModalRoute.of(context)?.isCurrent ?? false);

    if (!current()) return;
    if (row case SavedNutritionPickerRow(:final food)) {
      if (food.deletedAt == null) Navigator.pop(context, food);
      return;
    }
    setState(() {
      _selectingId = row.id;
      _selectionUnavailable = false;
    });
    final food = await authority.resolvePickerRow(row, isCurrent: current);
    if (!mounted || !current()) return;
    if (food != null) {
      Navigator.pop(context, food);
    } else {
      setState(() {
        _selectingId = null;
        _selectionUnavailable = true;
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(foodRuntimeSearchAuthorityProvider, (before, after) {
      if (identical(before, after) || !mounted) return;
      final route = ModalRoute.of(context);
      if (route is! DialogRoute<Food>) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !route.isActive) return;
        if (route.isCurrent) {
          route.navigator?.pop();
        } else {
          route.navigator?.removeRoute(route);
        }
      });
    });
    if (!identical(_authority, ref.watch(foodRuntimeSearchAuthorityProvider))) {
      return const SizedBox.shrink();
    }
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final saved = [
      for (final food
          in ref.watch(favoriteFoodsProvider).asData?.value ?? const <Food>[])
        if (food.deletedAt == null) SavedNutritionPickerRow(food),
      for (final food
          in ref.watch(recentFoodsProvider).asData?.value ?? const <Food>[])
        if (food.deletedAt == null) SavedNutritionPickerRow(food),
    ];
    final query = _query.text.trim();
    final List<NutritionPickerSearchRow> preferred = query.isEmpty
        ? saved
        : _authority?.retainPickerMatches(saved, query) ?? const [];
    return BilPearlMaterialAlertDialog(
      title: Text(
        ar ? 'اختر مكوّنًا بقيمه الغذائية' : 'Choose a food with nutrition',
      ),
      content: SizedBox(
        width: 520,
        height:
            ((MediaQuery.sizeOf(context).height -
                        MediaQuery.viewInsetsOf(context).bottom) *
                    .50)
                .clamp(100.0, 520.0),
        child: Column(
          children: [
            TextField(
              controller: _query,
              autofocus: true,
              decoration: InputDecoration(
                labelText: ar ? 'ابحث عن الطعام' : 'Search foods',
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (_) => setState(_search),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<List<NutritionPickerSearchRow>>(
                key: ValueKey(_generation),
                stream: _results,
                builder: (context, snapshot) {
                  final incoming = snapshot.data;
                  if (incoming != null &&
                      (incoming.isNotEmpty ||
                          snapshot.connectionState == ConnectionState.done ||
                          _receivedRows == null)) {
                    _receivedRows = incoming;
                  }
                  final seen = <String>{};
                  final foods = [...preferred, ...?_receivedRows]
                      .where((row) => seen.add(row.id))
                      .take(25)
                      .toList(growable: false);
                  final errorCopy = nutritionText(
                    context,
                    'Search unavailable. Edit the phrase and retry.',
                    'تعذّر البحث. عدّل العبارة وأعد المحاولة.',
                  );
                  if (foods.isEmpty && snapshot.hasError) {
                    return Center(child: Text(errorCopy));
                  }
                  if (foods.isEmpty &&
                      _receivedRows == null &&
                      snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: BilFeatureWelcomeStatus());
                  }
                  return ListView(
                    children: [
                      if (snapshot.hasError)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(errorCopy),
                        ),
                      if (_selectionUnavailable)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            nutritionText(
                              context,
                              'Could not open this food. Try again.',
                              'تعذر فتح هذا الطعام. حاول مجددًا.',
                            ),
                          ),
                        ),
                      if (snapshot.connectionState != ConnectionState.done &&
                          !snapshot.hasError)
                        const BilFeatureWelcomeStatus(),
                      if (foods.isEmpty &&
                          !snapshot.hasError &&
                          snapshot.connectionState == ConnectionState.done)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            ar
                                ? 'لا يوجد تطابق محلي بعد. يمكنك اختيار طعام محفوظ أو البحث عن اسم أدق؛ لا تُختلق القيم للمكونات غير المرتبطة.'
                                : 'No local match yet. Choose a saved food or refine the name; unmatched ingredients never receive invented nutrition.',
                          ),
                        ),
                      for (final food in foods)
                        ListTile(
                          key: ValueKey('nutrition-picker-food-${food.id}'),
                          title: GoogleFoodNameText(
                            name: food.name,
                            arabicName: food.arabicName,
                            localeTag: locale,
                            isCustom: food.isCustom,
                            source: food.sourceLabel,
                          ),
                          subtitle: Text(
                            '${food.servingSize} ${FoodPresentationLocalizer.servingUnit(food.servingUnit, locale)}'
                            '${food.verified ? ' · ${context.strings.text('Verified')}' : ''}',
                          ),
                          trailing: _selectingId == food.id
                              ? const BilFeatureWelcomeStatus()
                              : const Icon(Icons.add_circle_outline),
                          onTap: _selectingId == null
                              ? () => _select(food)
                              : null,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.strings.text('Cancel')),
        ),
      ],
    );
  }
}
