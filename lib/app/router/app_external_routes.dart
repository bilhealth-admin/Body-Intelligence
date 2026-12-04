part of 'app_router.dart';

abstract final class _AppExternalRoutes {
  static GoRouter get router => AppRouter.router;

  static RecipeShareLink? _waitingRecipeShare;
  static void Function(VoidCallback)? _externalContentGate;
  static CommunityPushTapAuthority? _pushTapAuthority;

  static GoTrueClient? get _notificationAuth =>
      AppEnvironment.supabaseRuntimeReady
      ? Supabase.instance.client.auth
      : null;

  static final BilCommunityNotificationStartupGate _communityNotificationGate =
      BilCommunityNotificationStartupGate(
        router: router,
        readOwner: () => _notificationAuth?.currentUser?.id,
        ownerEvents: () {
          final auth = _notificationAuth;
          if (auth == null) {
            return const Stream<BilNotificationOwnerEvent>.empty();
          }
          return auth.onAuthStateChange.map(
            (event) => (
              owner: communityOwnerEventSession(
                event,
                auth.currentSession,
              )?.user.id,
              initial: event.event == AuthChangeEvent.initialSession,
            ),
          );
        },
        navigate: (route, owner, {required coldHome}) =>
            _openExternalContent(() {
              if (_communityNotificationGate.canNavigateFor(owner)) {
                BilExternalRouteNavigator(
                  router,
                ).open(route, coldCommunityTap: coldHome);
              }
            }),
        verifyAndNavigate: (outboxId, owner, {required coldHome}) =>
            _openExternalContent(() {
              bool canOpen() =>
                  _communityNotificationGate.canNavigateFor(owner);
              if (!canOpen() || !AppEnvironment.pushConfigured) return;
              final client = Supabase.instance.client;
              if (!identical(_pushTapAuthority?.client, client)) {
                _pushTapAuthority = CommunityPushTapAuthority(client);
              }
              unawaited(
                _pushTapAuthority!.open(
                  outboxId: outboxId,
                  owner: owner,
                  visitIsCurrent: canOpen,
                  onUnavailable: () {
                    final context = bilAppNavigatorKey.currentContext;
                    if (!canOpen() || context == null || !context.mounted) {
                      return;
                    }
                    final lock = ProviderScope.containerOf(
                      context,
                      listen: false,
                    ).read(appLockControllerProvider);
                    if (!lock.blocksContent) {
                      showCommunityPushTapUnavailable(context);
                    }
                  },
                  navigate: (route) => _openExternalContent(() {
                    if (canOpen()) {
                      BilExternalRouteNavigator(
                        router,
                      ).open(route, coldCommunityTap: coldHome);
                    }
                  }),
                ),
              );
            }),
      );

  static VoidCallback bindExternalContentGate(
    void Function(VoidCallback) gate,
  ) {
    _externalContentGate = gate;
    return () {
      if (identical(_externalContentGate, gate)) _externalContentGate = null;
    };
  }

  static void openNotificationRoute(String route) {
    if (!BilCommunityNotificationStartupGate.handles(route)) {
      AppRouter.openExternalRoute(route);
      return;
    }
    if (AppEnvironment.communityConfigured) {
      _communityNotificationGate.open(route);
    }
  }

  static void openVerifiedCommunityNotification(String outboxId) {
    if (AppEnvironment.pushConfigured) {
      _communityNotificationGate.openVerified(outboxId);
    }
  }

  static void openRecipeShare(RecipeShareLink link) {
    if (RecipeShareConfiguration.current == null) return;
    _openExternalContent(() => _openRecipeShare(link));
  }

  static void _openExternalContent(VoidCallback open) {
    final gate = _externalContentGate;
    if (gate == null) {
      open();
    } else {
      gate(open);
    }
  }

  static void _openRecipeShare(RecipeShareLink link) {
    final navigation = router.routerDelegate;
    final configuration = navigation.currentConfiguration;
    if (configuration.matches.isEmpty || configuration.uri.path == '/startup') {
      if (_waitingRecipeShare == null) {
        navigation.addListener(_openWaitingRecipeShare);
      }
      _waitingRecipeShare = link;
      return;
    }
    final top = configuration.lastOrNull;
    final visible = top is ImperativeRouteMatch ? top.matches : configuration;
    if (visible.uri.path == RecipeShareLink.pagePath) {
      final previous = visible.extra;
      if (previous is RecipeShareLink && previous.token == link.token) return;
      router.pushReplacement(RecipeShareLink.pagePath, extra: link);
    } else {
      router.push(RecipeShareLink.pagePath, extra: link);
    }
  }

  static void _openWaitingRecipeShare() {
    final navigation = AppRouter.router.routerDelegate;
    final configuration = navigation.currentConfiguration;
    if (configuration.matches.isEmpty || configuration.uri.path == '/startup') {
      return;
    }
    navigation.removeListener(_openWaitingRecipeShare);
    final link = _waitingRecipeShare;
    _waitingRecipeShare = null;
    if (link != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppRouter.openRecipeShare(link),
      );
    }
  }
}
