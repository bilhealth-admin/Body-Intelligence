part of 'meal_planner_page.dart';

extension _MealPlannerPreferencesView on _MealPlannerPageState {
  Widget _preferencesView(_PlannerCopy copy) {
    return _pinnedPlannerList(
      copy,
      title: 'preferencesTitle',
      children: [
        DropdownButtonFormField<MealPlanDiet>(
          key: ValueKey<MealPlanDiet>(_preferences.diet),
          initialValue: _preferences.diet,
          decoration: InputDecoration(labelText: copy.text('diet')),
          items: MealPlanDiet.values
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Text(copy.diet(value)),
                ),
              )
              .toList(),
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => _updateMealPlannerState(
                  () => _preferences = MealPlanPreferences(
                    diet: value!,
                    budget: _preferences.budget,
                    maxMinutes: _preferences.maxMinutes,
                    servings: _preferences.servings,
                  ),
                ),

          icon: const BilCrystalArrow(
            extent: 36,
            child: Icon(Icons.keyboard_arrow_down_rounded),
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<MealPlanBudget>(
          key: ValueKey<MealPlanBudget>(_preferences.budget),
          initialValue: _preferences.budget,
          decoration: InputDecoration(
            labelText: copy.text('budget'),
            helperText: copy.text('budgetEvidence'),
            helperMaxLines: 3,
          ),
          items: MealPlanBudget.values
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Text(copy.budget(value)),
                ),
              )
              .toList(),
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => _updateMealPlannerState(
                  () => _preferences = MealPlanPreferences(
                    diet: _preferences.diet,
                    budget: value!,
                    maxMinutes: _preferences.maxMinutes,
                    servings: _preferences.servings,
                  ),
                ),

          icon: const BilCrystalArrow(
            extent: 36,
            child: Icon(Icons.keyboard_arrow_down_rounded),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${copy.text('maxTime')}: ${_preferences.maxMinutes} ${copy.text('minutes')}',
        ),
        Slider(
          value: _preferences.maxMinutes.toDouble(),
          min: 10,
          max: 60,
          divisions: 10,
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => _updateMealPlannerState(
                  () => _preferences = MealPlanPreferences(
                    diet: _preferences.diet,
                    budget: _preferences.budget,
                    maxMinutes: value.round(),
                    servings: _preferences.servings,
                  ),
                ),
        ),
        Text('${copy.text('servings')}: ${_preferences.servings}'),
        Slider(
          value: _preferences.servings.toDouble(),
          min: 1,
          max: 8,
          divisions: 7,
          onChanged:
              _saving ||
                  _grocerySaveInFlight ||
                  _loadInFlight ||
                  _loadError != null
              ? null
              : (value) => _updateMealPlannerState(
                  () => _preferences = MealPlanPreferences(
                    diet: _preferences.diet,
                    budget: _preferences.budget,
                    maxMinutes: _preferences.maxMinutes,
                    servings: value.round(),
                  ),
                ),
        ),
        if (_plan != null)
          OutlinedButton(
            key: const Key('apply-servings-to-current-week'),
            onPressed:
                _canEditSavedWeek &&
                    _preferences.servings != _planPreferences.servings
                ? () => _applyServings(copy)
                : null,
            child: Text(copy.text('applyServings')),
          ),
        const SizedBox(height: 12),
        Text(copy.text('safety'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
