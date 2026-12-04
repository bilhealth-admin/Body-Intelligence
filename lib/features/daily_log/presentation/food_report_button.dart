import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../data/database/app_database.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../domain/food_report_draft.dart';

/// Opens a draft in the user's own mail app for review and sending.
class FoodReportButton extends StatelessWidget {
  const FoodReportButton({super.key, required this.food});

  final Food food;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: TextButton.icon(
      key: const Key('food-log-report-food'),
      icon: const Icon(Icons.flag_outlined, size: 16),
      label: Text(_text(context, 'Report food data', 'أبلغ عن بيانات الطعام')),
      onPressed: () => _reviewDraft(context),
    ),
  );

  Future<void> _reviewDraft(BuildContext context) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text(
          _text(dialogContext, 'Report food data', 'أبلغ عن بيانات الطعام'),
        ),
        content: Text(
          _text(
            dialogContext,
            'Your mail app will open a draft with the food name, source and any barcode. Review it and describe the correction before sending.',
            'سيفتح تطبيق البريد مسودة فيها اسم الطعام ومصدره والباركود إن وجد. راجعها واشرح التصحيح قبل الإرسال.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.strings.text('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              _text(dialogContext, 'Open mail draft', 'افتح مسودة البريد'),
            ),
          ),
        ],
      ),
    );
    if (approved != true || !context.mounted) return;
    try {
      if (await launchUrl(
        foodReportDraft(food),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // A device without a mail handler can still use the displayed address.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          context.strings.text(
            'Email support@bilhealth.com from your mail app.',
          ),
        ),
      ),
    );
  }

  String _text(BuildContext context, String english, String arabic) =>
      Localizations.localeOf(context).languageCode == 'ar'
      ? arabic
      : context.strings.text(english);
}
