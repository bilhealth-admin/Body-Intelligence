part of 'community_hub_page.dart';

class _CommunityPostDetailHeader extends StatelessWidget {
  const _CommunityPostDetailHeader({
    required this.post,
    required this.stats,
    required this.referenceMetadata,
    required this.authorProfile,
    required this.authorMembershipTier,
    required this.followBusy,
    required this.viewCount,
    required this.liking,
    required this.saved,
    required this.saving,
    required this.sharing,
    required this.managingPost,
    required this.onLike,
    required this.onSave,
    required this.onShare,
    required this.onPostAction,
    required this.onToggleFollow,
    required this.onAuthorProfileReturned,
    required this.repository,
    required this.ownerIsCurrent,
    this.ownerChanges,
  });

  final CommunityPost post;
  final CommunityPostStats stats;
  final CommunityPostReferenceMetadata? referenceMetadata;
  final CommunityProfileOverview? authorProfile;
  final String? authorMembershipTier;
  final bool followBusy;
  final int? viewCount;
  final bool liking;
  final bool saved;
  final bool saving;
  final bool sharing;
  final bool managingPost;
  final VoidCallback onLike;
  final VoidCallback onSave;
  final Future<void> Function(BuildContext) onShare;
  final ValueChanged<String> onPostAction;
  final VoidCallback onToggleFollow;
  final VoidCallback onAuthorProfileReturned;
  final CommunityRepository repository;
  final ValueGetter<bool> ownerIsCurrent;
  final Listenable? ownerChanges;

  @override
  Widget build(BuildContext context) => CommunityPostSurface(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CommunityPostAuthorHeader(
            post: post,
            currentUserId: repository.currentUserId,
            enabled: ownerIsCurrent(),
            ownerIsCurrent: ownerIsCurrent,
            membershipTier: authorMembershipTier,
            detail: true,
            onAuthorProfileReturned: onAuthorProfileReturned,
            follow: switch (authorProfile) {
              final profile?
                  when profile.viewerFollows || profile.allowFollows =>
                TextButton(
                  key: const Key('community-post-detail-follow'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  onPressed: followBusy ? null : onToggleFollow,
                  child: Text(
                    profile.viewerFollows
                        ? communityText(context, 'Following', 'يتابع')
                        : communityText(context, 'Follow', 'متابعة'),
                  ),
                ),
              _ => null,
            },
            menu: bilPearlPopupMenuButton<String>(
              key: const Key('community-post-detail-actions'),
              enabled: !managingPost,
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: onPostAction,
              itemBuilder: (context) => [
                if (post.authorId == repository.currentUserId)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(communityText(context, 'Delete', 'حذف')),
                  )
                else ...[
                  PopupMenuItem(
                    value: 'report',
                    child: Text(communityText(context, 'Report', 'إبلاغ')),
                  ),
                  PopupMenuItem(
                    value: 'block',
                    child: Text(
                      communityText(context, 'Block member', 'حظر العضو'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (post.hasImage) ...[
            const SizedBox(height: 10),
            _CommunityFeedImage(post: post),
          ],
          const SizedBox(height: 14),
          CommunityTranslationContent(
            contentId: 'post-${post.id}',
            ownerId: repository.currentUserId,
            ownerIsCurrent: ownerIsCurrent,
            ownerChanges: ownerChanges,
            texts: {
              'body': post.body,
              if (referenceMetadata?.title?.trim().isNotEmpty == true)
                'title': referenceMetadata!.title!,
            },
            builder: (texts) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (referenceMetadata case final metadata?) ...[
                  _CommunityPostReferenceBlock(
                    metadata: metadata,
                    displayTitle: texts['title'],
                    repository: repository,
                  ),
                  const SizedBox(height: 12),
                ],
                SelectableText(
                  texts['body']!,
                  textDirection: BilWrittenLanguageResolver.directionFor(
                    texts['body']!,
                    fallback: Directionality.of(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                key: const Key('community-post-detail-like'),
                onPressed: liking ? null : onLike,
                icon: Icon(
                  stats.liked
                      ? Icons.thumb_up_rounded
                      : Icons.thumb_up_outlined,
                ),
                label: Text('${stats.likeCount}'),
              ),
              _CommunityPostDetailMetric(
                icon: Icons.mode_comment_outlined,
                value: '${stats.commentCount}',
              ),
              if (viewCount != null)
                _CommunityPostDetailMetric(
                  icon: Icons.visibility_outlined,
                  value: viewCount.toString(),
                ),
              IconButton(
                key: const Key('community-post-detail-save'),
                tooltip: saved
                    ? communityText(
                        context,
                        'Remove from saved',
                        'إزالة من المحفوظات',
                      )
                    : communityText(context, 'Save post', 'حفظ المنشور'),
                onPressed: saving ? null : onSave,
                icon: Icon(
                  saved
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
              ),
              Builder(
                builder: (shareContext) => IconButton(
                  key: const Key('community-post-detail-share'),
                  tooltip: communityText(
                    context,
                    'Share post',
                    'مشاركة المنشور',
                  ),
                  onPressed: sharing ? null : () => onShare(shareContext),
                  icon: const Icon(Icons.share_outlined),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _CommunityPostDetailMetric extends StatelessWidget {
  const _CommunityPostDetailMetric({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BilNavigationFeedback(
          child: Icon(
            icon,
            size: 19,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 5),
        Text(value),
      ],
    ),
  );
}
