import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/database/database_provider.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../environment/app_environment.dart';
import 'bil_launch_first_use_metrics.dart';
import 'bil_launch_qa_report.dart';
import 'bil_local_launch_preview.dart';
import 'bil_local_launch_qa_store.dart';

bool get bilLocalLaunchPreviewSupported =>
    const bool.fromEnvironment('BIL_LOCAL_LAUNCH_MEASUREMENT_PREVIEW') &&
    AppEnvironment.profile == EnvironmentProfile.testing &&
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

final bilLocalLaunchPreviewProvider =
    Provider.autoDispose<BilLocalLaunchPreviewController?>((ref) {
      if (!bilLocalLaunchPreviewSupported ||
          !AppEnvironment.supabaseRuntimeReady) {
        return null;
      }
      final database = ref.watch(databaseProvider);
      final owner = database.localOwnerId;
      if (owner == null) return null;
      final controller = BilLocalLaunchPreviewController(
        () =>
            ref.mounted &&
            Supabase.instance.client.auth.currentUser?.id == owner &&
            identical(ref.read(databaseProvider), database),
        () =>
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
        BilLocalLaunchQaStore(PreferencesRepository(database)),
      );
      ref.onDispose(controller.dispose);
      unawaited(controller.initialize());
      return controller;
    });

final class BilLocalLaunchPreviewController extends ChangeNotifier {
  BilLocalLaunchPreviewController(
    this._isCurrentOwner,
    this._isForeground,
    this._store, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _preview = BilLocalLaunchPreview(now: now);

  final bool Function() _isCurrentOwner;
  final bool Function() _isForeground;
  final BilLocalLaunchPreview _preview;
  final BilLocalLaunchQaStore _store;
  final DateTime Function() _now;
  Future<void> _pending = Future.value();
  bool _disposed = false;
  bool _ready = false;
  bool _busy = false;
  bool _storageError = false;
  int _generation = 0;

  bool get _isCurrent => !_disposed && _isCurrentOwner();
  bool get enabled => _isCurrent && _preview.enabled && !_storageError;
  bool get ready => _isCurrent && _ready;
  bool get busy => _busy;
  bool get storageError => _storageError;
  BilFirstUseMetrics? get metrics => enabled ? _preview.metrics : null;

  /// The launch controller is supplied only in an eligible test build. A
  /// separate explicit approval and QA-issued code are required to copy.
  Future<String?> exportQaTrace({
    required String participantCode,
    required bool approved,
  }) async {
    if (!approved ||
        !enabled ||
        !ready ||
        busy ||
        !BilLaunchQaRecord.validCode(participantCode)) {
      return null;
    }
    final generation = _generation;
    final pending = _pending;
    await pending;
    if (!enabled ||
        generation != _generation ||
        !identical(pending, _pending)) {
      return null;
    }
    try {
      final record = BilLaunchQaRecord.snapshot(
        source: BilLaunchQaSource.deviceQa,
        participantCode: participantCode,
        capturedAtUtc: _now().toUtc(),
        events: _preview.traceSnapshot,
      );
      return jsonEncode(record.toJson());
    } on FormatException {
      return null;
    }
  }

  @visibleForTesting
  Future<void> get pendingWrite => _pending;

  Future<void> initialize() => _enqueue(_generation, (current) async {
    final trace = await _store.read();
    if (!current()) return;
    _ready = true;
    _storageError = false;
    if (trace != null) {
      _preview.restoreConsentedTrace(trace);
      // The app's first foreground bootstrap can precede the first meaningful
      // resume callback. Count this launch only after restoring opt-in.
      if (_isForeground() && _preview.qualifiedForegroundVisit()) {
        await _store.replace(_preview.traceSnapshot, isCurrent: current);
      }
    }
    if (current()) notifyListeners();
  });

  Future<void> setEnabled(bool enabled) {
    if (!ready || busy || (enabled && !_isForeground())) return Future.value();
    if (!_storageError && this.enabled == enabled) return Future.value();
    final recover = _storageError;
    final generation = ++_generation;
    _busy = true;
    _preview.setEnabled(false);
    notifyListeners();
    return _enqueue(generation, (current) async {
      if (recover) {
        await _store.read();
        if (!current()) return;
      }
      await _store.replace(enabled ? const [] : null, isCurrent: current);
      if (!current()) return;
      _storageError = false;
      _busy = false;
      _preview.setEnabled(enabled);
      notifyListeners();
    });
  }

  void qualifiedForegroundVisit() {
    if (!enabled || !_isForeground()) return;
    if (_preview.qualifiedForegroundVisit()) _persistTrace();
    notifyListeners();
  }

  VoidCallback? expectMealCommit() {
    if (!enabled || !_isForeground()) return null;
    final record = _preview.expectMealCommit();
    if (record == null) return null;
    return () {
      if (enabled && _isForeground() && record()) {
        _persistTrace();
        notifyListeners();
      }
    };
  }

  void _persistTrace() {
    final trace = _preview.traceSnapshot;
    unawaited(
      _enqueue(_generation, (current) async {
        await _store.replace(trace, isCurrent: current);
      }),
    );
  }

  Future<void> _enqueue(
    int generation,
    Future<void> Function(bool Function()) action,
  ) {
    bool current() => _isCurrent && generation == _generation;
    _pending = _pending.then((_) async {
      if (!current()) return;
      try {
        await action(current);
      } on Object {
        if (!current()) return;
        _generation++;
        _preview.setEnabled(false);
        _storageError = true;
        _busy = false;
        notifyListeners();
      }
    });
    return _pending;
  }

  @override
  void dispose() {
    _disposed = true;
    _preview.setEnabled(false);
    super.dispose();
  }
}

class BilLocalLaunchPreviewTile extends ConsumerWidget {
  const BilLocalLaunchPreviewTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(bilLocalLaunchPreviewProvider);
    if (controller == null) return const SizedBox.shrink();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    String text(String en, String ar) => arabic ? ar : en;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final metrics = controller.metrics;
        return SwitchListTile(
          key: const Key('local-launch-preview-switch'),
          title: Text(
            text('Local Food Log measurement', 'قياس سجل الطعام محليًا'),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text(
                  'Counts qualifying visits and catalog saves for this QA account. Turning it off clears the local trace. Copying a QA trace requires your separate permission.',
                  'يحسب الزيارات المؤهلة والحفظ من كتالوج الطعام لهذا الحساب التجريبي. يؤدي إيقافه إلى مسح السجل المحلي. يتطلب نسخ السجل التجريبي موافقتك المنفصلة.',
                ),
              ),
              if (controller.storageError)
                TextButton(
                  onPressed: controller.ready
                      ? () => controller.setEnabled(false)
                      : controller.initialize,
                  child: Text(
                    controller.ready
                        ? text('Clear local measurement', 'امسح القياس المحلي')
                        : text(
                            'Retry local measurement',
                            'أعد محاولة القياس المحلي',
                          ),
                  ),
                ),
              if (metrics != null) ...[
                Text(
                  text(
                    'First visit ${metrics.firstDayOpened}',
                    'الزيارة الأولى ${metrics.firstDayOpened}',
                  ),
                ),
                Text(
                  text(
                    'First meal within 24 hours ${metrics.firstMealWithin24Hours}/${metrics.completed24HourWindows}',
                    'أول وجبة خلال ٢٤ ساعة ${metrics.firstMealWithin24Hours}/${metrics.completed24HourWindows}',
                  ),
                ),
                Text(
                  text(
                    'Day 7 return and save ${metrics.returnedAndLoggedDay7}/${metrics.completedDay7Windows}',
                    'العودة والحفظ في اليوم ٧ ${metrics.returnedAndLoggedDay7}/${metrics.completedDay7Windows}',
                  ),
                ),
                Text(
                  text(
                    'Day 30 return and save ${metrics.returnedAndLoggedDay30}/${metrics.completedDay30Windows}',
                    'العودة والحفظ في اليوم ٣٠ ${metrics.returnedAndLoggedDay30}/${metrics.completedDay30Windows}',
                  ),
                ),
                TextButton.icon(
                  key: const Key('local-launch-qa-copy-trace'),
                  onPressed: controller.busy
                      ? null
                      : () => _copyTrace(context, controller, arabic),
                  icon: const Icon(Icons.copy_outlined),
                  label: Text(text('Copy QA trace', 'نسخ سجل QA')),
                ),
              ],
            ],
          ),
          value: controller.enabled,
          onChanged: controller.ready && !controller.busy
              ? controller.setEnabled
              : null,
        );
      },
    );
  }

  Future<void> _copyTrace(
    BuildContext context,
    BilLocalLaunchPreviewController controller,
    bool arabic,
  ) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _QaTraceCopyDialog(arabic: arabic),
    );
    if (code == null || !context.mounted || !controller.enabled) return;
    final trace = await controller.exportQaTrace(
      participantCode: code,
      approved: true,
    );
    if (trace == null || !context.mounted || !controller.enabled) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: trace));
      if (context.mounted && controller.enabled) {
        messenger.showSnackBar(
          SnackBar(content: Text(arabic ? 'نُسخ سجل QA.' : 'QA trace copied.')),
        );
      }
    } on PlatformException {
      if (context.mounted && controller.enabled) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              arabic ? 'تعذّر نسخ سجل QA.' : 'Could not copy the QA trace.',
            ),
          ),
        );
      }
    }
  }
}

class _QaTraceCopyDialog extends StatefulWidget {
  const _QaTraceCopyDialog({required this.arabic});

  final bool arabic;

  @override
  State<_QaTraceCopyDialog> createState() => _QaTraceCopyDialogState();
}

class _QaTraceCopyDialogState extends State<_QaTraceCopyDialog> {
  var _code = '';

  @override
  Widget build(BuildContext context) {
    String text(String en, String ar) => widget.arabic ? ar : en;
    return BilPearlMaterialAlertDialog(
      title: Text(text('Copy QA trace', 'نسخ سجل QA')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text(
              'Copy the event names and UTC times with the code issued by QA. '
                  'Share it only with QA. To withdraw a shared trace, ask QA to remove it.',
              'يحتوي النسخ على أسماء الأحداث وأوقاتها بتوقيت UTC مع الرمز الذي أصدره فريق QA. '
                  'شاركه مع فريق QA فقط. اطلب منه حذف أي نسخة شاركتها عند سحب الموافقة.',
            ),
          ),
          TextField(
            key: const Key('local-launch-qa-participant-code'),
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 35,
            onChanged: (value) => setState(() => _code = value.trim()),
            decoration: InputDecoration(
              labelText: text('QA participant code', 'رمز مشارك QA'),
            ),
          ),
        ],
      ),
      scrollable: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('confirm-local-launch-qa-copy'),
          onPressed: BilLaunchQaRecord.validCode(_code)
              ? () {
                  if (ModalRoute.isCurrentOf(context) == true) {
                    Navigator.of(context).pop(_code);
                  }
                }
              : null,
          child: Text(text('Copy QA trace', 'نسخ سجل QA')),
        ),
      ],
    );
  }
}
