import '../../../shared/widgets/bil_page_heading.dart';
import '../../../shared/widgets/bil_pinned_header_body.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/bil_semantic_icons.dart';
import '../../../shared/widgets/bil_wordmark.dart';
import '../../nutrition/presentation/nutrition_entry_fields.dart';

typedef QuickMacroCopy = String Function(String english, String arabic);

final class QuickMacroDraft {
  const QuickMacroDraft({
    required this.calories,
    required this.protein,
    required this.carbohydrates,
    required this.fat,
    required this.caloriesKnown,
    required this.proteinKnown,
    required this.carbohydratesKnown,
    required this.fatKnown,
    required this.time,
  });

  final double calories;
  final double protein;
  final double carbohydrates;
  final double fat;
  final bool caloriesKnown;
  final bool proteinKnown;
  final bool carbohydratesKnown;
  final bool fatKnown;
  final TimeOfDay time;
}

Future<bool?> showQuickMacroEntryDialog({
  required BuildContext context,
  required QuickMacroCopy copy,
  required String mealLabel,
  required Future<void> Function(QuickMacroDraft draft) onSave,
  TimeOfDay? initialTime,
  bool requireCalories = false,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _QuickMacroEntryDialog(
      copy: copy,
      mealLabel: mealLabel,
      onSave: onSave,
      initialTime: initialTime,
      requireCalories: requireCalories,
    ),
  );
}

class _QuickMacroEntryDialog extends StatefulWidget {
  const _QuickMacroEntryDialog({
    required this.copy,
    required this.mealLabel,
    required this.onSave,
    required this.requireCalories,
    this.initialTime,
  });

  final QuickMacroCopy copy;
  final String mealLabel;
  final Future<void> Function(QuickMacroDraft draft) onSave;
  final TimeOfDay? initialTime;
  final bool requireCalories;

  @override
  State<_QuickMacroEntryDialog> createState() => _QuickMacroEntryDialogState();
}

class _QuickMacroEntryDialogState extends State<_QuickMacroEntryDialog> {
  final formKey = GlobalKey<FormState>();
  final controllers = List.generate(4, (_) => TextEditingController());
  late TimeOfDay time = widget.initialTime ?? TimeOfDay.now();
  bool saving = false;
  String? saveError;

  @override
  void dispose() {
    for (final controller in controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final mealLabel = widget.mealLabel;
    final onSave = widget.onSave;
    final dialogContext = context;
    String? validateNumber(
      String? raw,
      double maximum, {
      bool mandatory = false,
    }) {
      final normalized = canonicalNutritionNumberInput(raw ?? '');
      if (normalized.isEmpty) {
        return mandatory ? copy('Required', 'مطلوب') : null;
      }
      final parsed = double.tryParse(normalized);
      if (parsed == null ||
          !parsed.isFinite ||
          parsed < 0 ||
          parsed > maximum) {
        return copy('Enter a non-negative number.', 'أدخل رقمًا غير سالب.');
      }
      return null;
    }

    final calories = (
      label: copy('Calories', 'السعرات'),
      max: 10000.0,
      i: 0,
      suffix: 'kcal',
    );
    final protein = (
      label: copy('Protein', 'البروتين'),
      max: 2000.0,
      i: 1,
      suffix: 'g',
    );
    final carbohydrate = (
      label: copy('Carbohydrates', 'الكربوهيدرات'),
      max: 2000.0,
      i: 2,
      suffix: 'g',
    );
    final fat = (
      label: widget.requireCalories
          ? copy('Total fat', 'الدهون الكلية')
          : copy('Fat', 'الدهون'),
      max: 2000.0,
      i: 3,
      suffix: 'g',
    );
    final fields = [
      calories,
      if (widget.requireCalories) ...[
        fat,
        carbohydrate,
        protein,
      ] else ...[
        protein,
        carbohydrate,
        fat,
      ],
    ];
    bool fieldRequired(int index) => widget.requireCalories && index == 0;
    final valid =
        !widget.requireCalories ||
        (fields.every(
              (field) =>
                  validateNumber(
                    controllers[field.i].text,
                    field.max,
                    mandatory: fieldRequired(field.i),
                  ) ==
                  null,
            ) &&
            controllers.any(
              (entry) =>
                  (double.tryParse(canonicalNutritionNumberInput(entry.text)) ??
                      0) >
                  0,
            ));

    Future<void> save() async {
      if (saving || !mounted || !valid) return;
      if (!formKey.currentState!.validate()) return;
      final known = controllers
          .map((entry) => entry.text.trim().isNotEmpty)
          .toList(growable: false);
      final values = controllers
          .map((entry) {
            final raw = entry.text.trim();
            return raw.isEmpty
                ? 0.0
                : double.parse(canonicalNutritionNumberInput(raw));
          })
          .toList(growable: false);
      if (values.every((entry) => entry == 0)) {
        setState(
          () => saveError = copy(
            'Enter at least one valid calorie or macro value.',
            'أدخل قيمة صحيحة واحدة على الأقل للسعرات أو المغذيات.',
          ),
        );
        return;
      }
      FocusScope.of(dialogContext).unfocus();
      setState(() {
        saving = true;
        saveError = null;
      });
      try {
        await onSave(
          QuickMacroDraft(
            calories: values[0],
            protein: values[1],
            carbohydrates: values[2],
            fat: values[3],
            caloriesKnown: known[0],
            proteinKnown: known[1],
            carbohydratesKnown: known[2],
            fatKnown: known[3],
            time: time,
          ),
        );
        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
      } catch (_) {
        if (dialogContext.mounted) {
          setState(() {
            saving = false;
            saveError = copy(
              'Could not save this entry. Try again.',
              'تعذر حفظ هذه الإضافة. حاول مرة أخرى.',
            );
          });
        }
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: !saving,
      child: BilPearlMaterialDialog(
        key: const Key('quick-macro-dialog'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 720),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? const [Color(0xFF0B1220), Color(0xFF111E35)]
                    : const [Color(0xFFF9FBFF), Color(0xFFEAF1FF)],
              ),
            ),
            child: Form(
              key: formKey,
              child: BilPinnedHeaderBody(
                shrinkWrap: true,
                header: Padding(
                  key: const Key("quick-macro-pinned-heading"),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        copy('Quick Add macros', 'إضافة المغذيات سريعًا'),
                        style: bilPageHeadingStyle(context),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
                body: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const BilFullWordmark(
                        key: Key('quick-macro-wordmark'),
                        height: 32,
                        alignment: Alignment.center,
                      ),
                      const SizedBox(height: 14),
                      _InfoTile(
                        kind: BilSemanticIconKind.meal,
                        label: copy('Meal', 'الوجبة'),
                        value: mealLabel,
                      ),
                      const SizedBox(height: 10),
                      for (final field in fields)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextFormField(
                            key: Key('quick-macro-field-${field.i}'),
                            controller: controllers[field.i],
                            enabled: !saving,
                            onChanged: widget.requireCalories
                                ? (_) => setState(() {})
                                : null,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: field.i == fields.last.i
                                ? TextInputAction.done
                                : TextInputAction.next,
                            onFieldSubmitted: (_) {
                              if (field.i != fields.last.i) {
                                FocusScope.of(context).nextFocus();
                              }
                            },
                            decoration: InputDecoration(
                              labelText: field.label,
                              helperText: fieldRequired(field.i)
                                  ? copy('Required', 'مطلوب')
                                  : null,
                              suffixText: field.suffix,
                              filled: true,
                              fillColor: scheme.surface.withValues(alpha: .82),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            autovalidateMode: widget.requireCalories
                                ? AutovalidateMode.onUserInteraction
                                : AutovalidateMode.disabled,
                            validator: (raw) => validateNumber(
                              raw,
                              field.max,
                              mandatory: fieldRequired(field.i),
                            ),
                          ),
                        ),
                      _InfoTile(
                        kind: BilSemanticIconKind.time,
                        label: copy('Time', 'الوقت'),
                        value: time.format(context),
                        enabled: !saving,
                        onTap: saving
                            ? null
                            : () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: time,
                                );
                                if (mounted && picked != null) {
                                  setState(() => time = picked);
                                }
                              },
                      ),
                      if (saveError != null) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            saveError!,
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: saving
                                  ? null
                                  : () => Navigator.pop(dialogContext, false),
                              child: Text(copy('Cancel', 'إلغاء')),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              key: const Key('quick-macro-confirm'),
                              onPressed: saving || !valid ? null : save,
                              child: saving
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: BilFeatureWelcomeStatus(),
                                    )
                                  : widget.requireCalories
                                  ? Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(copy('Add', 'إضافة')),
                                        ),
                                      ],
                                    )
                                  : Text(copy('Add', 'إضافة')),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.kind,
    required this.label,
    required this.value,
    this.enabled = true,
    this.onTap,
  });
  final BilSemanticIconKind kind;
  final String label;
  final String value;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: .78),
    borderRadius: BorderRadius.circular(16),
    child: ListTile(
      dense: true,
      enabled: enabled,
      onTap: onTap,
      horizontalTitleGap: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: BilSemanticIconBadge(
        kind: kind,
        size: 36,
        iconSize: 20,
        shape: BoxShape.rectangle,
      ),
      title: Text(label),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 150),
        child: Text(value, overflow: TextOverflow.ellipsis),
      ),
    ),
  );
}
