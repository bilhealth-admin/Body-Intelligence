part of 'community_hub_page.dart';

CircleManagementController _newCircleManagementController(
  _CommunityProfileVisit visit,
  CircleManagementGatewayFactory? factory, {
  String? circleSlug,
}) => CircleManagementController(
  gateway:
      factory?.call(
        visit.repository,
        visit.isCurrent,
        visit.changes,
        circleSlug,
      ) ??
      RepositoryCircleManagementGateway(
        repository: visit.repository,
        isCurrentVisit: visit.isCurrent,
        ownerChanges: visit.changes,
        circleSlug: circleSlug,
      ),
);

/// One list/detail visit keeps its original account, repository and circle.
/// The event payload also invalidates a queued A -> B -> A transition.
class _CommunityCircleOwnerScope {
  _CommunityCircleOwnerScope({
    required this.repository,
    required this.target,
    required this.currentVisit,
    required this.onInvalidated,
    this.parentIsCurrent,
    this.parentChanges,
  }) : ownerId = _communityDraftOwnerId(repository) {
    final auth = repository.communitySocialClient.auth;
    var deliveredOwner = auth.currentUser?.id;
    _auth = auth.onAuthStateChange.listen(
      (state) {
        final sdkOwner = auth.currentUser?.id;
        final next = communityOwnerEventSession(
          state,
          auth.currentSession,
        )?.user.id;
        // With no bound owner there is nothing to retire yet. Keep watching
        // in case the session is restored after this page is mounted.
        if (ownerId == null && next == null && sdkOwner == null) return;
        final changed = next != deliveredOwner;
        deliveredOwner = next;
        if (changed || !isCurrent) _cancel();
      },
      onError: (Object _, StackTrace _) {
        // A refresh transport error alone does not establish another account.
      },
    );
    parentChanges?.addListener(_parentChanged);
  }

  final CommunityRepository repository;
  final String target;
  final String? ownerId;
  final ValueGetter<bool> currentVisit;
  final VoidCallback onInvalidated;
  final ValueGetter<bool>? parentIsCurrent;
  final Listenable? parentChanges;
  final ValueNotifier<int> changes = ValueNotifier(0);
  StreamSubscription<AuthState>? _auth;
  bool _cancelled = false;
  bool _disposeRequested = false;
  bool _signalScheduled = false;
  bool _signalDisposed = false;

  bool get isCurrent =>
      !_cancelled &&
      !_disposeRequested &&
      currentVisit() &&
      ownerId != null &&
      _communityDraftOwnerId(repository) == ownerId &&
      (parentIsCurrent?.call() ?? true);

  void _parentChanged() {
    if (parentIsCurrent?.call() == false) _cancel();
  }

  void _cancel({bool dispose = false}) {
    final wasCancelled = _cancelled;
    _cancelled = true;
    _disposeRequested = _disposeRequested || dispose;
    unawaited(_auth?.cancel());
    _auth = null;
    parentChanges?.removeListener(_parentChanged);
    if (_signalDisposed || _signalScheduled || (wasCancelled && !dispose)) {
      return;
    }
    _signalScheduled = true;
    // A parent replacement can happen during build. Checks cancel immediately;
    // modal routes are notified after that synchronous frame work finishes.
    scheduleMicrotask(() {
      _signalScheduled = false;
      if (_signalDisposed) return;
      changes.value++;
      if (!_disposeRequested && currentVisit()) onInvalidated();
      if (_disposeRequested) {
        _signalDisposed = true;
        changes.dispose();
      }
    });
  }

  void dispose() => _cancel(dispose: true);

  _CommunityProfileVisit? capture() {
    if (!isCurrent) return null;
    // Existing post tiles and their detail routes accept this captured visit.
    // Reusing it keeps their reaction/save/dialog guards intact for Circles.
    return _CommunityProfileVisit(
      repository: repository,
      ownerId: ownerId!,
      targetId: target,
      isCurrent: () => isCurrent,
      changes: changes,
    );
  }
}

class _CommunityCircleUnavailableVisit extends StatelessWidget {
  const _CommunityCircleUnavailableVisit({
    required this.accountChanged,
    this.onReload,
    this.detail = false,
  });

  final bool accountChanged;
  final VoidCallback? onReload;
  final bool detail;

  @override
  Widget build(BuildContext context) {
    final navigator = Navigator.maybeOf(context);
    final router = GoRouter.maybeOf(context);
    final canReturn = navigator?.canPop() == true || router != null;
    return Center(
      key: const Key('community-profile-owner-changed'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              accountChanged
                  ? communityText(
                      context,
                      'Your account changed. Return to Community to continue.',
                      'تغير الحساب. ارجع إلى المجتمع للمتابعة.',
                    )
                  : communityText(
                      context,
                      'Sign in to view your circles.',
                      'سجّل الدخول لعرض دوائرك.',
                    ),
              textAlign: TextAlign.center,
            ),
            if (onReload != null) ...[
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('community-circle-reload-visit'),
                onPressed: onReload,
                child: Text(
                  communityText(context, 'Reload circles', 'أعد تحميل الدوائر'),
                ),
              ),
            ],
            if (canReturn)
              TextButton(
                key: const Key('community-circle-return-visit'),
                onPressed: () {
                  if (navigator?.canPop() == true) {
                    navigator!.pop();
                  } else {
                    router?.go('/community');
                  }
                },
                child: Text(
                  detail
                      ? communityText(
                          context,
                          'Back to circles',
                          'العودة إلى الدوائر',
                        )
                      : communityText(
                          context,
                          'Return to Community',
                          'العودة إلى المجتمع',
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _composeFromCircle(
  BuildContext context,
  _CommunityProfileVisit visit,
  String slug,
  Future<void> Function(String) compose,
) async {
  try {
    await visit.run(() async {
      visit.check();
      await compose(slug);
      visit.check();
    });
  } on CommunityOwnerOperationCancelled {
    // An old callback cannot acquire a later owner, repository or circle.
  } on Object {
    if (context.mounted && visit.isCurrent()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            communityText(
              context,
              'Could not update this circle safely. Try again.',
              'تعذر تحديث هذه الدائرة بأمان. حاول مجددًا.',
            ),
          ),
        ),
      );
    }
  }
}
