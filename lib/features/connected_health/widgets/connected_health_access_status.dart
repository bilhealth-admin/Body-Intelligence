import 'package:flutter/material.dart';

import '../../../app/localization/runtime_copy_health_access_status.dart';
import '../connected_health_copy.dart';
import '../connected_health_model.dart';

/// Read-only explanation of BIL consent, platform access, and returned data.
/// Actions are supplied by the page so this widget never requests permission.
class ConnectedHealthAccessStatus extends StatelessWidget {
  const ConnectedHealthAccessStatus({
    super.key,
    required this.snapshot,
    required this.isIos,
    required this.isAndroid,
    required this.onReviewAccess,
    required this.onRefresh,
  });

  final ConnectedHealthSnapshot snapshot;
  final bool isIos;
  final bool isAndroid;
  final Future<void> Function() onReviewAccess;
  final Future<void> Function() onRefresh;

  bool get _hasReadings =>
      snapshot.signals.isNotEmpty ||
      snapshot.stepHistory.isNotEmpty ||
      snapshot.signalHistory.isNotEmpty;

  String _text(BuildContext context, String en, String ar) =>
      connectedHealthText(context, en, ar);

  String _statusText(BuildContext context, ConnectedHealthStatus status) {
    final tr = (String en, String ar) => _text(context, en, ar);
    return switch (status) {
      ConnectedHealthStatus.unavailable => tr(
        'Unavailable on this device.',
        'غير متاح على هذا الجهاز.',
      ),
      ConnectedHealthStatus.updateRequired => tr(
        'The health provider must be installed or updated.',
        'يلزم تثبيت مصدر الصحة أو تحديثه.',
      ),
      ConnectedHealthStatus.permissionRequired => tr(
        'BIL needs explicit permission before reading health data.',
        'يحتاج BIL إلى إذن صريح قبل قراءة البيانات الصحية.',
      ),
      ConnectedHealthStatus.permissionDenied => tr(
        'Permission was denied. You can grant it later in system settings.',
        'تم رفض الإذن. يمكنك منحه لاحقًا من إعدادات النظام.',
      ),
      ConnectedHealthStatus.authorizationRequested => tr(
        'The Health access request completed. Apple does not reveal read permission status; only records it provides will appear.',
        'اكتمل طلب الوصول إلى الصحة. لا تكشف Apple حالة إذن القراءة؛ وستظهر فقط السجلات التي توفرها.',
      ),
      ConnectedHealthStatus.ready => tr(
        'Ready to synchronize.',
        'جاهز للمزامنة.',
      ),
      ConnectedHealthStatus.syncing => tr(
        'Synchronizing now.',
        'تتم المزامنة الآن.',
      ),
      ConnectedHealthStatus.synchronized => tr(
        'Connected and synchronized.',
        'متصل وتمت المزامنة.',
      ),
      ConnectedHealthStatus.degraded => tr(
        'The native source could not be reached. Local data was not affected.',
        'تعذر الوصول إلى المصدر الأصلي. لم تتأثر البيانات المحلية.',
      ),
    };
  }

  String _bilRequestText(BuildContext context) =>
      switch (snapshot.bilReadRequestRecorded) {
        true => _text(
          context,
          'BIL recorded a read request; system access remains separate.',
          'سجّل BIL طلب قراءة؛ ويظل الوصول إلى النظام حالة منفصلة.',
        ),
        false => _statusText(context, ConnectedHealthStatus.permissionRequired),
        null => _text(
          context,
          'BIL request status is unavailable.',
          'حالة طلب BIL غير متاحة.',
        ),
      };

  String _systemAccessText(BuildContext context) {
    if (isIos) {
      return _text(
        context,
        'Apple Health does not tell BIL which read permissions are allowed.',
        'لا تخبر Apple Health تطبيق BIL بأذونات القراءة المسموح بها.',
      );
    }
    if (!isAndroid) {
      return _statusText(context, snapshot.status);
    }
    if (snapshot.isBusy || snapshot.status == ConnectedHealthStatus.syncing) {
      return _text(
        context,
        'Health Connect access is being checked.',
        'جارٍ التحقق من الوصول عبر Health Connect.',
      );
    }
    if (snapshot.androidReadPermissionGranted == true) {
      return _text(
        context,
        'Health Connect confirmed at least one read permission.',
        'أكد Health Connect وجود إذن قراءة واحد على الأقل.',
      );
    }
    if (snapshot.androidReadPermissionGranted == false) {
      return _text(
        context,
        'Health Connect reports no current read permissions.',
        'يفيد Health Connect بعدم وجود أذونات قراءة حالية.',
      );
    }
    return _text(
      context,
      'Health Connect access status is unavailable.',
      'حالة الوصول عبر Health Connect غير متاحة.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = (String en, String ar) => _text(context, en, ar);
    final sourceLabel = isIos
        ? 'Apple Watch via Apple Health'
        : 'Android via Health Connect';
    final sourceText =
        HealthAccessStatusCopy.resolve(
          sourceLabel,
          Localizations.localeOf(context).toLanguageTag(),
        ) ??
        sourceLabel;

    return DecoratedBox(
      key: const Key('connected-health-access-status'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.42,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StatusLine(icon: Icons.route_outlined, text: sourceText),
            const SizedBox(height: 10),
            _StatusLine(
              icon: Icons.app_registration_rounded,
              text: _bilRequestText(context),
            ),
            const SizedBox(height: 10),
            _StatusLine(
              icon: Icons.security_outlined,
              text: _systemAccessText(context),
            ),
            const SizedBox(height: 10),
            _StatusLine(
              icon: _hasReadings
                  ? Icons.monitor_heart_outlined
                  : Icons.hourglass_empty_rounded,
              text: _hasReadings
                  ? tr(
                      'BIL has received health readings.',
                      'وصلت قراءات صحية إلى BIL.',
                    )
                  : connectedHealthNoRecentReadingsText(context),
            ),
            const SizedBox(height: 14),
            if (isIos || isAndroid) ...[
              OutlinedButton.icon(
                key: const Key('connected-health-review-access'),
                onPressed: () async => onReviewAccess(),
                icon: Icon(
                  isIos
                      ? Icons.health_and_safety_outlined
                      : Icons.settings_outlined,
                ),
                label: Text(
                  isIos
                      ? tr(
                          'Review Apple Health access',
                          'مراجعة الوصول إلى Apple Health',
                        )
                      : tr(
                          'Open Health Connect settings',
                          'فتح إعدادات Health Connect',
                        ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                key: const Key('connected-health-refresh-access-status'),
                onPressed: snapshot.isBusy ? null : () async => onRefresh(),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('Refresh status', 'تحديث الحالة')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 10, top: 2),
        child: Icon(
          icon,
          size: 19,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(height: 1.35),
          ),
        ),
      ),
    ],
  );
}
