import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/database/database_provider.dart';
import '../environment/app_environment.dart';
import 'bil_launch_first_use_metrics.dart';
import 'bil_local_launch_preview.dart';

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
      );
      ref.onDispose(controller.dispose);
      return controller;
    });

final class BilLocalLaunchPreviewController extends ChangeNotifier {
  BilLocalLaunchPreviewController(this._isCurrentOwner, this._isForeground);

  final bool Function() _isCurrentOwner;
  final bool Function() _isForeground;
  final _preview = BilLocalLaunchPreview();
  bool _disposed = false;

  bool get _isCurrent => !_disposed && _isCurrentOwner();
  bool get enabled => _isCurrent && _preview.enabled;
  BilFirstUseMetrics? get metrics => _isCurrent ? _preview.metrics : null;

  void setEnabled(bool enabled) {
    if (!_isCurrent || (enabled && !_isForeground())) return;
    _preview.setEnabled(enabled);
    notifyListeners();
  }

  void qualifiedForegroundVisit() {
    if (!enabled || !_isForeground()) return;
    _preview.qualifiedForegroundVisit();
    notifyListeners();
  }

  VoidCallback? expectMealCommit() {
    if (!enabled || !_isForeground()) return null;
    final record = _preview.expectMealCommit();
    if (record == null) return null;
    return () {
      if (enabled && _isForeground() && record()) notifyListeners();
    };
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
                  'Counts the next qualifying visit and catalog saves in Food Log while the app stays open. Turning this off clears the counts. Stays on this device.',
                  'يحسب زيارة العودة المؤهلة التالية والحفظ من كتالوج سجل الطعام ما دام التطبيق مفتوحًا. يؤدي إيقافه إلى مسح الأعداد. تبقى البيانات على هذا الجهاز.',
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
              ],
            ],
          ),
          value: controller.enabled,
          onChanged: controller.setEnabled,
        );
      },
    );
  }
}
