import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../app/theme/bil_pearl_finish.dart';
import '../domain/store_benefit_delivery.dart';
import '../domain/store_catalog_configuration.dart';
import '../domain/commerce_plan.dart';
import 'premium_crown_emblem.dart';

/// An accessible, dismissible local surface. It does not navigate, buy,
/// finish a store transaction or update the verified benefit.
class StoreBenefitConfirmation extends StatefulWidget {
  const StoreBenefitConfirmation({
    required this.delivery,
    required this.onContinue,
    required this.onPainted,
    this.subscriptionLifecycle,
    super.key,
  });
  final StoreBenefitDelivery delivery;
  final String? subscriptionLifecycle;
  final VoidCallback onContinue, onPainted;
  @override
  State<StoreBenefitConfirmation> createState() =>
      _StoreBenefitConfirmationState();
}

class _StoreBenefitConfirmationState extends State<StoreBenefitConfirmation> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onPainted();
    });
  }

  String copy(String en, String ar, String fr, String es, String tr) =>
      switch (Localizations.localeOf(context).languageCode) {
        'ar' => ar,
        'fr' => fr,
        'es' => es,
        'tr' => tr,
        _ => en,
      };
  @override
  Widget build(BuildContext context) {
    final event = widget.delivery;
    final plan =
        StoreCatalogConfiguration.bindingForProduct(event.productId)?.plan ==
            CommercePlan.premiumAiCoach
        ? 'Premium AI Coach'
        : 'BIL Premium';
    final amount = '\u2066${event.quantity} BIL AI Tokens\u2069';
    final title = event.isBoost
        ? copy(
            '${event.quantity} BIL AI Tokens added',
            'تمت إضافة $amount',
            '${event.quantity} BIL AI Tokens ajoutés',
            '${event.quantity} BIL AI Tokens añadidos',
            '${event.quantity} BIL AI Tokens eklendi',
          )
        : copy(
            'Welcome to',
            'أهلًا بك في',
            'Bienvenue dans',
            'Te damos la bienvenida a',
            'Hoş geldin',
          );
    final body = event.isBoost
        ? copy(
            'Your verified tokens are ready to use.',
            'توكناتك المؤكدة جاهزة للاستخدام.',
            'Vos jetons vérifiés sont prêts.',
            'Tus tokens verificados están listos.',
            'Doğrulanan tokenlerin kullanıma hazır.',
          )
        : widget.subscriptionLifecycle == 'trial'
        ? copy(
            'Your trial has started.',
            'بدأت فترتك التجريبية.',
            'Votre période d’essai a commencé.',
            'Tu período de prueba ha comenzado.',
            'Deneme süren başladı.',
          )
        : copy(
            'Your plan is active.',
            'خطتك مفعّلة.',
            'Votre formule est active.',
            'Tu plan está activo.',
            'Planın etkin.',
          );
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final sandboxLabel = event.environment == 'sandbox'
        ? copy(
            'Test purchase',
            'عملية تجريبية',
            'Achat de test',
            'Compra de prueba',
            'Test satın alımı',
          )
        : null;
    final continueLabel = copy(
      'Continue',
      'متابعة',
      'Continuer',
      'Continuar',
      'Devam',
    );
    if (!event.isBoost) {
      return _SubscriptionWelcome(
        greeting: title,
        plan: plan,
        body: body,
        sandboxLabel: sandboxLabel,
        continueLabel: continueLabel,
        onContinue: widget.onContinue,
      );
    }
    return Semantics(
      key: const Key('store-benefit-confirmation'),
      container: true,
      liveRegion: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reducedMotion ? 1 : .96, end: 1),
        duration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: BilFrostedPanel(
            radius: BorderRadius.circular(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ConfirmationHeader(
                          title: title,
                          icon: Icons.toll_rounded,
                          sandboxLabel: sandboxLabel,
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            24,
                            20,
                            24,
                            8,
                          ),
                          child: Text(
                            body,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: dark
                                  ? BilPearlFinish.darkInk
                                  : BilPearlFinish.lightInk,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: FilledButton(
                    key: const Key('store-confirmation-continue'),
                    style: FilledButton.styleFrom(
                      backgroundColor: dark
                          ? const Color(0xFFADE5FB)
                          : const Color(0xFF104F72),
                      foregroundColor: dark
                          ? const Color(0xFF092738)
                          : Colors.white,
                      minimumSize: const Size.fromHeight(50),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: widget.onContinue,
                    child: Text(continueLabel),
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

class _SubscriptionWelcome extends StatelessWidget {
  const _SubscriptionWelcome({
    required this.greeting,
    required this.plan,
    required this.body,
    required this.sandboxLabel,
    required this.continueLabel,
    required this.onContinue,
  });

  final String greeting;
  final String plan;
  final String body;
  final String? sandboxLabel;
  final String continueLabel;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final viewport = MediaQuery.sizeOf(context);
    final narrow = viewport.width < 360;
    final expandedText = MediaQuery.textScalerOf(context).scale(16) >= 23;
    final compactArt = expandedText || viewport.height < 520;
    final titleSize = switch ((narrow, expandedText)) {
      (true, true) => 24.0,
      (false, true) => 28.0,
      (true, false) => 32.0,
      _ => 40.0,
    };
    const edge = Color(0xFF071629);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarBrightness: Brightness.dark,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Material(
        key: const Key('store-subscription-welcome-screen'),
        color: edge,
        child: Semantics(
          key: const Key('store-benefit-confirmation'),
          container: true,
          liveRegion: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!highContrast)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: reducedMotion ? 1 : 0, end: 1),
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 720),
                  curve: Curves.easeOutCubic,
                  builder: (_, glow, _) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0.18 - glow * .18, -.22),
                        radius: .75,
                        colors: const [
                          Color(0xFF255E93),
                          Color(0xFF112E51),
                          edge,
                        ],
                        stops: const [0, .55, 1],
                      ),
                    ),
                  ),
                ),
              SafeArea(
                minimum: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: IconButton(
                        key: const Key('store-confirmation-close'),
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        onPressed: onContinue,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, constraints) => SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 520,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 18,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ExcludeSemantics(
                                        child: PremiumCrownEmblem(
                                          size: compactArt ? 60 : 86,
                                        ),
                                      ),
                                      SizedBox(height: compactArt ? 15 : 27),
                                      Text(
                                        greeting,
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              color: const Color(0xFFD8EAFE),
                                              fontWeight: FontWeight.w500,
                                            ),
                                      ),
                                      const SizedBox(height: 6),
                                      Semantics(
                                        header: true,
                                        child: Text(
                                          plan,
                                          textAlign: TextAlign.center,
                                          textDirection: TextDirection.ltr,
                                          style: theme.textTheme.headlineLarge
                                              ?.copyWith(
                                                color: Colors.white,
                                                fontFamily: 'BILDisplay',
                                                fontFamilyFallback: const [
                                                  'BILArabic',
                                                ],
                                                fontSize: titleSize,
                                                fontWeight: FontWeight.w700,
                                                height: 1.12,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        body,
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                              color: const Color(0xFFD8EAFE),
                                              height: 1.45,
                                            ),
                                      ),
                                      if (sandboxLabel case final label?) ...[
                                        const SizedBox(height: 16),
                                        Text(
                                          label,
                                          key: const Key(
                                            'store-confirmation-sandbox',
                                          ),
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color: const Color(0xFFD8EAFE),
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: FilledButton(
                        key: const Key('store-confirmation-continue'),
                        onPressed: onContinue,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFCFEAFF),
                          foregroundColor: edge,
                          minimumSize: const Size.fromHeight(54),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(continueLabel, textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConfirmationHeader extends StatelessWidget {
  const _ConfirmationHeader({
    required this.title,
    required this.icon,
    required this.sandboxLabel,
  });

  final String title;
  final IconData icon;
  final String? sandboxLabel;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topEnd,
          end: AlignmentDirectional.bottomStart,
          colors: [Color(0xFF175A77), Color(0xFF103650), Color(0xFF0A2439)],
        ),
      ),
      child: Stack(
        children: [
          if (!highContrast)
            for (final diameter in const [140.0, 177.0, 214.0])
              PositionedDirectional(
                end: -diameter / 3,
                top: -diameter / 2,
                child: ExcludeSemantics(
                  child: Container(
                    width: diameter,
                    height: diameter,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0x309BCBE0)),
                    ),
                  ),
                ),
              ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 22, 24, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ExcludeSemantics(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFDEF5FF), Color(0xFF94CBE4)],
                          ),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: const Color(0xFFDBF1FF)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Icon(
                            icon,
                            size: 25,
                            color: const Color(0xFF103D58),
                          ),
                        ),
                      ),
                    ),
                    if (sandboxLabel != null) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xFF143E55),
                              border: Border.all(
                                color: const Color(0xFF83ACBD),
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                sandboxLabel!,
                                key: const Key('store-confirmation-sandbox'),
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
