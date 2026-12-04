import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/services/app_switcher_privacy_shield.dart';
import '../../profile/providers/profile_auth_identity_provider.dart';
import 'app_lock_controller.dart';
import 'app_lock_copy.dart';

/// Keeps the whole routed navigator, including its overlays, covered until the
/// device has authorized this foreground visit and authoritative account.
class AppLockScope extends ConsumerStatefulWidget {
  const AppLockScope({
    required this.child,
    this.bindExternalContentGate,
    super.key,
  });

  final Widget child;
  final VoidCallback Function(void Function(VoidCallback))?
  bindExternalContentGate;

  @override
  ConsumerState<AppLockScope> createState() => _AppLockScopeState();
}

class _AppLockScopeState extends ConsumerState<AppLockScope>
    with WidgetsBindingObserver {
  late final AppLockController _lock;
  VoidCallback? _unbindExternalContentGate;
  bool _helpOpen = false;

  @override
  void initState() {
    super.initState();
    _lock = ref.read(appLockControllerProvider);
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final initial = binding.lifecycleState;
    if (initial != null) _lock.lifecycle(initial);
    if (_lock.supported) {
      _unbindExternalContentGate = widget.bindExternalContentGate?.call(
        _lock.openExternalContent,
      );
      ref.listenManual(profileAuthIdentityProvider, (_, identity) {
        _lock.setOwner(
          known: !identity.isLoading && !identity.hasError,
          owner: identity.asData?.value.ownerId,
        );
      }, fireImmediately: true);
    }
  }

  @override
  void dispose() {
    _unbindExternalContentGate?.call();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lock.lifecycle(state);
    if (_helpOpen &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      setState(() => _helpOpen = false);
    }
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_lock.blocksContent) return false;
    if (_helpOpen) setState(() => _helpOpen = false);
    return true;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _lock,
    child: widget.child,
    builder: (context, content) {
      final blocked = _lock.blocksContent;
      return AppSwitcherPrivacyShield(
        enabled: _lock.hideRecents,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: blocked,
              child: ExcludeFocus(
                excluding: blocked,
                child: ExcludeSemantics(
                  excluding: blocked,
                  child: TickerMode(enabled: !blocked, child: content!),
                ),
              ),
            ),
            if (blocked)
              _LockScreen(
                lock: _lock,
                helpOpen: _helpOpen,
                toggleHelp: () => setState(() => _helpOpen = !_helpOpen),
              ),
          ],
        ),
      );
    },
  );
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({
    required this.lock,
    required this.helpOpen,
    required this.toggleHelp,
  });

  final AppLockController lock;
  final bool helpOpen;
  final VoidCallback toggleHelp;

  @override
  Widget build(BuildContext context) {
    final copy = appLockCopy(context);
    final theme = Theme.of(context);
    final notice = lock.notice;
    return Material(
      key: const Key('app-lock-screen'),
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    copy.text(AppLockText.title),
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  if (lock.loading)
                    CircularProgressIndicator(
                      semanticsLabel: copy.text(AppLockText.title),
                    )
                  else ...[
                    Text(
                      copy.text(AppLockText.description),
                      textAlign: TextAlign.center,
                    ),
                    if (lock.configurationError || notice != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          lock.configurationError
                              ? copy.text(AppLockText.storage)
                              : copy.notice(notice!),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('app-lock-unlock'),
                      onPressed: lock.canUnlock
                          ? () => lock.unlock(copy.prompt)
                          : null,
                      child: Text(copy.text(AppLockText.unlock)),
                    ),
                    TextButton(
                      key: const Key('app-lock-help'),
                      onPressed: toggleHelp,
                      child: Text(copy.text(AppLockText.help)),
                    ),
                    if (helpOpen) ...[
                      if (notice != AppLockNotice.unavailable)
                        Text(
                          copy.text(AppLockText.restore),
                          textAlign: TextAlign.center,
                        ),
                      if (defaultTargetPlatform == TargetPlatform.android)
                        Text(
                          copy.androidRecentsNote,
                          textAlign: TextAlign.center,
                        ),
                      const SelectableText('support@bilhealth.com'),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
