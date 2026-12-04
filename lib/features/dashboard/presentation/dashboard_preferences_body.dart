part of 'dashboard_preferences_page.dart';

extension _DashboardPreferencesBody on _DashboardPreferencesPageState {
  Widget _buildPreferencesPage(BuildContext context) {
    final identity = ref.watch(profileAuthIdentityProvider);
    final ownerId = identity.asData?.value.ownerId;
    final sessionReady = identity.hasValue && !identity.hasError;
    final verifiedSubscription = ref.watch(
      verifiedSubscriptionPresentationProvider,
    );
    final entitlementResolved =
        verifiedSubscription.asData?.value.authority ==
        EntitlementAuthority.verifiedServer;
    final paid =
        verifiedSubscription.asData?.value.grants(
          CommerceEntitlement.advancedIntelligence,
        ) ??
        false;

    return PopScope(
      canPop: !_saving,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations:
              MediaQuery.disableAnimationsOf(context) || _restoringDefaults,
        ),
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              key: const Key('dashboard-preferences-back'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: _savingLayout && !_restoringDefaults
                  ? null
                  : _finishEditing,
              icon: const BilCrystalArrow(child: BackButtonIcon()),
            ),
            title: Text(
              _sectionCopy(context, 'Customize Today', 'تخصيص شاشة اليوم'),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              const SizedBox(height: 12),
              _DashboardPreferencesHero(
                title: _sectionCopy(
                  context,
                  'Customize Today',
                  'تخصيص شاشة اليوم',
                ),
                subtitle: _sectionCopy(
                  context,
                  'Choose what appears on Today. Your data stays saved and every card can be restored at any time.',
                  'اختر ما يظهر في شاشة اليوم. تبقى بياناتك محفوظة ويمكن إعادة أي بطاقة في أي وقت.',
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _copy(
                  context,
                  en: 'Choose the information that matters most to you',
                  ar: 'اختر المعلومات الأكثر أهمية لك',
                  fr: 'Choisissez les informations les plus importantes pour vous',
                  es: 'Elige la información más importante para ti',
                  tr: 'Sizin için en önemli bilgileri seçin',
                ),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Consumer(
                builder: (context, ref, _) {
                  final snapshot = ref.watch(dashboardSelectedPresetProvider);
                  if (snapshot.hasError && _pendingPresetId == null) {
                    return ListTile(
                      leading: const Icon(Icons.error_outline_rounded),
                      title: Text(
                        _sectionCopy(
                          context,
                          'Saved view could not be loaded.',
                          'تعذر تحميل العرض المحفوظ.',
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () =>
                            ref.invalidate(dashboardSelectedPresetProvider),
                        child: Text(
                          _sectionCopy(context, 'Retry', 'إعادة المحاولة'),
                        ),
                      ),
                    );
                  }
                  if (snapshot.isLoading &&
                      !snapshot.hasValue &&
                      _pendingPresetId == null) {
                    return Semantics(
                      liveRegion: true,
                      label: _sectionCopy(
                        context,
                        'Loading saved view',
                        'جارٍ تحميل العرض المحفوظ',
                      ),
                      child: const BilFeatureWelcomeStatus(),
                    );
                  }
                  final pendingPreset = _pendingPresetId;
                  if (pendingPreset != null &&
                      !_saving &&
                      !snapshot.isLoading &&
                      !snapshot.hasError &&
                      snapshot.hasValue &&
                      (pendingPreset == '__default__'
                          ? snapshot.value == null
                          : snapshot.value == pendingPreset)) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _pendingPresetId != pendingPreset) return;
                      _updateState(() => _pendingPresetId = null);
                    });
                  }
                  final selected = pendingPreset == '__default__'
                      ? null
                      : pendingPreset ?? snapshot.value;
                  return SizedBox(
                    height: 190 * MediaQuery.textScalerOf(context).scale(1),
                    child: ListView(
                      key: const Key('dashboard-preset-carousel'),
                      controller: _presetScrollController,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsetsDirectional.only(end: 12),
                      children: [
                        for (final preset in _dashboardPresets)
                          SizedBox(
                            width: 310,
                            child: _DashboardPresetSurface(
                              selected: selected == preset.id,
                              child: ListTile(
                                key: Key('dashboard-preset-${preset.id}'),
                                selected: selected == preset.id,
                                horizontalTitleGap: 12,
                                leading: _DashboardLuxeIconBadge(
                                  kind: _dashboardPresetIconKind(preset.id),
                                  active: selected == preset.id,
                                ),
                                title: Text(
                                  _copy(
                                    context,
                                    en: preset.titleEn,
                                    ar: preset.titleAr,
                                    fr: preset.titleFr,
                                    es: preset.titleEs,
                                    tr: preset.titleTr,
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  _copy(
                                    context,
                                    en: preset.bodyEn,
                                    ar: preset.bodyAr,
                                    fr: preset.bodyFr,
                                    es: preset.bodyEs,
                                    tr: preset.bodyTr,
                                  ),
                                ),
                                trailing: SizedBox(
                                  width: preset.premium ? 48 : 24,
                                  child: Center(
                                    child:
                                        preset.premium &&
                                            verifiedSubscription.hasError
                                        ? IconButton(
                                            tooltip: _sectionCopy(
                                              context,
                                              'Retry subscription check',
                                              'إعادة فحص الاشتراك',
                                            ),
                                            onPressed: () => ref.invalidate(
                                              verifiedSubscriptionStateProvider,
                                            ),
                                            icon: const BilNavigationFeedback(
                                              child: Icon(
                                                Icons.refresh_rounded,
                                              ),
                                            ),
                                          )
                                        : preset.premium && !entitlementResolved
                                        ? const SizedBox.square(
                                            dimension: 22,
                                            child: Icon(Icons.tune_rounded),
                                          )
                                        : preset.premium
                                        ? Row(
                                            children: [
                                              PremiumAccessLock(
                                                unlocked: paid,
                                                semanticLabel: paid
                                                    ? '${context.strings.text('Premium')}, '
                                                          '${context.strings.text('Active')}'
                                                    : context.strings.text(
                                                        'Premium',
                                                      ),
                                              ),
                                              if (paid)
                                                _DashboardPresetCheck(
                                                  selected:
                                                      selected == preset.id,
                                                ),
                                            ],
                                          )
                                        : _DashboardPresetCheck(
                                            selected: selected == preset.id,
                                          ),
                                  ),
                                ),
                                onTap:
                                    _savingLayout ||
                                        (preset.premium && !entitlementResolved)
                                    ? null
                                    : preset.premium && !paid
                                    ? () {
                                        if (!_saving) context.push('/plans');
                                      }
                                    : () => _applyPreset(
                                        context,
                                        ref,
                                        preset.id,
                                        preset.sections,
                                      ),
                              ),
                            ),
                          ),
                        SizedBox(
                          width: 310,
                          child: _DashboardPresetSurface(
                            selected: selected == 'custom',
                            child: ListTile(
                              key: const Key('dashboard-preset-custom'),
                              selected: selected == 'custom',
                              horizontalTitleGap: 12,
                              leading: _DashboardLuxeIconBadge(
                                kind: BilSemanticIconKind.preferences,
                                active: selected == 'custom',
                              ),
                              title: Text(
                                _copy(
                                  context,
                                  en: 'Custom',
                                  ar: 'مخصص',
                                  fr: 'Personnalisé',
                                  es: 'Personalizado',
                                  tr: 'Özel',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                _copy(
                                  context,
                                  en: 'Choose each card below.',
                                  ar: 'اختر كل بطاقة أدناه.',
                                  fr: 'Choisissez chaque carte ci-dessous.',
                                  es: 'Elige cada tarjeta a continuación.',
                                  tr: 'Aşağıdan her kartı seçin.',
                                ),
                              ),
                              trailing: _DashboardPresetCheck(
                                selected: selected == 'custom',
                              ),
                              onTap: _savingLayout ? null : _selectCustomPreset,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              Text(
                _copy(
                  context,
                  en: 'Custom cards',
                  ar: 'البطاقات المخصصة',
                  fr: 'Cartes personnalisées',
                  es: 'Tarjetas personalizadas',
                  tr: 'Özel kartlar',
                ),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  // Keep native switch targets and readable labels. Two narrow
                  // columns cannot fit both plus a separated decorative badge.
                  final textScale =
                      MediaQuery.textScalerOf(context).scale(14) / 14;
                  final columns = constraints.maxWidth >= 488 * textScale
                      ? 2
                      : 1;
                  final cardWidth =
                      (constraints.maxWidth - (columns - 1) * 8) / columns;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in _dashboardPreferenceItems)
                        SizedBox(
                          width: cardWidth,
                          child: BilPearlMaterialCard(
                            margin: EdgeInsets.zero,
                            clipBehavior: Clip.antiAlias,
                            child: Consumer(
                              builder: (context, ref, _) {
                                final state = ref.watch(
                                  dashboardSectionVisibleProvider(item.$1),
                                );
                                final cachedVisible =
                                    _stableSectionValues[item.$1];
                                final pendingVisible =
                                    _pendingSectionValues[item.$1];
                                if (state.hasError &&
                                    !state.hasValue &&
                                    cachedVisible == null &&
                                    pendingVisible == null) {
                                  return ListTile(
                                    key: Key(
                                      'dashboard-section-${item.$1}-error',
                                    ),
                                    contentPadding: const EdgeInsets.all(10),
                                    title: Row(
                                      children: [
                                        const Icon(
                                          Icons.error_outline_rounded,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            _sectionCopy(
                                              context,
                                              item.$3,
                                              item.$4,
                                            ),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    subtitle: TextButton(
                                      onPressed: () => ref.invalidate(
                                        dashboardSectionVisibleProvider(
                                          item.$1,
                                        ),
                                      ),
                                      child: Text(
                                        _sectionCopy(
                                          context,
                                          'Retry',
                                          'إعادة المحاولة',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                if (state.isLoading &&
                                    !state.hasValue &&
                                    cachedVisible == null) {
                                  return Semantics(
                                    liveRegion: true,
                                    label: _sectionCopy(
                                      context,
                                      'Loading saved setting',
                                      'جارٍ تحميل الإعداد المحفوظ',
                                    ),
                                    child: const Center(
                                      child: SizedBox.square(
                                        dimension: 24,
                                        child: BilFeatureWelcomeStatus(),
                                      ),
                                    ),
                                  );
                                }
                                final latestVisible = state.value;
                                if (pendingVisible != null &&
                                    !_saving &&
                                    !state.isLoading &&
                                    !state.hasError &&
                                    latestVisible == pendingVisible) {
                                  final expected = pendingVisible;
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (!mounted ||
                                        _pendingSectionValues[item.$1] !=
                                            expected) {
                                      return;
                                    }
                                    _updateState(() {
                                      _pendingSectionValues.remove(item.$1);
                                    });
                                  });
                                }
                                if (latestVisible != null) {
                                  _stableSectionValues[item.$1] = latestVisible;
                                }
                                final visible =
                                    pendingVisible ??
                                    latestVisible ??
                                    cachedVisible ??
                                    DashboardSectionIds.defaultVisible(item.$1);
                                return _DashboardPreferenceSurface(
                                  active: visible,
                                  child: SwitchListTile.adaptive(
                                    key: Key('dashboard-section-${item.$1}'),
                                    contentPadding:
                                        const EdgeInsetsDirectional.fromSTEB(
                                          12,
                                          6,
                                          12,
                                          6,
                                        ),
                                    horizontalTitleGap: 12,
                                    minLeadingWidth: 0,
                                    minTileHeight: 64,
                                    secondary: _DashboardLuxeIconBadge(
                                      kind: _dashboardSectionIconKind(item.$1),
                                      active: visible,
                                      size: 36,
                                      iconSize: 19,
                                    ),
                                    title: Text(
                                      _sectionCopy(context, item.$3, item.$4),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    value: visible,
                                    onChanged:
                                        _savingLayout ||
                                            (state.isLoading &&
                                                cachedVisible == null)
                                        ? null
                                        : (value) => _setSectionVisibility(
                                            context,
                                            ref,
                                            item.$1,
                                            value,
                                          ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              BilPearlMaterialCard(
                child: Column(
                  children: [
                    _DashboardResponsiveActionTile(
                      tileKey: const Key('dashboard-edit-nutrition-goals'),
                      leading: const _DashboardLuxeIconBadge(
                        kind: BilSemanticIconKind.goals,
                      ),
                      title: Text(
                        _copy(
                          context,
                          en: 'Nutrition goals',
                          ar: 'أهداف التغذية',
                          fr: 'Objectifs nutritionnels',
                          es: 'Objetivos nutricionales',
                          tr: 'Beslenme hedefleri',
                        ),
                      ),
                      subtitle: Text(
                        _copy(
                          context,
                          en: 'Edit goal',
                          ar: 'تعديل الهدف',
                          fr: 'Modifier l’objectif',
                          es: 'Editar objetivo',
                          tr: 'Hedefi düzenle',
                        ),
                      ),
                      trailing: const BilNavigationFeedback(
                        child: Icon(Icons.chevron_right_rounded),
                      ),
                      onTap: _savingLayout
                          ? null
                          : () {
                              if (!_saving) {
                                context.push('/settings/nutrition-goals');
                              }
                            },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              BilPearlMaterialCard(
                child: Semantics(
                  label: !entitlementResolved
                      ? _sectionCopy(
                          context,
                          'Add nutrient goal cards',
                          'إضافة بطاقات أهداف المغذيات',
                        )
                      : paid
                      ? _sectionCopy(
                          context,
                          'Add nutrient goal cards, Premium active',
                          'إضافة بطاقات أهداف المغذيات، Premium مفعّلة',
                        )
                      : _sectionCopy(
                          context,
                          'Add nutrient goal cards, locked Premium feature',
                          'إضافة بطاقات أهداف المغذيات، ميزة Premium مقفلة',
                        ),
                  button: entitlementResolved || verifiedSubscription.hasError,
                  child: _DashboardResponsiveActionTile(
                    tileKey: const Key('dashboard-add-nutrient-goal-cards'),
                    leading: Consumer(
                      builder: (context, ref, _) {
                        final state = ref.watch(
                          dashboardNutrientGoalCardsProvider,
                        );
                        if (state.isLoading) {
                          return const SizedBox.square(
                            dimension: 22,
                            child: BilFeatureWelcomeStatus(),
                          );
                        }
                        if (state.hasError) {
                          return const Icon(Icons.error_outline_rounded);
                        }
                        return const BilSemanticIconBadge(
                          kind: BilSemanticIconKind.nutrition,
                          size: 32,
                          iconSize: 18,
                        );
                      },
                    ),
                    title: Consumer(
                      builder: (context, ref, _) {
                        final cards = ref.watch(
                          dashboardNutrientGoalCardsProvider,
                        );
                        final editing = cards.value?.isNotEmpty ?? false;
                        return Text(
                          editing
                              ? _copy(
                                  context,
                                  en: 'Edit nutrient goal cards',
                                  ar: 'تعديل بطاقات أهداف المغذيات',
                                  fr: 'Modifier les cartes de nutriments',
                                  es: 'Editar tarjetas de nutrientes',
                                  tr: 'Besin hedefi kartlarını düzenle',
                                )
                              : _copy(
                                  context,
                                  en: 'Add nutrient goal cards',
                                  ar: 'إضافة بطاقات أهداف المغذيات',
                                  fr: 'Ajouter des cartes de nutriments',
                                  es: 'Añadir tarjetas de nutrientes',
                                  tr: 'Besin hedefi kartları ekle',
                                ),
                        );
                      },
                    ),
                    subtitle: Consumer(
                      builder: (context, ref, _) {
                        final state = ref.watch(
                          dashboardNutrientGoalCardsProvider,
                        );
                        if (state.isLoading) {
                          return Text(
                            _sectionCopy(
                              context,
                              'Loading saved cards',
                              'جارٍ تحميل البطاقات المحفوظة',
                            ),
                          );
                        }
                        if (state.hasError) {
                          return Text(
                            _sectionCopy(
                              context,
                              'Cards could not be loaded. Tap to retry.',
                              'تعذر تحميل البطاقات. اضغط لإعادة المحاولة.',
                            ),
                          );
                        }
                        final count = state.value!.length;
                        return Text(
                          _copy(
                            context,
                            en: '$count ${_sectionCopy(context, 'selected', 'محددة')}',
                            ar: '$count محددة',
                            fr: '$count sélectionnées',
                            es: '$count seleccionadas',
                            tr: '$count seçildi',
                          ),
                        );
                      },
                    ),
                    trailing: verifiedSubscription.hasError
                        ? IconButton(
                            tooltip: _sectionCopy(
                              context,
                              'Retry subscription check',
                              'إعادة فحص الاشتراك',
                            ),
                            onPressed: () => ref.invalidate(
                              verifiedSubscriptionStateProvider,
                            ),
                            icon: const BilNavigationFeedback(
                              child: Icon(Icons.refresh_rounded),
                            ),
                          )
                        : entitlementResolved
                        ? PremiumAccessLock(unlocked: paid)
                        : const BilNavigationFeedback(
                            child: Icon(Icons.chevron_right_rounded),
                          ),
                    onTap: () {
                      final currentAccess = ref.read(
                        verifiedSubscriptionAccessProvider,
                      );
                      if (currentAccess.hasError) {
                        ref.invalidate(verifiedSubscriptionStateProvider);
                        return;
                      }
                      if (currentAccess.asData == null || _saving) return;
                      if (!_hasCurrentNutrientAccess) {
                        _showLockedNutrientPreview(context);
                        return;
                      }
                      final state = ref.read(
                        dashboardNutrientGoalCardsProvider,
                      );
                      if (state.isLoading) return;
                      if (state.hasError) {
                        ref.invalidate(dashboardNutrientGoalCardsProvider);
                        return;
                      }
                      _chooseNutrientCards(context, ref, state.value!);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _savingLayout
                    ? null
                    : () => _restoreDefaults(context, ref),
                icon: const Icon(Icons.restart_alt_rounded),
                label: Text(
                  _sectionCopy(
                    context,
                    'Restore default view',
                    'استعادة العرض الافتراضي',
                  ),
                ),
              ),
              if (ownerId != null) ...[
                const SizedBox(height: 20),
                _signOutTile(context, ownerId, sessionReady),
              ],
            ],
          ),
          bottomNavigationBar: _buildDoneEditingAction(context),
        ),
      ),
    );
  }
}
