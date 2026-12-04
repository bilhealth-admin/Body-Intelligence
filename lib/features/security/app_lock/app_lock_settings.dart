import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_lock_controller.dart';
import 'app_lock_copy.dart';

class AppLockSettings extends ConsumerWidget {
  const AppLockSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockControllerProvider);
    if (!lock.supported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: lock,
      builder: (context, _) {
        if (!lock.settingsAvailable) return const SizedBox.shrink();
        final copy = appLockCopy(context);
        return Column(
          children: [
            SwitchListTile(
              key: const Key('app-lock-setting'),
              secondary: const Icon(Icons.lock_outline),
              title: Text(copy.text(AppLockText.title)),
              subtitle: Text(copy.text(AppLockText.description)),
              value: lock.enabled,
              onChanged: lock.canChangeSettings
                  ? (value) => lock.setEnabled(value, copy.prompt)
                  : null,
            ),
            SwitchListTile(
              key: const Key('app-lock-recents-setting'),
              secondary: const Icon(Icons.visibility_off_outlined),
              title: Text(copy.text(AppLockText.recents)),
              subtitle: defaultTargetPlatform == TargetPlatform.android
                  ? Text(copy.androidRecentsNote)
                  : null,
              value: lock.hideRecents,
              onChanged: lock.canChangeSettings ? lock.setHideRecents : null,
            ),
            if (lock.notice case final notice?)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(copy.notice(notice)),
                ),
              ),
          ],
        );
      },
    );
  }
}
