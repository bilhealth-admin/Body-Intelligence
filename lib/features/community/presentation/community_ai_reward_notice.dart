import 'package:flutter/material.dart';

import 'community_copy.dart';

/// Explains the review checks for a post started from Community Rewards.
class CommunityAiRewardNotice extends StatelessWidget {
  const CommunityAiRewardNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const Key('community-ai-reward-notice'),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              communityText(context, 'BIL Rewards', 'مكافآت BIL'),
              style: TextStyle(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              communityText(
                context,
                'Quality, moderation, and meaningful engagement are checked first.',
                'يتم أولًا التحقق من الجودة والمراجعة والتفاعل الحقيقي.',
              ),
              style: TextStyle(color: scheme.onPrimaryContainer, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
