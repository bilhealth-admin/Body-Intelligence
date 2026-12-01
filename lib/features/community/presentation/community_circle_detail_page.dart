part of 'community_hub_page.dart';

// Retain the existing taxonomy detail entry while exposing the same surface.
typedef _CommunityCirclePage = CommunityCirclePage;

class CommunityCirclePage extends StatefulWidget {
  const CommunityCirclePage({
    required this.repository,
    required this.circle,
    this.onComposeCircle,
    this.ownerIsCurrent,
    this.ownerChanges,
    this.managementGatewayFactory,
    this.circleImagePicker,
    this.onManagementChanged,
    super.key,
  });

  final CommunityRepository repository;
  final CommunityCircle circle;
  final Future<void> Function(String slug)? onComposeCircle;
  final ValueGetter<bool>? ownerIsCurrent;
  final Listenable? ownerChanges;
  final CircleManagementGatewayFactory? managementGatewayFactory;
  final CommunityPostImagePickerContract? circleImagePicker;
  final Future<void> Function()? onManagementChanged;

  @override
  State<CommunityCirclePage> createState() => _CommunityCirclePageState();
}

class _CommunityCirclePageState extends State<CommunityCirclePage> {
  static const _pageSize = 30;
  final List<CommunityPost> _posts = <CommunityPost>[];
  final Map<String, int> _viewCounts = <String, int>{};
  late _CommunityCircleOwnerScope _owner;
  late Future<void> _loading;
  DateTime? _before;
  String? _beforeId;
  bool _hasMore = false;
  bool _loadingMore = false;
  bool _refreshing = false;
  int _loadGeneration = 0;
  CircleManagementController? _management;
  bool _openingManagement = false;
  bool _reporting = false;

  bool get _awaitingReview =>
      _record is ManagedCommunityCircle &&
      (_record as ManagedCommunityCircle).reviewStatus != 'approved';

  CommunityCircle get _record {
    final managed = _management?.managedCircle;
    return managed != null && managed.slug == widget.circle.slug
        ? managed
        : widget.circle;
  }

  @override
  void initState() {
    super.initState();
    _bindOwner();
    _loading = _loadFirst();
  }

  @override
  void didUpdateWidget(covariant CommunityCirclePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository) ||
        oldWidget.circle.slug != widget.circle.slug ||
        oldWidget.circle.membershipStatus != widget.circle.membershipStatus ||
        oldWidget.circle.joinPolicy != widget.circle.joinPolicy ||
        oldWidget.circle.access != widget.circle.access ||
        (oldWidget.circle is ManagedCommunityCircle
                ? (oldWidget.circle as ManagedCommunityCircle).reviewStatus
                : null) !=
            (widget.circle is ManagedCommunityCircle
                ? (widget.circle as ManagedCommunityCircle).reviewStatus
                : null) ||
        !identical(oldWidget.ownerIsCurrent, widget.ownerIsCurrent) ||
        !identical(oldWidget.ownerChanges, widget.ownerChanges) ||
        !identical(
          oldWidget.managementGatewayFactory,
          widget.managementGatewayFactory,
        )) {
      _owner.dispose();
      _clearVisit();
      _bindOwner();
      _loading = _loadFirst();
    }
  }

  @override
  void dispose() {
    _disposeManagement();
    _owner.dispose();
    super.dispose();
  }

  void _clearVisit() {
    _reporting = false;
    _disposeManagement();
    _openingManagement = false;
    _loadGeneration++;
    _posts.clear();
    _viewCounts.clear();
    _before = null;
    _beforeId = null;
    _hasMore = false;
    _loadingMore = false;
    _refreshing = false;
  }

  void _disposeManagement() {
    _management?.removeListener(_managementChanged);
    _management?.dispose();
    _management = null;
  }

  void _managementChanged() {
    if (mounted && _owner.isCurrent) setState(() {});
  }

  Future<void> _openManagement(_CommunityProfileVisit visit) async {
    if (!visit.isCurrent() || _openingManagement) return;
    var controller = _management;
    if (controller == null) {
      controller = _newCircleManagementController(
        visit,
        widget.managementGatewayFactory,
        circleSlug: widget.circle.slug,
      );
      _management = controller;
      controller.addListener(_managementChanged);
    }
    final capturedController = controller;
    final changed = widget.onManagementChanged;
    setState(() => _openingManagement = true);
    try {
      await visit.run(() async {
        visit.check();
        await showBilPearlBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (sheetContext) => visit.guard(
            CircleManagementPanel(
              controller: capturedController,
              isCurrent: visit.isCurrent,
              circle: _record,
              imagePicker: widget.circleImagePicker,
              onChanged: () async {
                if (!visit.isCurrent()) return;
                await capturedController.loadCircle(visit.targetId);
                if (!visit.isCurrent()) return;
                await _refresh();
                if (visit.isCurrent()) await changed?.call();
              },
            ),
          ),
        );
        visit.check();
      });
    } on CommunityOwnerOperationCancelled {
      // All actions retain the exact repository/circle that opened the sheet.
    } finally {
      if (visit.isCurrent()) setState(() => _openingManagement = false);
    }
  }

  void _bindOwner() {
    late final _CommunityCircleOwnerScope owner;
    owner = _CommunityCircleOwnerScope(
      repository: widget.repository,
      target: widget.circle.slug,
      currentVisit: () => mounted && identical(_owner, owner),
      parentIsCurrent: widget.ownerIsCurrent,
      parentChanges: widget.ownerChanges,
      onInvalidated: () {
        _clearVisit();
        setState(() {});
      },
    );
    _owner = owner;
  }

  void _checkLoad(_CommunityProfileVisit visit, int generation) {
    visit.check();
    if (generation != _loadGeneration) {
      throw const CommunityOwnerOperationCancelled();
    }
  }

  Future<void> _loadFirst() async {
    final visit = _owner.capture();
    if (visit == null) return;
    if (_awaitingReview) {
      _posts.clear();
      _viewCounts.clear();
      _hasMore = false;
      return;
    }
    final generation = ++_loadGeneration;
    _loadingMore = false;
    _refreshing = true;
    try {
      await visit.run(() async {
        final page = await visit.repository.loadCommunityCirclePosts(
          slug: visit.targetId,
          limit: _pageSize,
        );
        _checkLoad(visit, generation);
        final counts = await _communityBrowseViewCounts(
          visit.repository,
          page.posts,
        );
        _checkLoad(visit, generation);
        _viewCounts
          ..clear()
          ..addAll(counts);
        _posts
          ..clear()
          ..addAll(page.posts);
        _before = page.nextBefore;
        _beforeId = page.nextBeforeId;
        _hasMore = page.hasMore;
      });
    } on CommunityOwnerOperationCancelled {
      // The old circle cannot populate the new target or load its metrics.
    } finally {
      if (visit.isCurrent() && generation == _loadGeneration) {
        _refreshing = false;
      }
    }
  }

  Future<void> _refresh() async {
    if (!_owner.isCurrent) return;
    final future = _loadFirst();
    setState(() {
      _loading = future;
    });
    try {
      await future;
    } on Object {
      // FutureBuilder renders retry state.
    }
  }

  Future<void> _reportCircle(_CommunityProfileVisit visit) async {
    if (!visit.isCurrent() || _reporting) return;
    setState(() => _reporting = true);
    try {
      final draft = await showCommunityReportSheet(
        context,
        target: CommunityReportTarget.circle,
        guard: visit.guard,
      );
      if (!visit.isCurrent() || draft == null) return;
      await visit.run(
        () => visit.repository.reportCircle(
          slug: visit.targetId,
          reason: draft.reason,
        ),
      );
      if (!mounted || !visit.isCurrent()) return;
      showCommunityReportOnFile(context);
    } on CommunityOwnerOperationCancelled {
      // A report from an old account visit cannot affect the successor page.
    } on Object {
      if (!mounted || !visit.isCurrent()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            communityText(
              context,
              'Could not send the report. Please try again.',
              'تعذر إرسال البلاغ. حاول مجددًا.',
            ),
          ),
        ),
      );
    } finally {
      if (visit.isCurrent()) setState(() => _reporting = false);
    }
  }

  Future<void> _loadMore() async {
    final visit = _owner.capture();
    if (visit == null ||
        _loadingMore ||
        _refreshing ||
        !_hasMore ||
        _before == null ||
        _beforeId == null) {
      return;
    }
    final generation = _loadGeneration;
    final before = _before;
    final beforeId = _beforeId;
    setState(() => _loadingMore = true);
    try {
      await visit.run(() async {
        final page = await visit.repository.loadCommunityCirclePosts(
          slug: visit.targetId,
          before: before,
          beforeId: beforeId,
          limit: _pageSize,
        );
        _checkLoad(visit, generation);
        final counts = await _communityBrowseViewCounts(
          visit.repository,
          page.posts,
        );
        _checkLoad(visit, generation);
        final known = _posts.map((post) => post.id).toSet();
        setState(() {
          _viewCounts.addAll(counts);
          _posts.addAll(page.posts.where((post) => known.add(post.id)));
          _before = page.nextBefore;
          _beforeId = page.nextBeforeId;
          _hasMore = page.hasMore;
        });
      });
    } on CommunityOwnerOperationCancelled {
      // A cancelled page cannot append rows or clear a later request's busy UI.
    } catch (_) {
      if (!mounted || !visit.isCurrent() || generation != _loadGeneration) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            communityText(
              context,
              'Could not load older posts. Try again.',
              'تعذر تحميل المنشورات الأقدم. حاول مجددًا.',
            ),
          ),
        ),
      );
    } finally {
      if (visit.isCurrent() && generation == _loadGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visit = _owner.capture();
    if (visit == null) {
      return Scaffold(
        appBar: AppBar(
          leading: const CommunityReturnButton(fallbackLocation: '/community'),
          title: Text(communityText(context, 'Circles', 'الدوائر')),
        ),
        body: _CommunityCircleUnavailableVisit(
          accountChanged:
              _owner.ownerId != null || widget.ownerIsCurrent?.call() == false,
          detail: true,
        ),
      );
    }
    final compose = widget.onComposeCircle;
    final slug = widget.circle.slug;
    final circle = _record;
    return Scaffold(
      appBar: AppBar(
        leading: const CommunityReturnButton(),
        title: Text(_circleRecordTitle(context, circle)),
        actions: [
          if (!_awaitingReview)
            IconButton(
              key: const Key('community-circle-report'),
              tooltip: communityText(
                context,
                'Report circle',
                'الإبلاغ عن الدائرة',
              ),
              onPressed: _reporting ? null : () => _reportCircle(visit),
              icon: const Icon(Icons.flag_outlined),
            ),
          IconButton(
            key: const Key('bil06-manage-circle'),
            tooltip: circleManagementText(
              context,
              'Manage circles',
              'إدارة الدوائر',
            ),
            onPressed: _openingManagement ? null : () => _openManagement(visit),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      floatingActionButton:
          !_awaitingReview && circle.activeMember && compose != null
          ? FloatingActionButton.extended(
              onPressed: () =>
                  _composeFromCircle(context, visit, slug, compose),
              icon: const Icon(Icons.edit_outlined),
              label: Text(communityText(context, 'New post', 'منشور جديد')),
            )
          : null,
      body: FutureBuilder<void>(
        future: _loading,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done &&
              _posts.isEmpty) {
            return const Center(child: BilFeatureWelcomeStatus());
          }
          if (snapshot.hasError && _posts.isEmpty) {
            return Center(
              child: FilledButton.icon(
                onPressed: () {
                  if (visit.isCurrent()) _refresh();
                },
                icon: const BilNavigationFeedback(
                  child: Icon(Icons.refresh_rounded),
                ),
                label: Text(communityText(context, 'Retry', 'إعادة المحاولة')),
              ),
            );
          }
          return BilRefreshIndicator(
            onRefresh: () async {
              if (visit.isCurrent()) await _refresh();
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_awaitingReview && circle is ManagedCommunityCircle)
                          Text(
                            circleManagementText(
                              context,
                              circle.awaitingReview
                                  ? 'This circle is awaiting review. It is visible only to you.'
                                  : 'This circle was not approved and is visible only to you.',
                              circle.awaitingReview
                                  ? 'هذه الدائرة بانتظار المراجعة، وتظهر لك وحدك حاليًا.'
                                  : 'لم تتم الموافقة على الدائرة، وتظهر لك وحدك حاليًا.',
                            ),
                            key: const Key('community-circle-review-status'),
                          ),
                        _CircleDetailCover(
                          key: ObjectKey(visit.changes),
                          circle: circle,
                          visit: visit,
                          gatewayFactory: widget.managementGatewayFactory,
                        ),
                        const SizedBox(height: 12),
                        Text(_circleRecordDescription(context, circle)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _CircleMetric(
                              icon: Icons.people_outline_rounded,
                              value: circle.memberCount,
                              metric: CommunityCircleMetric.members,
                            ),
                            _CircleMetric(
                              icon: Icons.article_outlined,
                              value: circle.postCount,
                              metric: CommunityCircleMetric.posts,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _circleRecordRules(context, circle),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_posts.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          communityText(
                            context,
                            'No approved posts in this circle yet.',
                            'لا توجد منشورات معتمدة في هذه الدائرة بعد.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: .82,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _CommunityProfilePostTile(
                          visit: visit,
                          post: _posts[index],
                          repository: visit.repository,
                          referenceMetadata: null,
                          viewCount: _viewCounts[_posts[index].id],
                        ),
                        childCount: _posts.length,
                      ),
                    ),
                  ),
                if (_hasMore)
                  SliverToBoxAdapter(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: TextButton.icon(
                          onPressed: _loadingMore ? null : _loadMore,
                          icon: _loadingMore
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: BilFeatureWelcomeStatus(),
                                )
                              : const BilNavigationFeedback(
                                  child: Icon(Icons.expand_more_rounded),
                                ),
                          label: Text(
                            communityText(context, 'Load more', 'تحميل المزيد'),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CircleDetailCover extends StatefulWidget {
  const _CircleDetailCover({
    required this.circle,
    required this.visit,
    required this.gatewayFactory,
    super.key,
  });

  final CommunityCircle circle;
  final _CommunityProfileVisit visit;
  final CircleManagementGatewayFactory? gatewayFactory;

  CircleMediaReference? get media {
    final value = circle;
    return value is ManagedCommunityCircle ? value.cover : null;
  }

  @override
  State<_CircleDetailCover> createState() => _CircleDetailCoverState();
}

class _CircleDetailCoverState extends State<_CircleDetailCover> {
  late CircleMediaReference? _media = widget.media;
  bool _loading = false;
  int _revision = 0;

  @override
  void didUpdateWidget(covariant _CircleDetailCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.media, widget.media) ||
        oldWidget.circle.slug != widget.circle.slug ||
        !identical(oldWidget.gatewayFactory, widget.gatewayFactory)) {
      _revision++;
      _media = widget.media;
      _loading = false;
    }
  }

  Future<void> _retry() async {
    final visit = widget.visit;
    final stale = _media;
    if (!visit.isCurrent() || _loading || stale == null) return;
    final original = widget.circle;
    final factory = widget.gatewayFactory;
    final revision = ++_revision;
    setState(() {
      _media = stale.withSignedUrl(null);
      _loading = true;
    });
    try {
      final refreshed = await visit.run(() async {
        visit.check();
        final gateway =
            factory?.call(
              visit.repository,
              visit.isCurrent,
              visit.changes,
              visit.targetId,
            ) ??
            RepositoryCircleManagementGateway(
              repository: visit.repository,
              isCurrentVisit: visit.isCurrent,
              ownerChanges: visit.changes,
              circleSlug: visit.targetId,
            );
        try {
          final circle = await gateway.readCircle(visit.targetId);
          visit.check();
          return circle;
        } finally {
          gateway.dispose();
        }
      });
      if (!mounted || !visit.isCurrent() || revision != _revision) return;
      if (refreshed == null ||
          refreshed.slug != visit.targetId ||
          refreshed.access != original.access ||
          (original is ManagedCommunityCircle &&
              refreshed.reviewStatus != original.reviewStatus)) {
        return;
      }
      _media = refreshed.cover;
    } on Object {
      // Keep the cover unavailable if the current visit cannot refresh it.
    } finally {
      if (mounted && visit.isCurrent() && revision == _revision) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final illustration = ExcludeSemantics(
      child: DecoratedBox(
        key: const Key('bil06-circle-detail-cover-fallback'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              Color.alphaBlend(
                CommunitySapphire.actionBlue(context).withValues(alpha: .15),
                CommunitySapphire.canvas(context),
              ),
              CommunitySapphire.paper(context),
            ],
          ),
        ),
        child: Center(
          child: BilFlatIcon(
            kind: _circleSemanticKind(widget.circle.slug),
            size: 54,
            iconSize: 28,
            materialIcon: _circleIcon(widget.circle.slug),
          ),
        ),
      ),
    );
    if (_loading) {
      return const SizedBox(
        width: double.infinity,
        height: 144,
        child: Center(child: BilFeatureWelcomeStatus()),
      );
    }
    return CircleVerifiedMedia(
      key: const Key('bil06-circle-detail-cover'),
      media: _media,
      label: communityText(context, 'Cover image', 'صورة الغلاف'),
      width: double.infinity,
      height: _media == null ? 84 : 144,
      missingFallback: illustration,
      fallback: illustration,
      retryLabel: communityText(context, 'Retry', 'إعادة المحاولة'),
      onUnavailableRetry: _retry,
    );
  }
}
