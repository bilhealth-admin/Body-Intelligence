import 'shared/widgets/bil_navigation_feedback.dart';
import 'features/community/presentation/community_attention_scope.dart';
import 'features/commerce/presentation/app_purchase_coordinator.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:country_picker/country_picker.dart';
import 'package:app_links/app_links.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/environment/app_environment.dart';
import 'app/analytics/bil_incoming_link_controller.dart';
import 'app/analytics/bil_launch_event.dart';
import 'app/analytics/bil_local_launch_preview_runtime.dart';
import 'app/localization/app_localizations.dart';
import 'app/localization/bil_locale_policy.dart';
import 'app/router/app_router.dart';
import 'app/services/app_resume_dashboard_coordinator.dart';
import 'app/services/app_observability.dart';
import 'app/services/app_settings_provider.dart';
import 'app/services/health_storage_privacy.dart';
import 'app/services/recoverable_image_picker.dart';
import 'app/services/wearable_diary_phone_provider.dart';
import 'features/ads/presentation/ad_runtime_bootstrap.dart';
import 'features/commerce/providers/commerce_providers.dart';
import 'features/cloud_platform/presentation/cloud_auto_sync_coordinator.dart';
import 'features/dashboard/today_home_widget.dart';
import 'features/global_platform/wearables/diary/wearable_diary_controls.dart';
import 'features/community/services/community_owner_http_client.dart';
import 'features/auth/apple_credential_lifecycle.dart';
import 'features/auth/bil_auth_callback_controller.dart';
import 'features/auth/native_facebook_oauth.dart';
import 'features/auth/oauth_browser_return.dart';
import 'features/notifications/services/conditional_meal_reminder_coordinator.dart';
import 'features/notifications/services/inactivity_reminder_coordinator.dart';
import 'features/notifications/presentation/ai_coach_reset_notice_coordinator.dart';
import 'features/notifications/presentation/community_push_registration_coordinator.dart';
import 'features/recipe_import/domain/recipe_share_link.dart';
import 'features/security/app_lock/app_lock_scope.dart';
import 'features/startup/premium_splash_experience.dart';
import 'app/theme/bil_flagship_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // iOS orientation support is owned by Info.plist: iPhone stays portrait,
  // while iPad supports all four orientations for multitasking and Stage
  // Manager. Do not override that native per-device contract at runtime.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppObservability.crashes.record(
      details.exception,
      details.stack ?? StackTrace.current,
    );
  };

  ui.PlatformDispatcher.instance.onError = (error, stack) {
    assert(() {
      FlutterError.dumpErrorToConsole(
        FlutterErrorDetails(exception: error, stack: stack),
      );
      return true;
    }());
    AppObservability.crashes.record(error, stack);
    return true;
  };

  // Submit Flutter's first frame immediately so Android never holds its
  // native starting window while a branding asset is decoded. The motion
  // splash owns the deliberate launch duration; this decode is only a
  // best-effort fallback and therefore belongs after the first frame.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_predecodeLaunchWordmark());
    unawaited(BilRecoverableImagePicker.instance.recoverAtStartup());
  });
  runApp(const ProviderScope(child: _BILBootstrap()));
}

Future<void> _configureAndroidWindow() async {
  try {
    // Keep the explicit edge-to-edge opt-in and all four orientations. Send
    // both requests without letting either platform reply delay startup.
    await Future.wait<void>([
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
      SystemChrome.setPreferredOrientations(DeviceOrientation.values),
    ], eagerError: true);
  } catch (error) {
    AppObservability.logger.record(
      AppLogLevel.warning,
      'android_window_setup_failed',
      attributes: {'errorType': error.runtimeType.toString()},
    );
  }
}

Future<void> _predecodeLaunchWordmark() async {
  try {
    final data = await rootBundle.load(
      'assets/branding/bil_splash_identity.png',
    );
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 864,
      targetHeight: 864,
    );
    try {
      bilPredecodedLaunchWordmark = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } catch (error, stack) {
    // The Flutter widget retains an AssetImage fallback. A branding decode
    // issue must never prevent local-first startup.
    AppObservability.crashes.record(error, stack);
  }
}

class _BILBootstrap extends StatefulWidget {
  const _BILBootstrap({
    this.healthStoragePrivacy,
    this.cloudConfigured,
    this.readyChild,
  });

  final BilHealthStoragePrivacy? healthStoragePrivacy;
  final bool? cloudConfigured;
  final Widget? readyChild;

  @override
  State<_BILBootstrap> createState() => _BILBootstrapState();
}

class _BILBootstrapState extends State<_BILBootstrap> {
  late bool ready;
  BilHealthStoragePrivacy get _healthStoragePrivacy =>
      widget.healthStoragePrivacy ?? BilHealthStoragePrivacy.instance;
  bool get _cloudConfigured =>
      widget.cloudConfigured ?? AppEnvironment.cloudConfigured;
  Object? failure;
  bool _healthStorageFailure = false;
  bool nativeLaunchDismissed = false;
  Future<void>? _cloudInitializationFuture;

  @override
  void initState() {
    super.initState();
    ready = !_cloudConfigured && !_healthStoragePrivacy.requiresProtection;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_configureAndroidWindow());
    }
    // Defer cloud and storage protection until Flutter submits its first
    // frame. On a standalone Android install SharedPreferences/AppLinks setup
    // can be substantially slower than it is under `flutter run`; invoking it
    // here synchronously kept Android's plain-blue starting window above an
    // otherwise-ready Flutter tree. The first post-frame callback is the
    // authoritative boundary: Android can remove its starting window before
    // cloud session recovery begins.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _dismissNativeLaunch();
      if (!ready) unawaited(_initializeCloud());
    });
  }

  Future<void> _initializeCloud() async {
    setState(() {
      failure = null;
      _healthStorageFailure = false;
    });
    if (_healthStoragePrivacy.requiresProtection) {
      try {
        await _healthStoragePrivacy.ensureProtected();
      } catch (error, stack) {
        AppObservability.crashes.record(error, stack);
        if (mounted) {
          setState(() {
            failure = error;
            _healthStorageFailure = true;
          });
        }
        return; // Do not mount writers, auth/preferences or health UI yet.
      }
      if (!mounted) return;
    }
    if (!_cloudConfigured) {
      if (mounted) setState(() => ready = true);
      return;
    }
    // Supabase creates its client synchronously before its first await, while
    // restoring SharedPreferences/auth can take much longer on a freshly
    // installed APK. Let the local-first router run as soon as that client
    // exists; StartupPage listens for the authoritative initialSession while
    // restoration continues in parallel.
    final cloudInitialization = Supabase.initialize(
      url: AppEnvironment.supabaseUrl,
      publishableKey: AppEnvironment.supabaseAnonKey,
      httpClient: CommunityOwnerHttpClient(http.Client()),
      // BILLinkBootstrap is the single owner of initial/deferred app links.
      // A second AppLinks observer inside Supabase delayed Android startup
      // and could consume the initial auth link before the allow-list router.
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    // Keep the initialization future available to the link bootstrap. The
    // client object exists synchronously, but its PKCE verifier/session
    // storage is not ready until this future completes.
    _cloudInitializationFuture = cloudInitialization;
    if (mounted) setState(() => ready = true);
    try {
      await cloudInitialization;
    } catch (error, stack) {
      AppObservability.crashes.record(error, stack);
      // Local data, onboarding and the dashboard remain usable. Cloud actions
      // fail closed through their runtime/auth/consent gates rather than
      // trapping the complete application on its splash screen.
      if (mounted) setState(() => failure = error);
    }
  }

  void _dismissNativeLaunch() {
    if (nativeLaunchDismissed) return;
    nativeLaunchDismissed = true;
    unawaited(
      const MethodChannel(
        'bil/launch',
      ).invokeMethod<void>('ready').catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ready) {
      if (widget.readyChild != null) return widget.readyChild!;
      return BilMobileUmpBootstrap(
        child: _BILLinkBootstrap(
          cloudInitialization: _cloudInitializationFuture,
          child: const BILApp(),
        ),
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087FCE),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: bilLaunchBlue,
      ),
      home: Builder(
        // Bootstrap itself sits above this temporary MaterialApp. Read the
        // reviewed retry copy from the app's localized descendant instead.
        builder: (localizedContext) => Scaffold(
          backgroundColor: bilLaunchBlue,
          body: Stack(
            fit: StackFit.expand,
            children: [
              const BilStartupLoadingSurface(),
              if (failure != null)
                SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _healthStorageFailure
                                ? (Localizations.localeOf(
                                            localizedContext,
                                          ).languageCode ==
                                          'ar'
                                      ? 'تعذر تأكيد حماية بيانات الصحة من النسخ الاحتياطي. لم تتغير بياناتك. أعد المحاولة.'
                                      : 'Health data backup protection could not be verified. Your data has not changed. Please retry.')
                                : 'تعذر الاتصال الآمن بالخدمة السحابية. لم تتغير بياناتك.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _initializeCloud,
                            icon: const BilNavigationFeedback(
                              child: Icon(Icons.refresh_rounded),
                            ),
                            label: Text(
                              localizedContext.strings.text('Try again'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Exercises the real bootstrap state and native privacy gate without starting
/// Supabase, ads, or the application writers during a widget test.
@visibleForTesting
Widget bilBootstrapForTesting({
  required BilHealthStoragePrivacy healthStoragePrivacy,
  required Widget readyChild,
}) => _BILBootstrap(
  healthStoragePrivacy: healthStoragePrivacy,
  cloudConfigured: false,
  readyChild: readyChild,
);

class _BILLinkBootstrap extends StatefulWidget {
  const _BILLinkBootstrap({required this.child, this.cloudInitialization});

  final Widget child;
  final Future<void>? cloudInitialization;

  @override
  State<_BILLinkBootstrap> createState() => _BILLinkBootstrapState();
}

class _BILLinkBootstrapState extends State<_BILLinkBootstrap> {
  late final BilIncomingLinkController _controller;
  late final BilAuthCallbackController _authController;
  late final BilFacebookOAuthCallbackOwner _facebookOAuthOwner;
  late final BilSerialUriDispatcher _uriDispatcher;
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    _controller = BilIncomingLinkController(
      analytics: const DisabledBilLaunchAnalyticsSink(),
      navigate: AppRouter.openExternalRoute,
      clock: DateTime.now,
    );
    _authController = BilAuthCallbackController(
      resolve: (uri) async {
        // A cold Android return can arrive before Supabase has finished
        // preparing SharedPreferences and the PKCE verifier store.
        await widget.cloudInitialization;
        await dismissIosOAuthBrowserAfterCallback();
        await Supabase.instance.client.auth.getSessionFromUrl(uri);
      },
      navigate: AppRouter.router.go,
      onError: (error, _) {
        AppObservability.logger.record(
          AppLogLevel.warning,
          'native_auth_callback_failed',
          attributes: {
            'errorType': error.runtimeType.toString(),
            'reason': BilNativeFacebookOAuth.safeCallbackErrorReason(error),
          },
        );
      },
    );
    _facebookOAuthOwner = BilNativeFacebookOAuth.attachCallbackOwner(
      _authController.completeNativeCallback,
    );
    _uriDispatcher = BilSerialUriDispatcher(
      handle: _handleIncomingUri,
      onError: (error, _) {
        AppObservability.logger.record(
          AppLogLevel.warning,
          'incoming_link_handler_failed',
          attributes: {'errorType': error.runtimeType.toString()},
        );
      },
    );
    AppRouter.nativeAuthCallbackRetry = _authController.retryLastFailed;
    _bind();
  }

  void _bind() {
    final appLinks = AppLinks();
    // Subscribe synchronously so a return from native consent/browser UI
    // cannot arrive in the gap created by an awaited initial-link read.
    _linkSubscription = appLinks.uriLinkStream.listen(
      _uriDispatcher.add,
      onError: (Object error, StackTrace _) {
        AppObservability.logger.record(
          AppLogLevel.warning,
          'incoming_link_stream_failed',
          attributes: {'errorType': error.runtimeType.toString()},
        );
      },
    );
    // Android can launch a stopped BIL process directly from the Google
    // browser return. Keep the stream attached first, then consume the
    // initial URI as a second, deduplicated delivery path.
    unawaited(_consumeInitialLink(appLinks));
  }

  Future<void> _consumeInitialLink(AppLinks appLinks) async {
    try {
      final initial = await appLinks.getInitialLink();
      if (initial != null) _uriDispatcher.add(initial);
    } on Object catch (error, stackTrace) {
      AppObservability.logger.record(
        AppLogLevel.warning,
        'incoming_initial_link_failed',
        attributes: {
          'errorType': error.runtimeType.toString(),
          'stackType': stackTrace.runtimeType.toString(),
        },
      );
    }
  }

  Future<void> _handleIncomingUri(Uri uri) async {
    if (await _authController.handle(uri)) return;
    final recipeConfiguration = RecipeShareConfiguration.current;
    if (recipeConfiguration != null) {
      final sharedRecipe = RecipeShareLink.parse(uri, recipeConfiguration);
      if (sharedRecipe != null) {
        // Never send a recipe capability through the generic route analytics,
        // logger, or a GoRouter path. Startup keeps the actual return stack.
        await widget.cloudInitialization;
        if (mounted) AppRouter.openRecipeShare(sharedRecipe);
        return;
      }
    }
    await _controller.handle(uri);
  }

  @override
  void dispose() {
    _facebookOAuthOwner.dispose();
    unawaited(_linkSubscription?.cancel());
    unawaited(_uriDispatcher.dispose());
    unawaited(_controller.dispose());
    AppRouter.nativeAuthCallbackRetry = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class BILApp extends ConsumerWidget {
  const BILApp({super.key, this.locale, this.themeMode});

  final Locale? locale;
  final ThemeMode? themeMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final launchPreview = bilLocalLaunchPreviewSupported
        ? ref.watch(bilLocalLaunchPreviewProvider)
        : null;
    final selectedLocale =
        locale ?? BilLocalePolicy.localeFromTag(settings.localeCode);
    // Legacy copy helpers without a BuildContext must observe the selected
    // exact locale during the same build, rather than waiting for the async
    // localization delegate to update its compatibility bridge.
    AppLocalizations.activate(selectedLocale);
    final selectedThemeMode =
        themeMode ??
        switch (settings.themeMode) {
          'dark' => ThemeMode.dark,
          'light' => ThemeMode.light,
          'system' => ThemeMode.system,
          // Legacy or malformed values must never re-link the app palette to
          // the operating system. The user explicitly chooses Daylight or
          // Night mode; unknown values safely migrate to Daylight.
          _ => ThemeMode.light,
        };

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) =>
          AppLocalizations.of(context).get('app_title'),
      locale: selectedLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localeResolutionCallback: (deviceLocale, supported) {
        if (locale != null) return locale;
        final tag = BilLocalePolicy.canonicalTag(selectedLocale);
        return supported.firstWhere(
          (candidate) => BilLocalePolicy.canonicalTag(candidate) == tag,
          orElse: () {
            final languageMatches = supported
                .where(
                  (candidate) =>
                      candidate.languageCode == selectedLocale.languageCode,
                )
                .toList(growable: false);
            return languageMatches.length == 1
                ? languageMatches.single
                : const Locale('en');
          },
        );
      },
      localizationsDelegates: const [
        AppLocalizations.delegate,
        CountryLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: selectedThemeMode,
      theme: BilFlagshipTheme.light(
        highContrast: settings.highContrast,
        isArabic: selectedLocale.languageCode.toLowerCase() == 'ar',
      ),
      darkTheme: BilFlagshipTheme.dark(
        highContrast: settings.highContrast,
        isArabic: selectedLocale.languageCode.toLowerCase() == 'ar',
      ),
      builder: (context, child) {
        final content = settings.reduceMotion
            ? MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child ?? const SizedBox.shrink(),
              )
            : child ?? const SizedBox.shrink();
        return GestureDetector(
          key: const Key('app-keyboard-dismiss-region'),
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: NotificationListener<ScrollStartNotification>(
            onNotification: (notification) {
              if (notification.dragDetails != null) {
                FocusManager.instance.primaryFocus?.unfocus();
              }
              return false;
            },
            child: CommunityPushRegistrationCoordinator(
              child: AiCoachResetNoticeCoordinator(
                child: CloudAutoSyncCoordinator(
                  child: ConditionalMealReminderCoordinator(
                    child: InactivityReminderCoordinator(
                      child: BilAppleCredentialLifecycleCoordinator(
                        child: AppResumeDashboardCoordinator(
                          onMeaningfulResume: () {
                            launchPreview?.qualifiedForegroundVisit();
                            // Resume is not a cold launch. Retain the active route,
                            // theme, locale and draft while refreshing server truth.
                            // Re-entering startup here raced restored iOS metrics.
                            ref.invalidate(verifiedSubscriptionStateProvider);
                            unawaited(
                              ref.read(wearableDiaryPhoneProvider).drain(),
                            );
                            ref
                                .read(aiCoachUsageRefreshProvider.notifier)
                                .requestAuthoritativeReload();
                          },
                          child: AppLockScope(
                            bindExternalContentGate:
                                AppRouter.bindExternalContentGate,
                            child: Semantics(
                              container: true,
                              label: AppLocalizations.of(
                                context,
                              ).get('app_title'),
                              child: AppPurchaseCoordinator(
                                child: TodayHomeWidgetCoordinator(
                                  locale: selectedLocale,
                                  child: WearableDiaryRuntime(
                                    child: CommunityAttentionScope(
                                      child: content,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      routerConfig: AppRouter.router,
    );
  }
}
