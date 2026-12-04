part of 'premium_route_glass_gate.dart';

bool _isVerifiedFree(AsyncValue<SubscriptionState> snapshot) {
  final plan = snapshot.asData?.value;
  return !snapshot.isLoading &&
      !snapshot.hasError &&
      plan?.authority == EntitlementAuthority.verifiedServer &&
      plan?.plan == CommercePlan.free;
}

/// Public feature information in the same card and local film as the
/// route-level gate. Only the caller can continue to checkout.
Future<bool> showVerifiedFreeFeatureUpgradePreview(
  BuildContext context,
  WidgetRef caller, {
  required PremiumGateFeature feature,
  required String tier,
  required Future<void> Function() onVerifiedConfirm,
}) async {
  final owner = caller.read(verifiedEntitlementOwnerIdProvider);
  final visit = caller.read(verifiedEntitlementOwnerVisitProvider);

  bool isCurrentFree() =>
      caller.read(verifiedEntitlementOwnerIdProvider) == owner &&
      caller.read(verifiedEntitlementOwnerVisitProvider) == visit &&
      _isVerifiedFree(caller.read(verifiedSubscriptionAccessProvider));

  if (owner == null || !isCurrentFree()) return false;
  final accepted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, child) {
        final currentOwner = ref.watch(verifiedEntitlementOwnerIdProvider);
        final currentVisit = ref.watch(verifiedEntitlementOwnerVisitProvider);
        final access = ref.watch(verifiedSubscriptionAccessProvider);
        if (currentOwner != owner ||
            currentVisit != visit ||
            !_isVerifiedFree(access)) {
          return Material(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.strings.text('Subscription check unavailable'),
                ),
              ),
            ),
          );
        }
        final content = _contentFor(context, feature);
        final height = MediaQuery.sizeOf(context).height;
        final compact = height < 700;
        final locale = Localizations.localeOf(context).toLanguageTag();
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: ConstrainedBox(
            key: const ValueKey('premium-feature-upgrade-preview-sheet'),
            constraints: BoxConstraints(maxWidth: 480, maxHeight: height * .86),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: StoreHeroBackdrop(
                      key: ValueKey('premium-feature-upgrade-preview-film'),
                    ),
                  ),
                  SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      compact ? 74 : 116,
                      12,
                      12,
                    ),
                    child: _PremiumGateCard(
                      feature: feature,
                      tier: tier,
                      title: content.title,
                      body: content.body,
                      benefits: content.benefits,
                      action: BilStoreCopy.text(locale, 'plans'),
                      secondaryAction: null,
                      loading: false,
                      compact: compact,
                      isDark: Theme.of(context).brightness == Brightness.dark,
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      onSecondaryPressed: null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  if (accepted != true || !context.mounted || !isCurrentFree()) return false;
  await onVerifiedConfirm();
  return true;
}
