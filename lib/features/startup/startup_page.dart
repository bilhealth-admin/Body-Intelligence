import '../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';

import '../../app/environment/app_environment.dart';
import '../../app/services/recoverable_image_picker.dart';
import '../../data/database/database_provider.dart';
import '../commerce/providers/commerce_providers.dart';
import '../profile/providers/user_profile_provider.dart';
import '../cloud_platform/providers/cloud_sync_providers.dart';
import '../weight/providers/weight_provider.dart';
import '../auth/auth_five_locale_copy.dart';
import '../onboarding/domain/adult_eligibility.dart';
import 'premium_splash_experience.dart';

/// On a fresh installation, recover an already-consented account profile
/// before deciding that the user needs onboarding again. The attempt is
/// bounded so cloud availability can never recreate the old startup hang.
final startupCloudProfileRestoreProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, ownerId) async {
      if (!AppEnvironment.supabaseRuntimeReady ||
          Supabase.instance.client.auth.currentUser?.id != ownerId) {
        return false;
      }
      final database = ref.watch(databaseProvider);
      if (database.localOwnerId != ownerId) return false;
      bool ownerIsCurrent() =>
          ref.mounted &&
          identical(ref.read(databaseProvider), database) &&
          Supabase.instance.client.auth.currentUser?.id == ownerId;

      final repository = ref.read(userProfileRepositoryProvider);
      final existingProfile = await repository.getProfile();
      if (!ownerIsCurrent()) return false;
      if (existingProfile != null) return true;

      final binding = await ref.read(localDataAccountBindingProvider.future);
      if (!ownerIsCurrent() ||
          binding == null ||
          binding.requiresAccountResolution) {
        return false;
      }

      final restored = await ref
          .read(startupCloudProfileRestoreServiceProvider)
          .restore(ownerId);
      if (!restored || !ownerIsCurrent()) return false;
      final restoredProfile = await repository.getProfile();
      if (restoredProfile == null || !ownerIsCurrent()) return false;
      ref.invalidate(userProfileProvider);
      ref.invalidate(dailyCheckInDueProvider);
      await ref.read(userProfileProvider.future);
      if (!ownerIsCurrent()) return false;
      await ref.read(dailyCheckInDueProvider.future);
      return ownerIsCurrent();
    }, retry: (_, _) => null);

class StartupPage extends ConsumerStatefulWidget {
  const StartupPage({
    super.key,
    this.authClient,
    this.initialAuthSession,
    this.imagePickerResumeResolver,
    this.onStartupRedirect,
  });

  /// Optional authentication seam for deterministic widget tests.
  /// Production callers leave this null and use the initialized Supabase auth.
  final GoTrueClient? authClient;

  /// A native sign-in response can be authoritative before Android finishes
  /// persisting `currentSession`. The login route passes this short-lived
  /// handoff so startup cannot undo a successful provider sign-in during that
  /// storage window.
  final Session? initialAuthSession;

  /// Deterministic seam for startup widget tests. Production resolves the
  /// owner-bound Android lost-image intent and its entitlement in this page.
  final Future<String?> Function(String ownerScope)? imagePickerResumeResolver;

  /// The resolved startup destination, before navigation changes the stack.
  final void Function(String location, String? owner)? onStartupRedirect;

  @override
  ConsumerState<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends ConsumerState<StartupPage>
    with SingleTickerProviderStateMixin {
  // Native Android hands off immediately to Flutter's matching first frame.
  // Keep Flutter visible for one deliberate 2.3-second identity beat. Routing
  // still depends only on data readiness plus this bounded timer, never on the
  // decoder, so a playback failure cannot stall startup.
  static const splashDuration = bilSplashMinimumDisplayDuration;

  late final AnimationController controller;
  Timer? minimumDisplayTimer;
  Timer? authResolutionTimer;
  Timer? localOwnerResolutionTimer;
  bool localOwnerResolutionTimedOut = false;
  StreamSubscription<AuthState>? authSubscription;
  Session? authSession;
  bool authStateResolved = !AppEnvironment.cloudConfigured;
  bool minimumDisplayElapsed = false;
  String? readyLocation;
  bool redirectScheduled = false;
  bool retrying = false;
  bool imagePickerRecoveryResolving = false;
  bool imagePickerRecoveryResolved = false;
  String? imagePickerRecoveryOwnerScope;
  String? imagePickerRecoveryLocation;
  int imagePickerRecoveryGeneration = 0;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: splashDuration);
    unawaited(controller.forward());
    beginMinimumDisplayWindow();
    _beginAuthResolution();
  }

  void _beginAuthResolution() {
    if (widget.authClient == null && !AppEnvironment.supabaseRuntimeReady) {
      authStateResolved = true;
      authSession = null;
      return;
    }

    final auth = widget.authClient ?? Supabase.instance.client.auth;
    authSession = widget.initialAuthSession ?? auth.currentSession;
    if (authSession != null) {
      authStateResolved = true;
    }

    authSubscription = auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        final resolved =
            state.event == AuthChangeEvent.initialSession ||
            state.event == AuthChangeEvent.signedIn ||
            state.event == AuthChangeEvent.signedOut ||
            state.session != null;
        setState(() {
          // Do not let a transient null initialSession event erase the
          // verified native handoff. An explicit signedOut event is the only
          // authoritative clear operation.
          if (state.session != null ||
              state.event == AuthChangeEvent.signedOut) {
            authSession = state.session;
          }
          if (resolved) authStateResolved = true;
          readyLocation = null;
        });
      },
      onError: (Object _, StackTrace _) {
        if (!mounted) return;
        setState(() {
          authSession = auth.currentSession;
          authStateResolved = true;
          readyLocation = null;
        });
      },
    );

    // `initialSession` normally resolves immediately. This finite fallback keeps
    // startup from hanging if the auth stream is interrupted while offline.
    authResolutionTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || authStateResolved) return;
      setState(() {
        authSession = auth.currentSession;
        authStateResolved = true;
      });
    });
  }

  void beginMinimumDisplayWindow() {
    minimumDisplayTimer?.cancel();
    minimumDisplayElapsed = false;
    minimumDisplayTimer = Timer(splashDuration, () {
      if (!mounted) return;
      setState(() => minimumDisplayElapsed = true);
    });
  }

  @override
  void dispose() {
    minimumDisplayTimer?.cancel();
    authResolutionTimer?.cancel();
    localOwnerResolutionTimer?.cancel();
    unawaited(authSubscription?.cancel());
    controller.dispose();
    super.dispose();
  }

  void _redirectIfReady() {
    if (!minimumDisplayElapsed || readyLocation == null || redirectScheduled) {
      return;
    }
    redirectScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      redirectScheduled = false;
      // Auth and provider notifications may retire the previous route before
      // this callback runs. Only navigate to the still-current choice.
      final location = readyLocation;
      if (minimumDisplayElapsed && location != null) {
        widget.onStartupRedirect?.call(location, authSession?.user.id);
        context.go(location);
      }
    });
  }

  void _observeLocalOwnerResolution({required bool waiting}) {
    if (!waiting) {
      localOwnerResolutionTimer?.cancel();
      localOwnerResolutionTimer = null;
      localOwnerResolutionTimedOut = false;
      return;
    }
    if (localOwnerResolutionTimedOut) return;
    localOwnerResolutionTimer ??= Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => localOwnerResolutionTimedOut = true);
    });
  }

  void _beginImagePickerRecoveryResolution(String ownerScope) {
    if ((imagePickerRecoveryResolving || imagePickerRecoveryResolved) &&
        imagePickerRecoveryOwnerScope == ownerScope) {
      return;
    }
    imagePickerRecoveryGeneration += 1;
    final generation = imagePickerRecoveryGeneration;
    imagePickerRecoveryResolving = true;
    imagePickerRecoveryResolved = false;
    imagePickerRecoveryOwnerScope = ownerScope;
    imagePickerRecoveryLocation = null;
    // Start immediately so the bounded recovery runs inside the existing
    // splash window. The first await yields before any setState, so this is
    // safe even when startup providers resolve during build.
    unawaited(_resolveImagePickerRecovery(ownerScope, generation));
  }

  Future<void> _resolveImagePickerRecovery(
    String ownerScope,
    int generation,
  ) async {
    String? resumeLocation;
    try {
      final testResolver = widget.imagePickerResumeResolver;
      if (testResolver != null) {
        resumeLocation = await testResolver(
          ownerScope,
        ).timeout(const Duration(seconds: 2));
      } else {
        final picker = BilRecoverableImagePicker.instance;
        // Android recovery is a best-effort continuity feature. A stalled
        // plugin/platform-channel call must never hold the launch screen.
        final intent = await picker
            .pendingRecoveryForOwner(ownerScope)
            .timeout(const Duration(seconds: 2));
        if (intent != null) {
          var hasMealPhotoEntitlement = false;
          if (intent.purpose == BilImagePickerPurpose.mealPhoto) {
            try {
              // Paid Vision authority is server-owned and fail-closed. A lost
              // image never bypasses the same reservation threshold as a
              // normal meal-photo action.
              hasMealPhotoEntitlement = await ref
                  .read(aiBoostVisionAccessProvider.future)
                  .timeout(const Duration(seconds: 6));
            } on Object {
              hasMealPhotoEntitlement = false;
            }
          }
          final candidate = BilImagePickerResumePolicy.locationFor(
            intent.purpose,
            hasMealPhotoEntitlement: hasMealPhotoEntitlement,
          );
          if (candidate != null &&
              await picker.claimResume(
                intent: intent,
                ownerScope: ownerScope,
              )) {
            resumeLocation = candidate;
          }
        }
      }
    } on Object {
      // Picker recovery is a convenience layered over safe startup. Failure
      // falls back to the already-resolved app destination and never traps the
      // user on the splash screen.
    }
    if (!mounted ||
        generation != imagePickerRecoveryGeneration ||
        imagePickerRecoveryOwnerScope != ownerScope) {
      return;
    }
    setState(() {
      imagePickerRecoveryResolving = false;
      imagePickerRecoveryResolved = true;
      imagePickerRecoveryLocation = resumeLocation;
    });
  }

  void _resetImagePickerRecoveryResolution() {
    imagePickerRecoveryGeneration += 1;
    imagePickerRecoveryResolving = false;
    imagePickerRecoveryResolved = false;
    imagePickerRecoveryOwnerScope = null;
    imagePickerRecoveryLocation = null;
  }

  void retry({bool reopenLocalDatabase = false}) {
    readyLocation = null;
    _observeLocalOwnerResolution(waiting: false);
    controller.value = 1;
    beginMinimumDisplayWindow();
    setState(() => retrying = true);
    if (reopenLocalDatabase) {
      // LazyDatabase retains a failed native opener. Re-reading profile and
      // preferences alone would keep replaying that same failed Future.
      // Recreate the connection to the same owner-scoped file; no file, row
      // or encryption key is deleted, replaced or reset.
      ref.invalidate(databaseProvider);
      ref.invalidate(userProfileProvider);
      ref.invalidate(dailyCheckInDueProvider);
      ref.invalidate(forceOnboardingProvider);
      ref.invalidate(accountGatewayReviewedProvider);
      ref.invalidate(localDataAccountBindingProvider);
      ref.invalidate(cloudRuntimePreparationProvider);
    } else if (authSession?.user.id case final ownerId?) {
      // Local reads already succeeded. Reload only the failed cloud request;
      // refreshing its local prerequisites here starts then drops a second
      // restore before the replacement local reads settle.
      ref.invalidate(startupCloudProfileRestoreProvider(ownerId));
    }
    _resetImagePickerRecoveryResolution();
    // Preserve one complete loading frame before surfacing the result of the
    // new attempt. This prevents a stale AsyncError from flashing after the
    // tap, while a repeated failure still becomes visible and retryable.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => retrying = false);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final arabic =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ar';
    final profile = ref.watch(userProfileProvider);
    final checkInDue = ref.watch(dailyCheckInDueProvider);
    final forceOnboarding = ref.watch(forceOnboardingProvider);
    final accountGatewayReviewed = ref.watch(accountGatewayReviewedProvider);
    final localAccountBinding = ref.watch(localDataAccountBindingProvider);
    // Optional Premium cloud preparation must never block local-first startup.
    // It remains transport-locked until inbound merge is closed.
    ref.watch(cloudRuntimePreparationProvider);
    final signedInOwnerId = authSession?.user.id;
    final waitingForAuth = AppEnvironment.cloudConfigured && !authStateResolved;
    final requiresOwnerScope =
        widget.authClient != null || AppEnvironment.supabaseRuntimeReady;
    final localOwnerReady =
        !requiresOwnerScope ||
        ref.watch(databaseProvider).localOwnerId == signedInOwnerId;
    final bindingMissing =
        signedInOwnerId != null &&
        !localAccountBinding.isLoading &&
        !localAccountBinding.hasError &&
        localAccountBinding.value == null;
    _observeLocalOwnerResolution(
      waiting: !waitingForAuth && (!localOwnerReady || bindingMissing),
    );
    final localState = [
      profile,
      checkInDue,
      forceOnboarding,
      accountGatewayReviewed,
      localAccountBinding,
    ];
    final localStateReady =
        localOwnerReady &&
        !bindingMissing &&
        localState.every(
          (state) => state.hasValue && !state.isLoading && !state.hasError,
        );
    final shouldRestoreCloudProfile =
        signedInOwnerId != null &&
        localStateReady &&
        profile.value == null &&
        localAccountBinding.value?.requiresAccountResolution == false;
    final cloudProfileRestore = shouldRestoreCloudProfile
        ? ref.watch(startupCloudProfileRestoreProvider(signedInOwnerId))
        : const AsyncValue<bool>.data(false);
    final localError =
        localOwnerResolutionTimedOut ||
        (localOwnerReady && localState.any((state) => state.hasError));
    final error = localError || cloudProfileRestore.hasError;
    final showError = error && !retrying;
    final failure =
        profile.asError?.error ??
        checkInDue.asError?.error ??
        forceOnboarding.asError?.error ??
        accountGatewayReviewed.asError?.error ??
        localAccountBinding.asError?.error ??
        cloudProfileRestore.asError?.error;

    if (!waitingForAuth &&
        !error &&
        localStateReady &&
        cloudProfileRestore.hasValue &&
        !cloudProfileRestore.isLoading) {
      final user = profile.value;
      final signedIn = AppEnvironment.cloudConfigured && authSession != null;
      final needsAccountChoice =
          AppEnvironment.cloudConfigured &&
          !signedIn &&
          accountGatewayReviewed.value != true;
      final accountConflict =
          localAccountBinding.value?.requiresAccountResolution == true;
      String baseReadyLocation;
      if (accountConflict) {
        // This is now only a corruption/legacy fail-safe. Normal account
        // switching uses a separate local SQLite namespace per BIL account.
        baseReadyLocation = '/account-data-conflict';
      } else if (forceOnboarding.value == true) {
        baseReadyLocation = '/onboarding';
      } else if (user == null && cloudProfileRestore.value != true) {
        // A newly signed-in account owns a clean local database and must be
        // allowed to create its own profile instead of being sent back to the
        // sign-in gateway. Signed-out guest mode still starts at the gateway.
        baseReadyLocation = signedIn ? '/onboarding' : '/account-gateway';
      } else if (user != null && !BilAdultEligibility.isEligibleAge(user.age)) {
        // The production audience is adults only. Legacy local profiles keep
        // a calculated age rather than a full birth date, so they return to
        // the neutral date-of-birth gate instead of entering the product.
        baseReadyLocation = '/onboarding';
      } else if (needsAccountChoice) {
        baseReadyLocation = '/account-gateway';
      } else {
        baseReadyLocation = checkInDue.value == true
            ? '/daily-check-in'
            : '/dashboard';
      }

      final mayResumeProductJourney = const {
        '/dashboard',
        '/daily-check-in',
      }.contains(baseReadyLocation);
      if (mayResumeProductJourney) {
        final ownerScope = BilRecoverableImagePicker.ownerScopeForUserId(
          signedInOwnerId,
        );
        if (imagePickerRecoveryOwnerScope != ownerScope ||
            !imagePickerRecoveryResolved) {
          readyLocation = null;
          _beginImagePickerRecoveryResolution(ownerScope);
        } else {
          readyLocation = imagePickerRecoveryLocation ?? baseReadyLocation;
        }
      } else {
        // Account choice, conflict resolution and onboarding always outrank a
        // recovered media intent. The image stays quarantined until an
        // eligible owner reaches the product or explicitly reopens its flow.
        readyLocation = baseReadyLocation;
      }
      _redirectIfReady();
    } else {
      readyLocation = null;
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: bilLaunchBlue,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: bilLaunchBlue,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const PremiumSplashBackdrop(),
            Center(
              child: showError
                  ? _StartupError(
                      arabic: arabic,
                      cloudRecovery:
                          !localError && cloudProfileRestore.hasError,
                      supportCode: startupFailureSupportCode(
                        cloudRecovery: !localError,
                        error: failure,
                      ),
                      onRetry: () => retry(reopenLocalDatabase: localError),
                    )
                  : PremiumSplashExperience(controller: controller),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fixed categories only: never render a native message, path, owner or key.
@visibleForTesting
String startupFailureSupportCode({
  required bool cloudRecovery,
  required Object? error,
}) {
  final category = switch (error) {
    TimeoutException() => 'TIMEOUT',
    MissingPluginException() => 'BRIDGE',
    PlatformException(code: 'health_backup_exclusion_failed') ||
    PlatformException(code: 'health_backup_exclusion_unverified') => 'PRIVACY',
    PlatformException(code: 'system_crypto_failed') => 'CRYPTO',
    PlatformException() => 'PLATFORM',
    FormatException() => 'FORMAT',
    _ => 'UNAVAILABLE',
  };
  return 'BIL-S-${cloudRecovery ? 'CLOUD' : 'LOCAL'}-$category';
}

class _StartupError extends StatelessWidget {
  const _StartupError({
    required this.arabic,
    required this.cloudRecovery,
    required this.supportCode,
    required this.onRetry,
  });
  final bool arabic;
  final bool cloudRecovery;
  final String supportCode;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .92),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0x1F0B2946)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x140B2946),
                    blurRadius: 36,
                    offset: Offset(0, 16),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 32,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.storage_outlined,
                      size: 52,
                      color: Color(0xFF0877D1),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      authFiveLocaleTextFor(
                        arabicLocaleCode(context, arabic),
                        cloudRecovery
                            ? 'Your cloud data could not be restored'
                            : 'Your local data could not be opened',
                        cloudRecovery
                            ? 'تعذّرت استعادة بياناتك السحابية'
                            : 'تعذّر فتح بياناتك المحلية',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: const Color(0xFF0B2946),
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      authFiveLocaleTextFor(
                        arabicLocaleCode(context, arabic),
                        'Nothing was deleted or uploaded. You can retry safely.',
                        'لم يتم حذف أي شيء أو رفعه. يمكنك المحاولة مرة أخرى بأمان.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF526779),
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      supportCode,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF526779),
                      ),
                    ),
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const BilNavigationFeedback(
                        child: Icon(Icons.refresh),
                      ),
                      label: Text(
                        authFiveLocaleTextFor(
                          arabicLocaleCode(context, arabic),
                          'Try again',
                          'حاول مرة أخرى',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
