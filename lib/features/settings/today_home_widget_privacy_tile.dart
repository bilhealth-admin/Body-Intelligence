import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../dashboard/today_home_widget.dart';
import '../profile/providers/profile_auth_identity_provider.dart';
import '../profile/providers/user_profile_provider.dart';
import 'today_home_widget_privacy_copy.dart';

export '../dashboard/today_home_widget.dart' show todayHomeWidgetSupported;

class TodayHomeWidgetPrivacyTile extends ConsumerStatefulWidget {
  const TodayHomeWidgetPrivacyTile({super.key});

  @override
  ConsumerState<TodayHomeWidgetPrivacyTile> createState() =>
      _TodayHomeWidgetPrivacyTileState();
}

class _TodayHomeWidgetPrivacyTileState
    extends ConsumerState<TodayHomeWidgetPrivacyTile> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final copy = todayWidgetPrivacyCopy(Localizations.localeOf(context));
    final owner = ref.watch(profileAuthIdentityProvider).asData?.value.ownerId;
    final consent = ref.watch(todayWidgetConsentProvider);
    final isReady =
        !consent.isLoading &&
        !consent.hasError &&
        owner != null &&
        currentTodayWidgetOwner() == owner &&
        ref.watch(preferencesRepositoryProvider).localOwnerId == owner;
    return SwitchListTile.adaptive(
      key: const Key('today-home-widget-privacy'),
      secondary: const Icon(Icons.widgets_outlined),
      title: Text(copy.title),
      subtitle: Text(copy.description),
      value: isReady && consent.asData?.value == true,
      onChanged: isReady && !_saving ? (next) => _save(owner, next) : null,
    );
  }

  Future<void> _save(String owner, bool enabled) async {
    setState(() => _saving = true);
    final preferences = ref.read(preferencesRepositoryProvider);
    try {
      await preferences.update(
        todayWidgetConsentKey,
        (_) => enabled.toString(),
        isCurrent: () =>
            mounted &&
            currentTodayWidgetOwner() == owner &&
            preferences.localOwnerId == owner &&
            identical(preferences, ref.read(preferencesRepositoryProvider)),
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            todayWidgetPrivacyCopy(Localizations.localeOf(context)).saveError,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
