part of 'community_hub_page.dart';

class _CommunityPostStatusChip extends StatelessWidget {
  const _CommunityPostStatusChip({required this.post});

  final CommunityPost post;

  @override
  Widget build(BuildContext context) {
    final (icon, english, arabic) = switch (post.moderationStatus) {
      CommunityPostModerationStatus.pending => (
        Icons.schedule_rounded,
        'Pending review',
        'بانتظار المراجعة',
      ),
      CommunityPostModerationStatus.approved => (
        Icons.verified_outlined,
        'Approved',
        'معتمد',
      ),
      CommunityPostModerationStatus.rejected => (
        Icons.cancel_outlined,
        'Rejected',
        'مرفوض',
      ),
    };
    final localizedStatus = communityText(context, english, arabic);
    final statusLabel = communityText(
      context,
      'Post status: {status}',
      'حالة المنشور: {status}',
    ).replaceAll('{status}', localizedStatus);
    return Semantics(
      label: statusLabel,
      child: Chip(
        key: Key('community-post-status-${post.id}'),
        avatar: BilNavigationFeedback(child: Icon(icon, size: 16)),
        visualDensity: VisualDensity.compact,
        label: Text(localizedStatus),
      ),
    );
  }
}

class _CommunityFeedImage extends StatelessWidget {
  const _CommunityFeedImage({required this.post});

  final CommunityPost post;

  @override
  Widget build(BuildContext context) {
    final media = post.mediaItems;
    if (media.isEmpty) return const SizedBox.shrink();
    if (media.length == 1) {
      final item = media.single;
      return Semantics(
        image: true,
        label: communityText(context, 'Post photo', 'صورة المنشور'),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            key: Key('community-post-image-${post.id}'),
            aspectRatio: item.aspectRatio.clamp(.9, 1.91).toDouble(),
            child: _CommunityPostMediaTile(item: item),
          ),
        ),
      );
    }
    final visible = media.take(4).toList(growable: false);
    return Semantics(
      image: true,
      key: Key('community-post-gallery-${post.id}'),
      label: communityText(context, 'Post photos', 'صور المنشور'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          key: Key('community-post-image-${post.id}'),
          aspectRatio: 2.02,
          child: Stack(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _CommunityPostMediaTile(
                            key: Key('community-post-media-${post.id}-0'),
                            item: visible[0],
                            gallery: media,
                            initialIndex: 0,
                          ),
                        ),
                        if (visible.length > 2) ...[
                          const SizedBox(height: 3),
                          Expanded(
                            child: _CommunityPostMediaTile(
                              key: Key('community-post-media-${post.id}-2'),
                              item: visible[2],
                              gallery: media,
                              initialIndex: 2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _CommunityPostMediaTile(
                            key: Key('community-post-media-${post.id}-1'),
                            item: visible[1],
                            gallery: media,
                            initialIndex: 1,
                          ),
                        ),
                        if (visible.length > 3) ...[
                          const SizedBox(height: 3),
                          Expanded(
                            child: _CommunityPostMediaTile(
                              key: Key('community-post-media-${post.id}-3'),
                              item: visible[3],
                              gallery: media,
                              initialIndex: 3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              PositionedDirectional(
                top: 8,
                end: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .72),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    child: Text(
                      '${visible.length}/${media.length}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
              if (media.length > 4)
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .68),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '+${media.length - 4}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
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

class _CommunityPostMediaTile extends StatelessWidget {
  const _CommunityPostMediaTile({
    required this.item,
    this.gallery,
    this.initialIndex = 0,
    super.key,
  });

  final CommunityPostMedia item;
  final List<CommunityPostMedia>? gallery;
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    final url = item.url;
    if (url == null) return const _CommunityImageFallback();
    final image = url.startsWith('asset://')
        ? Image.asset(
            url.substring('asset://'.length),
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const _CommunityImageFallback(),
          )
        : BilPersistentNetworkImage(
            url,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const _CommunityImageFallback(),
          );
    return InkWell(
      onTap: () => pushCommunityPage<void>(
        context,
        gallery == null || gallery!.length < 2
            ? _CommunityPhotoPage(url: url)
            : CommunityPostGalleryPage(
                media: gallery!,
                initialIndex: initialIndex,
              ),
      ),
      // Fill each bounded gallery cell. Without this constraint the image
      // keeps its intrinsic square size and leaves a large empty gutter.
      child: SizedBox.expand(child: image),
    );
  }
}

class _CommunityPhotoPage extends StatelessWidget {
  const _CommunityPhotoPage({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      leading: const CommunityReturnButton(),
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      titleTextStyle: bilPageHeadingStyle(context, color: Colors.white),
      title: Text(communityText(context, 'Post photo', 'صورة المنشور')),
    ),
    body: SafeArea(
      child: InteractiveViewer(
        key: const Key('community-photo-viewer'),
        minScale: 1,
        maxScale: 4,
        child: Center(
          child: url.startsWith('asset://')
              ? Image.asset(
                  url.substring('asset://'.length),
                  fit: BoxFit.contain,
                  semanticLabel: communityText(
                    context,
                    'Post photo',
                    'صورة المنشور',
                  ),
                  errorBuilder: (_, _, _) => const _CommunityImageFallback(),
                )
              : BilPersistentNetworkImage(
                  url,
                  fit: BoxFit.contain,
                  semanticLabel: communityText(
                    context,
                    'Post photo',
                    'صورة المنشور',
                  ),
                  errorBuilder: (_, _, _) => const _CommunityImageFallback(),
                ),
        ),
      ),
    ),
  );
}

class _CommunityImageFallback extends StatelessWidget {
  const _CommunityImageFallback();

  @override
  Widget build(BuildContext context) {
    final label = communityText(
      context,
      'Photo unavailable',
      'الصورة غير متاحة',
    );
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Four-photo tiles can be as short as 58 logical pixels after
          // surrounding insets. Never squeeze a full icon + caption into
          // an unbounded Column or lose its accessible description.
          final compact =
              constraints.maxHeight <
                  MediaQuery.textScalerOf(context).scale(96) ||
              constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(110);
          return Semantics(
            label: label,
            child: Center(
              child: compact
                  ? const ExcludeSemantics(
                      child: Icon(Icons.broken_image_outlined, size: 24),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.broken_image_outlined),
                          const SizedBox(height: 6),
                          Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}
