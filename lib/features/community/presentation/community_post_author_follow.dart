part of 'community_hub_page.dart';

typedef _PostFollowAuthor = ({String viewer, String author});

final _visiblePostAuthorFollows =
    Expando<Map<_PostFollowAuthor, _PostAuthorFollowRead>>();

class _CommunityPostAuthorFollow extends StatefulWidget {
  const _CommunityPostAuthorFollow({
    required this.post,
    required this.repository,
    required this.enabled,
    this.initialProfile,
    this.ownerIsCurrent,
    this.onChanged,
    this.onProfileChanged,
  });

  final CommunityPost post;
  final CommunityRepository repository;
  final bool enabled;
  final CommunityProfileOverview? initialProfile;
  final ValueGetter<bool>? ownerIsCurrent;
  final VoidCallback? onChanged;
  final ValueChanged<CommunityProfileOverview>? onProfileChanged;

  @override
  State<_CommunityPostAuthorFollow> createState() =>
      _CommunityPostAuthorFollowState();
}

class _CommunityPostAuthorFollowState
    extends State<_CommunityPostAuthorFollow> {
  _PostAuthorFollowRead? _binding;

  bool get _canShow =>
      widget.enabled &&
      widget.post.moderationStatus == CommunityPostModerationStatus.approved &&
      widget.repository.useServerCommunityReferenceParity &&
      (widget.ownerIsCurrent?.call() ?? true);

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant _CommunityPostAuthorFollow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
    final binding = _binding;
    final updated = widget.initialProfile;
    if (binding == null ||
        updated == null ||
        updated.userId != binding.key.author ||
        identical(oldWidget.initialProfile, updated)) {
      return;
    }
    scheduleMicrotask(() {
      if (!mounted ||
          !identical(_binding, binding) ||
          !identical(widget.initialProfile, updated)) {
        return;
      }
      binding.syncProfile(updated);
    });
  }

  void _bind() {
    final repository = widget.repository;
    final viewer = _canShow ? _communityDraftOwnerId(repository) : null;
    final author = widget.post.authorId;
    final key = viewer == null || viewer == author
        ? null
        : (viewer: viewer, author: author);
    if (key != null &&
        identical(_binding?.repository, repository) &&
        _binding?.key == key) {
      return;
    }
    _binding?.release();
    _binding = null;
    if (key == null) return;
    final visible = _visiblePostAuthorFollows[repository] ??= {};
    final binding = visible.putIfAbsent(
      key,
      () => _PostAuthorFollowRead(repository, key),
    );
    binding.retain(widget.initialProfile);
    _binding = binding;
  }

  Future<void> _toggle(_PostAuthorFollowRead binding) async {
    final postId = widget.post.id;
    final ownerIsCurrent = widget.ownerIsCurrent;
    bool visitIsCurrent() =>
        mounted &&
        identical(_binding, binding) &&
        widget.post.id == postId &&
        _canShow &&
        (ownerIsCurrent?.call() ?? true);

    try {
      final refreshed = await binding.toggle(visitIsCurrent);
      if (refreshed != null && visitIsCurrent() && binding.ownerIsCurrent) {
        widget.onProfileChanged?.call(refreshed);
        if (visitIsCurrent()) widget.onChanged?.call();
      }
    } on CommunityOwnerOperationCancelled {
      // The action belongs to the original visit.
    } catch (_) {
      if (!mounted || !visitIsCurrent() || !binding.ownerIsCurrent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            communityText(
              context,
              'Could not update follow state.',
              'تعذر تحديث حالة المتابعة.',
            ),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _binding?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final binding = _binding;
    if (!_canShow || binding == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: binding,
      builder: (context, _) {
        final profile = binding.profile;
        if (profile == null || !binding.ownerIsCurrent) {
          return const SizedBox.shrink();
        }
        final theme = Theme.of(context);
        return TextButton(
          key: Key('community-post-follow-${widget.post.id}'),
          onPressed: binding.busy ? null : () => _toggle(binding),
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.primary,
            textStyle: theme.textTheme.labelMedium,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            profile.viewerFollows
                ? communityText(context, 'Following', 'يتابع')
                : communityText(context, 'Follow', 'متابعة'),
          ),
        );
      },
    );
  }
}

/// Visible cards share one authoritative read and one in-flight mutation per
/// author. Releasing the last card also releases its per-viewer projection.
class _PostAuthorFollowRead extends ChangeNotifier {
  _PostAuthorFollowRead(this.repository, this.key);

  final CommunityRepository repository;
  final _PostFollowAuthor key;
  CommunityProfileOverview? profile;
  bool _changing = false;
  bool _refreshing = false;
  int _visibleCards = 0;
  int _projectionRevision = 0;

  bool get busy => _changing || _refreshing;

  bool get ownerIsCurrent =>
      _visibleCards > 0 && _communityDraftOwnerId(repository) == key.viewer;

  void retain(CommunityProfileOverview? initialProfile) {
    if (++_visibleCards != 1) return;
    if (initialProfile != null && initialProfile.userId == key.author) {
      profile = _visibleFollow(initialProfile);
    } else {
      unawaited(_load());
    }
  }

  void release() {
    if (--_visibleCards != 0) return;
    _visiblePostAuthorFollows[repository]?.remove(key);
    dispose();
  }

  void syncProfile(CommunityProfileOverview updated) {
    if (!ownerIsCurrent || _changing || updated.userId != key.author) return;
    _projectionRevision++;
    final next = _visibleFollow(updated);
    if (identical(profile, next)) return;
    profile = next;
    notifyListeners();
  }

  Future<CommunityProfileOverview> _read(_CommunityPostOwnerScope scope) async {
    scope.check();
    final latest = await repository.loadProfileOverview(key.author);
    scope.check();
    if (latest.userId != key.author || latest.isSelf) {
      throw const FormatException('Unexpected post author profile');
    }
    return latest;
  }

  CommunityProfileOverview? _visibleFollow(CommunityProfileOverview latest) =>
      latest.userId == key.author &&
          !latest.isSelf &&
          (latest.viewerFollows || latest.allowFollows)
      ? latest
      : null;

  Future<void> _load({ValueGetter<bool>? visitIsCurrent}) async {
    final revision = ++_projectionRevision;
    final scope = _CommunityPostOwnerScope(
      repository: repository,
      isCurrentVisit: () => ownerIsCurrent && (visitIsCurrent?.call() ?? true),
    );
    try {
      final latest = await scope.run(() => _read(scope));
      scope.check();
      if (revision != _projectionRevision) return;
      profile = _visibleFollow(latest);
      notifyListeners();
    } on Object {
      // Reading the post stays available if the follow projection is absent.
    }
  }

  Future<void> refreshFromProfile(ValueGetter<bool> visitIsCurrent) async {
    if (busy || !ownerIsCurrent || !visitIsCurrent()) return;
    _refreshing = true;
    notifyListeners();
    try {
      await _load(visitIsCurrent: visitIsCurrent);
    } finally {
      _refreshing = false;
      if (ownerIsCurrent) notifyListeners();
    }
  }

  Future<CommunityProfileOverview?> toggle(
    ValueGetter<bool> visitIsCurrent,
  ) async {
    final current = profile;
    if (current == null || busy || !ownerIsCurrent || !visitIsCurrent()) {
      return null;
    }
    final scope = _CommunityPostOwnerScope(
      repository: repository,
      isCurrentVisit: () => ownerIsCurrent && visitIsCurrent(),
    );
    _projectionRevision++;
    _changing = true;
    notifyListeners();
    var committed = false;
    try {
      final refreshed = await scope.run(() async {
        scope.check();
        if (current.viewerFollows) {
          await repository.unfollow(key.author);
        } else {
          await repository.follow(key.author);
        }
        committed = true;
        return _read(scope);
      });
      scope.check();
      profile = _visibleFollow(refreshed);
      return refreshed;
    } catch (_) {
      if (committed && ownerIsCurrent) profile = null;
      rethrow;
    } finally {
      _changing = false;
      if (ownerIsCurrent) notifyListeners();
    }
  }
}
