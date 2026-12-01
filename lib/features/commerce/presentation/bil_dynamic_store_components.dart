part of 'bil_dynamic_store_offers.dart';

class _StoreHero extends StatelessWidget {
  const _StoreHero({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [Color(0xFFFFE89A), Color(0xFFFFD36A), Color(0xFFFFBE4B)],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x28DCA128),
          blurRadius: 24,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PremiumCrownEmblem(size: 44),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: const Color(0xFF17130B),
              fontWeight: FontWeight.w700,
              letterSpacing: -.35,
              height: 1.1,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FreeTierCard extends StatelessWidget {
  const _FreeTierCard({
    required this.label,
    required this.benefits,
    required this.currentLabel,
  });

  final String label;
  final List<String> benefits;
  final String? currentLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      key: const ValueKey('store-free-tier-card'),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: dark ? scheme.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dark ? scheme.outlineVariant : const Color(0xFFE3E3E8),
        ),
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x33000000) : const Color(0x0F000000),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: dark
                      ? scheme.surfaceContainerHighest
                      : const Color(0xFFF1F3F7),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.person_outline_rounded,
                  color: dark
                      ? scheme.onSurfaceVariant
                      : const Color(0xFF66717D),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: dark ? scheme.onSurface : const Color(0xFF171717),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (currentLabel != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: _CurrentBadge(label: currentLabel!),
                ),
            ],
          ),
          const SizedBox(height: 15),
          _PlanBenefitList(
            benefits: benefits,
            accent: dark ? scheme.onSurfaceVariant : const Color(0xFF758392),
          ),
        ],
      ),
    );
  }
}

class _StoreTierCard extends StatelessWidget {
  const _StoreTierCard({
    required this.kind,
    required this.title,
    required this.detail,
    required this.eyebrow,
    required this.benefits,
    required this.currentLabel,
    required this.offers,
    required this.loadingLabel,
    required this.unavailableLabel,
    required this.monthlyLabel,
    required this.annualLabel,
    required this.locale,
    required this.billedMonthlyLabel,
    required this.billedAnnuallyLabel,
    required this.twelveMonthlyPaymentsLabel,
    required this.monthlyEquivalentLabel,
    required this.perMonthLabel,
    required this.saveLabel,
    required this.showTrial,
    required this.sevenDayTrialLabel,
    required this.viewAllFeaturesLabel,
    required this.showFewerFeaturesLabel,
    required this.loading,
    required this.interactionLocked,
    required this.selectedOfferIdentity,
    required this.onOfferSelected,
    required this.onRetry,
  });

  final BilStoreProductKind kind;
  final String title;
  final String detail;
  final String? eyebrow;
  final List<String> benefits;
  final String? currentLabel;
  final List<BilStoreOfferMetadata> offers;
  final String loadingLabel;
  final String unavailableLabel;
  final String monthlyLabel;
  final String annualLabel;
  final String locale;
  final String billedMonthlyLabel;
  final String billedAnnuallyLabel;
  final String twelveMonthlyPaymentsLabel;
  final String monthlyEquivalentLabel;
  final String perMonthLabel;
  final String saveLabel;
  final bool showTrial;
  final String sevenDayTrialLabel;
  final String viewAllFeaturesLabel;
  final String showFewerFeaturesLabel;
  final bool loading;
  final bool interactionLocked;
  final String selectedOfferIdentity;
  final ValueChanged<BilStoreOfferMetadata> onOfferSelected;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final boost = kind == BilStoreProductKind.aiBoostConsumable;
    final coachArtwork = boost;
    final accent = boost ? const Color(0xFF59E2EF) : const Color(0xFFFFD66B);
    const offerAccent = Color(0xFFE6AD2F);
    return Container(
      key: ValueKey('store-tier-${kind.name}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        color: boost
            ? null
            : (dark ? scheme.surfaceContainerLow : Colors.white),
        gradient: boost
            ? LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: dark
                    ? const [Color(0xFF10292E), Color(0xFF171B1D)]
                    : const [Color(0xFFF0FDFF), Color(0xFFFFFFFF)],
              )
            : null,
        border: Border.all(color: accent.withValues(alpha: .48), width: 1.15),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: .09),
            blurRadius: 22,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(17, 17, 17, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final artworkSize = (constraints.maxWidth * .17)
                    .clamp(54.0, 82.0)
                    .toDouble();
                final artwork = coachArtwork
                    ? BilAiBoostCoachArtwork(
                        key: const ValueKey('store-ai-boost-coach-artwork'),
                        size: artworkSize,
                        semanticLabel: title,
                      )
                    : Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: accent.withValues(alpha: .22),
                          ),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(7),
                          child: PremiumCrownEmblem(size: 32),
                        ),
                      );
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (eyebrow != null) ...[
                      Text(
                        eyebrow!,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: const Color(0xFF167985),
                          fontWeight: FontWeight.w900,
                          letterSpacing: .7,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: dark
                            ? scheme.onSurface
                            : const Color(0xFF171717),
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.2,
                        height: 1.12,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: dark
                            ? scheme.onSurfaceVariant
                            : const Color(0xFF66666F),
                        height: 1.3,
                      ),
                    ),
                  ],
                );
                final scaledTitle = MediaQuery.textScalerOf(context).scale(16);
                final badge = currentLabel == null
                    ? null
                    : _CurrentBadge(label: currentLabel!);
                if (scaledTitle >= 27) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          artwork,
                          if (badge != null) ...[
                            const SizedBox(width: 13),
                            Flexible(child: badge),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      heading,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    artwork,
                    const SizedBox(width: 13),
                    Expanded(child: heading),
                    if (badge != null) badge,
                  ],
                );
              },
            ),
            const SizedBox(height: 15),
            if (offers.isEmpty)
              Semantics(
                button: !loading && onRetry != null,
                enabled: !loading && onRetry != null,
                label: loading
                    ? loadingLabel
                    : '$unavailableLabel. ${MaterialLocalizations.of(context).refreshIndicatorSemanticLabel}',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: ValueKey('store-price-retry-${kind.name}'),
                    onTap: loading ? null : onRetry,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      key: ValueKey('store-placeholder-$title'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: dark
                            ? scheme.surfaceContainerHighest
                            : const Color(0xFFF7F7FA),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: dark
                              ? scheme.outlineVariant
                              : const Color(0xFFE5E5EA),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (loading)
                            const Padding(
                              padding: EdgeInsetsDirectional.only(end: 10),
                              child: SizedBox.square(
                                dimension: 16,
                                child: FittedBox(
                                  child: BilCompactActivityIndicator(),
                                ),
                              ),
                            )
                          else
                            const Padding(
                              padding: EdgeInsetsDirectional.only(end: 9),
                              child: BilGlassPressFeedback(
                                child: Icon(
                                  Icons.refresh_rounded,
                                  size: 18,
                                  color: Color(0xFF727984),
                                ),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              loading ? loadingLabel : unavailableLabel,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: dark
                                        ? scheme.onSurfaceVariant
                                        : const Color(0xFF626973),
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 10.0;
                  final twoColumns =
                      offers.length > 1 &&
                      constraints.maxWidth >= 280 &&
                      MediaQuery.textScalerOf(context).scale(16) < 24;
                  final tileWidth = twoColumns
                      ? (constraints.maxWidth - gap) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 10,
                    children: [
                      for (final offer in offers)
                        SizedBox(
                          width: tileWidth,
                          child: _StoreOfferTile(
                            key: ValueKey('store-offer-${offer.productId}'),
                            offer: offer,
                            annualComparison:
                                StorePriceComparison.forAnnualOffer(
                                  offer,
                                  offers,
                                ),
                            accent: offerAccent,
                            selected:
                                _offerIdentity(offer) == selectedOfferIdentity,
                            termLabel: _termLabel(offer),
                            locale: locale,
                            billedMonthlyLabel: billedMonthlyLabel,
                            billedAnnuallyLabel: billedAnnuallyLabel,
                            twelveMonthlyPaymentsLabel:
                                twelveMonthlyPaymentsLabel,
                            monthlyEquivalentLabel: monthlyEquivalentLabel,
                            perMonthLabel: perMonthLabel,
                            saveLabel: saveLabel,
                            trialLabel:
                                showTrial && _isVerifiedAiTrialOffer(offer)
                                ? sevenDayTrialLabel
                                : null,
                            trialRenewalLabel:
                                showTrial &&
                                    _isVerifiedAiTrialOffer(offer) &&
                                    _offerIdentity(offer) !=
                                        selectedOfferIdentity
                                ? _trialRenewal(locale, offer)
                                : null,
                            onPressed: interactionLocked
                                ? null
                                : () => onOfferSelected(offer),
                          ),
                        ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 15),
            _PlanBenefitList(
              key: ValueKey('store-benefits-${kind.name}'),
              benefits: benefits,
              accent: accent,
              collapsedCount: boost ? null : 5,
              viewAllLabel: viewAllFeaturesLabel,
              showFewerLabel: showFewerFeaturesLabel,
              toggleKey: ValueKey('store-benefits-toggle-${kind.name}'),
            ),
          ],
        ),
      ),
    );
  }

  String _offerIdentity(BilStoreOfferMetadata offer) =>
      '${offer.productId}|${offer.offerId ?? ''}|${offer.basePlanId ?? ''}';

  String _termLabel(BilStoreOfferMetadata offer) =>
      switch (offer.billingPeriodIso8601) {
        'P1M' => monthlyLabel,
        'P1Y' => annualLabel,
        _ => offer.localizedTitle,
      };
}

class _StickyPurchaseBar extends StatelessWidget {
  const _StickyPurchaseBar({
    required this.label,
    required this.price,
    required this.trialRenewal,
    required this.loading,
    required this.enabled,
    required this.statusMessage,
    required this.statusIsError,
    required this.refreshingKnownFree,
    required this.onPressed,
    this.onBlockedTap,
    this.blockedActionLabel,
  });

  final String label;
  final String price;
  final String? trialRenewal;
  final bool loading;
  final bool enabled;
  final String? statusMessage;
  final bool statusIsError;
  final bool refreshingKnownFree;
  final VoidCallback onPressed;
  final VoidCallback? onBlockedTap;
  final String? blockedActionLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final largeText = MediaQuery.textScalerOf(context).scale(14) >= 25;
    final displayPrice = Directionality.of(context) == TextDirection.rtl
        ? '\u2068$price\u2069'
        : price;
    final separator = largeText ? '\n' : ' · ';
    return DecoratedBox(
      key: const ValueKey('store-sticky-purchase-bar'),
      decoration: BoxDecoration(
        color: dark
            ? scheme.surface.withValues(alpha: .98)
            : const Color(0xFAFFFFFF),
        border: Border(
          top: BorderSide(
            color: dark ? scheme.outlineVariant : const Color(0xFFE4E4E8),
          ),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 20,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (statusMessage != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (loading) ...[
                          const SizedBox.square(
                            key: ValueKey('store-operation-progress'),
                            dimension: 24,
                            child: BilCompactActivityIndicator(),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            statusMessage!,
                            key: const ValueKey('store-purchase-status'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: statusIsError
                                      ? Theme.of(context).colorScheme.error
                                      : Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (trialRenewal != null) ...[
                  Text(
                    trialRenewal!,
                    key: const ValueKey('store-cta-trial-renewal'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                ],
                Opacity(
                  opacity: enabled || loading || refreshingKnownFree ? 1 : .55,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(19),
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFFFFE99C),
                          Color(0xFFF4C34F),
                          Color(0xFFD99B27),
                        ],
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x44E4AE38),
                          blurRadius: 20,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: Semantics(
                        button: true,
                        enabled: !loading && (enabled || onBlockedTap != null),
                        label: !enabled && onBlockedTap != null
                            ? blockedActionLabel
                            : null,
                        excludeSemantics: !enabled && onBlockedTap != null,
                        onTap: !loading && !enabled ? onBlockedTap : null,
                        child: InkWell(
                          key: const ValueKey('store-purchase-cta'),
                          onTap: loading
                              ? null
                              : enabled
                              ? onPressed
                              : onBlockedTap,
                          borderRadius: BorderRadius.circular(19),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 56),
                            child: Padding(
                              padding: largeText
                                  ? const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    )
                                  : EdgeInsets.zero,
                              child: Center(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        trialRenewal != null
                                            ? label
                                            : '$label$separator$displayPrice',
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              color: const Color(0xFF06121D),
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    const BilGlassPressFeedback(
                                      child: Icon(
                                        Icons.arrow_forward_rounded,
                                        color: Color(0xFF06121D),
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
