import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/localization/runtime_copy_diary_event_sync.dart';
import '../../../app/theme/bil_semantic_icons.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../providers/diary_event_sync_provider.dart';
import '../services/diary_event_sync_codec.dart';
import '../services/diary_event_sync_ports.dart';

/// Deliberately absent until the signed-in runtime verifies a scope.
class DiaryEventSyncConsentControls extends ConsumerWidget {
  const DiaryEventSyncConsentControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(diaryEventSyncRuntimeProvider);
    if (runtime == null) return const SizedBox.shrink();
    return _DiaryEventSyncConsentView(
      key: ObjectKey(runtime),
      runtime: runtime,
      isCurrent: () =>
          context.mounted &&
          identical(ref.read(diaryEventSyncRuntimeProvider), runtime),
    );
  }
}

class _DiaryEventSyncConsentView extends StatefulWidget {
  const _DiaryEventSyncConsentView({
    super.key,
    required this.runtime,
    required this.isCurrent,
  });

  final DiaryEventSyncRuntime runtime;
  final bool Function() isCurrent;

  @override
  State<_DiaryEventSyncConsentView> createState() =>
      _DiaryEventSyncConsentViewState();
}

class _DiaryEventSyncConsentViewState
    extends State<_DiaryEventSyncConsentView> {
  Map<DiaryEventSyncScope, DiaryEventSyncStatus> _statuses = {};
  DiaryEventSyncText? _feedback;
  bool _loading = false;
  bool _busy = false;

  bool get _current => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<DiaryEventSyncStatus?> _read(DiaryEventSyncScope scope) async {
    try {
      return await widget.runtime.readStatus(scope);
    } on Object {
      return null;
    }
  }

  Future<void> _refresh() async {
    if (_loading || _busy || !_current) return;
    setState(() => _loading = true);
    final scopes = DiaryEventSyncScope.values;
    final verified = await Future.wait(scopes.map(_read));
    if (!_current) return;
    setState(() {
      _statuses = {
        for (final (index, result) in verified.indexed) scopes[index]: ?result,
      };
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_statuses.isEmpty) return const SizedBox.shrink();
    final exercise = _statuses[DiaryEventSyncScope.exerciseHistory];
    return ExpansionTile(
      key: const PageStorageKey('diary-event-sync-consent-section'),
      maintainState: true,
      onExpansionChanged: (opened) {
        // PageStorage can restore the expanded state while the tile builds.
        if (opened) scheduleMicrotask(() => unawaited(_refresh()));
      },
      title: Text(_copy(context, DiaryEventSyncText.section)),
      leading: const BilSemanticIconBadge(kind: BilSemanticIconKind.time),
      shape: const Border(),
      collapsedShape: const Border(),
      children: [
        for (final scope in DiaryEventSyncScope.values)
          if (_statuses[scope] case final status?) _scopeTile(scope, status),
        if (exercise != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, bottom: 4),
              child: TextButton(
                key: const Key('diary-event-exercise-sync'),
                onPressed: exercise.granted && !_busy && !_loading
                    ? _syncExercise
                    : null,
                child: Text(_copy(context, DiaryEventSyncText.sync)),
              ),
            ),
          ),
        if (_feedback case final message?)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
            child: Semantics(
              liveRegion: true,
              child: Text(_copy(context, message)),
            ),
          ),
      ],
    );
  }

  Widget _scopeTile(DiaryEventSyncScope scope, DiaryEventSyncStatus status) =>
      SwitchListTile.adaptive(
        key: Key('diary-event-consent-${scope.wireName}'),
        secondary: BilSemanticIconBadge(
          kind: scope == DiaryEventSyncScope.waterEvidence
              ? BilSemanticIconKind.water
              : BilSemanticIconKind.exercise,
        ),
        title: Text(_copy(context, _title(scope))),
        subtitle: Text(
          _copy(
            context,
            !status.granted &&
                    !status.canGrant &&
                    scope == DiaryEventSyncScope.waterEvidence
                ? DiaryEventSyncText.progressRequired
                : _details(scope),
          ),
        ),
        activeTrackColor: Theme.of(context).colorScheme.primary,
        value: status.granted,
        onChanged: !_busy && !_loading && (status.granted || status.canGrant)
            ? (granted) => _change(scope, status, granted)
            : null,
      );

  Future<void> _change(
    DiaryEventSyncScope scope,
    DiaryEventSyncStatus expected,
    bool granted,
  ) async {
    if (_busy ||
        _loading ||
        !_current ||
        _statuses[scope] != expected ||
        expected.granted == granted ||
        (granted && !expected.canGrant)) {
      return;
    }
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => BilPearlMaterialAlertDialog(
          title: Text(_copy(context, _title(scope))),
          scrollable: true,
          content: Text(
            _copy(
              context,
              granted ? _details(scope) : DiaryEventSyncText.revokeDetails,
            ),
          ),
          actionsOverflowDirection: VerticalDirection.down,
          actions: [
            TextButton(
              key: const Key('diary-event-consent-cancel'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              key: const Key('diary-event-consent-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                _copy(
                  context,
                  granted ? DiaryEventSyncText.on : DiaryEventSyncText.off,
                ),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !_current || _statuses[scope] != expected) {
        return;
      }
      try {
        final status = await widget.runtime.setConsent(
          scope,
          granted: granted,
          expectedRevision: expected.revision,
        );
        if (!_current) return;
        setState(() {
          _statuses[scope] = status;
          if (status.granted != granted) {
            _feedback = DiaryEventSyncText.changeFailed;
          }
        });
      } on Object {
        if (!_current) return;
        final verified = await _read(scope);
        if (!_current) return;
        setState(() {
          if (verified == null) {
            _statuses.remove(scope);
          } else {
            _statuses[scope] = verified;
          }
          if (verified?.granted != granted) {
            _feedback = DiaryEventSyncText.changeFailed;
          }
        });
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _syncExercise() async {
    const scope = DiaryEventSyncScope.exerciseHistory;
    if (_busy || _loading || !_current || _statuses[scope]?.granted != true) {
      return;
    }
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final result = await widget.runtime.syncScope(scope);
      if (!_current) return;
      final verified = await _read(scope);
      if (!_current) return;
      setState(() {
        if (verified == null) {
          _statuses.remove(scope);
        } else {
          _statuses[scope] = verified;
        }
        _feedback =
            result?.consented == true &&
                result?.caughtUp == true &&
                verified?.granted == true
            ? DiaryEventSyncText.synced
            : DiaryEventSyncText.syncFailed;
      });
    } on Object {
      if (_current) setState(() => _feedback = DiaryEventSyncText.syncFailed);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  static DiaryEventSyncText _title(DiaryEventSyncScope scope) =>
      switch (scope) {
        DiaryEventSyncScope.waterEvidence => DiaryEventSyncText.water,
        DiaryEventSyncScope.exerciseHistory => DiaryEventSyncText.exercise,
      };

  static DiaryEventSyncText _details(DiaryEventSyncScope scope) =>
      switch (scope) {
        DiaryEventSyncScope.waterEvidence => DiaryEventSyncText.waterDetails,
        DiaryEventSyncScope.exerciseHistory =>
          DiaryEventSyncText.exerciseDetails,
      };
}

String _copy(BuildContext context, DiaryEventSyncText key) =>
    DiaryEventSyncCopy.text(Localizations.localeOf(context), key);
