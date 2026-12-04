part of 'premium_profile_page.dart';

extension _PremiumProfileEditors on _PremiumProfilePageState {
  Widget textRow(
    IconData icon,
    String label,
    String value,
    String title,
    ValueChanged<String> apply,
    Future<void> Function()? persist,
  ) => _Row(
    icon: icon,
    label: label,
    value: value.isEmpty ? tr('Not set', 'غير محدد') : value,
    onTap: () async {
      final result = await edit(title, value);
      if (result != null) {
        _updateState(() => apply(result));
        await persist?.call();
      }
    },
  );

  MeasurementSystem get profileWeightSystem => units == 'imperial'
      ? MeasurementSystem.imperial
      : MeasurementSystem.metric;

  String profileWeightLabel(double kilograms) =>
      '${UnitConverter.weightFromKg(kilograms, profileWeightSystem).toStringAsFixed(1)} ${UnitConverter.weightUnit(profileWeightSystem)}';

  Future<bool> editWeight(
    String title,
    double currentKg,
    ValueChanged<double> apply,
  ) async {
    final identity = ref.read(profileAuthIdentityProvider).value;
    final owner = identity?.ownerId;
    final database = ref.read(databaseProvider);
    final identityKey = hydrationIdentityKey;
    if (identity == null ||
        database.localOwnerId != owner ||
        identityKey == null) {
      return false;
    }
    final system = profileWeightSystem;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final displayed = UnitConverter.weightFromKg(
      currentKg,
      system,
    ).toStringAsFixed(1);
    final value = await edit(
      '$title (${UnitConverter.weightUnit(system)})',
      displayed,
      number: true,
      validate: (raw) {
        final amount = parseNutritionNumber(raw, localeTag: locale);
        final kg = amount == null
            ? null
            : UnitConverter.weightToKg(amount, system);
        return kg != null && kg.isFinite && kg >= 20 && kg <= 500
            ? null
            : tr('Enter a valid weight.', 'أدخل وزنًا صالحًا.');
      },
    );
    if (!mounted ||
        hydrationIdentityKey != identityKey ||
        ref.read(profileAuthIdentityProvider).value?.ownerId != owner ||
        !identical(database, ref.read(databaseProvider)) ||
        database.localOwnerId != owner ||
        profileWeightSystem != system) {
      return false;
    }
    final parsed = parseNutritionNumber(value ?? '', localeTag: locale);
    // Applying the rounded display, even with localized digits/separators,
    // must retain the exact canonical weight and must not create a measurement.
    if (parsed == null || parsed == parseNutritionNumber(displayed)) {
      return false;
    }
    final kilograms = UnitConverter.weightToKg(parsed, system);
    if (!kilograms.isFinite ||
        kilograms < 20 ||
        kilograms > 500 ||
        kilograms == currentKg) {
      return false;
    }
    _updateState(() => apply(kilograms));
    return true;
  }

  Future<bool> editDateOfBirth() async {
    final now = DateTime.now();
    final latestEligible = BilAdultEligibility.latestEligibleBirthDate(on: now);
    final current = dateOfBirth ?? DateTime(now.year - age);
    final selected = await showBilCrystalDatePicker(
      context: context,
      initialDate: current.isAfter(latestEligible) ? latestEligible : current,
      firstDate: DateTime(now.year - 120),
      lastDate: latestEligible,
      helpText: tr('Date of birth', 'تاريخ الميلاد'),
    );
    if (selected == null || !mounted) return false;
    var years = now.year - selected.year;
    if (now.month < selected.month ||
        (now.month == selected.month && now.day < selected.day)) {
      years--;
    }
    _updateState(() {
      dateOfBirth = selected;
      age = years;
    });
    return true;
  }

  Future<bool> editHeight() async {
    if (_heightEditorOpen) return false;
    _heightEditorOpen = true;
    var editorUnit = heightUnits;
    final locale = Localizations.localeOf(context).toLanguageTag();
    String? heightError;
    final controller = TextEditingController(
      text: editorUnit == 'metric'
          ? height.toStringAsFixed(0)
          : (height / 2.54).toStringAsFixed(1),
    );
    double? result;
    try {
      result = await showBilPearlBottomSheet<double>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    Expanded(
                      child: Text(
                        tr('Your height', 'طولك'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        final parsed = parseNutritionNumber(
                          controller.text,
                          localeTag: locale,
                        );
                        final cm = parsed == null
                            ? null
                            : editorUnit == 'metric'
                            ? parsed
                            : parsed * 2.54;
                        if (cm == null ||
                            !cm.isFinite ||
                            cm < 100 ||
                            cm > 250) {
                          setSheetState(() {
                            heightError = editorUnit == 'metric'
                                ? '100–250 cm'
                                : '39.4–98.4 in';
                          });
                          return;
                        }
                        Navigator.pop(sheetContext, cm);
                      },
                      icon: const Icon(Icons.check_rounded),
                    ),
                  ],
                ),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'imperial',
                      label: Text(tr('Feet/Inches', 'قدم/بوصة')),
                    ),
                    ButtonSegment(
                      value: 'metric',
                      label: Text(tr('Centimeters', 'سنتيمترات')),
                    ),
                  ],
                  selected: {editorUnit},
                  onSelectionChanged: (selection) {
                    final next = selection.first;
                    if (next == editorUnit) return;
                    editorUnit = next;
                    heightError = null;
                    controller.text = next == 'metric'
                        ? height.toStringAsFixed(0)
                        : (height / 2.54).toStringAsFixed(1);
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('profile-height-editor'),
                  controller: controller,
                  autofocus: false,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    suffixText: editorUnit == 'metric' ? 'cm' : 'in',
                    errorText: heightError,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      // A modal sheet can finish before Flutter has removed its overlay
      // entries. The controller is still owned by the outgoing TextField,
      // so disposing it before that transition completes can tear down an
      // inherited dependency and trigger `_dependents.isEmpty`.
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      controller.dispose();
      _heightEditorOpen = false;
    }
    final nextHeight = result;
    if (nextHeight != null &&
        nextHeight >= 100 &&
        nextHeight <= 250 &&
        mounted) {
      _updateState(() => height = nextHeight);
      return true;
    }
    return false;
  }

  Future<void> openSettingsRoute(String route, UserProfileData profile) async {
    await context.push(route);
    if (!mounted) return;
    loaded = false;
    ref.invalidate(userProfileProvider);
    final refreshedProfile =
        await ref.read(userProfileProvider.future) ?? profile;
    final authIdentity = ref.read(profileAuthIdentityProvider).value;
    if (authIdentity == null) return;
    await hydrate(
      refreshedProfile,
      ref.read(effectiveCurrentWeightProvider) ??
          refreshedProfile.currentWeight,
      authIdentity,
    );
  }

  String get profileUnitsLabel {
    if (units != heightUnits) {
      final weightUnit = UnitConverter.weightUnit(profileWeightSystem);
      final heightUnit = heightUnits == 'metric' ? 'cm' : 'ft/in';
      return '$weightUnit · $heightUnit';
    }
    return units == 'metric'
        ? tr('Metric · kg, cm, ml', 'متري · كغ، سم، مل')
        : tr('Imperial · lb, ft', 'إمبراطوري · رطل، قدم');
  }

  String get heightLabel {
    if (heightUnits == 'metric') return '${height.round()} cm';
    final totalInches = height / 2.54;
    return '${totalInches ~/ 12} ft, ${(totalInches % 12).round()} in';
  }

  String get birthDateLabel {
    final value = dateOfBirth;
    if (value == null) return tr('Not set', 'غير محدد');
    return MaterialLocalizations.of(context).formatShortDate(value);
  }

  String get activityLabel => switch (activity) {
    'sedentary' => tr('Sedentary', 'حركة محدودة'),
    'light' => tr('Lightly active', 'نشاط خفيف'),
    'active' => tr('Active', 'نشاط مرتفع'),
    'very_active' => tr('Very active', 'نشاط مكثف'),
    _ => tr('Moderately active', 'نشاط متوسط'),
  };
}
