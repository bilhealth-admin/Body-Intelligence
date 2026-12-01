import '../../../shared/widgets/bil_page_heading.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/bil_pinned_header_body.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/widgets/calendar/bil_crystal_date_picker.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../daily_log/presentation/meal_item_evidence_presenter.dart';
import '../../foods/providers/food_provider.dart';
import '../services/food_presentation_localizer.dart';
import 'nutrition_entry_fields.dart';

class MealCopyPage extends ConsumerStatefulWidget {
  const MealCopyPage({
    required this.source,
    required this.initialDate,
    super.key,
  });
  final MealWithItems source;
  final DateTime initialDate;
  @override
  ConsumerState<MealCopyPage> createState() => _MealCopyPageState();
}

class _MealCopyPageState extends ConsumerState<MealCopyPage> {
  late MealRepository _repository;
  late DateTime _date;
  late String _type;
  final _additionalDates = <DateTime>{};
  HistoricalMealCopyReceipt? _receipt;
  bool _undone = false;
  bool _saving = false, _append = false, _retired = false;
  String? _error;
  String t(String en, String ar) => nutritionEntryText(context, en, ar);
  bool get _current =>
      mounted &&
      !_retired &&
      identical(_repository, ref.read(mealRepositoryProvider));
  @override
  void initState() {
    super.initState();
    _repository = ref.read(mealRepositoryProvider);
    _date = DateUtils.dateOnly(widget.initialDate);
    _type = widget.source.meal.type;
  }

  Future<void> _save() async {
    if (!_current || _saving || _receipt != null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final receipt = await _repository.copyHistoricalMealToDates(
        source: widget.source,
        dates: [_date, ..._additionalDates],
        destinationMealType: _type,
        appendToExisting: _append,
      );
      if (_current) setState(() => _receipt = receipt);
    } on Object catch (error) {
      if (_current) {
        final stale =
            error is CoachMealConflict &&
            error.reason == CoachMealConflictReason.staleItem;
        setState(
          () => _error = stale
              ? t(
                  'This meal changed. Reopen it to review the current foods.',
                  'تغيّرت هذه الوجبة. أعد فتحها لمراجعة الأطعمة الحالية.',
                )
              : t(
                  'Could not copy. Check for closed days, food already in the destination, or a missing source food.',
                  'تعذر النسخ. راجع الأيام المغلقة أو وجود طعام في الوجهة أو فقدان صنف من المصدر.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addDate() async {
    if (!_current || _saving || _receipt != null) return;
    final picked = await showBilCrystalDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_date.year < 2000 ? _date.year : 2000),
      lastDate: DateTime(_date.year > 2100 ? _date.year : 2100, 12, 31),
      helpText: t('Choose another copy date', 'اختر تاريخ نسخ آخر'),
      confirmText: t('Add date', 'أضف التاريخ'),
    );
    if (!_current || picked == null) return;
    final date = DateUtils.dateOnly(picked);
    setState(() {
      _error = null;
      if (date == _date || !_additionalDates.add(date)) {
        _error = t(
          'That date is already selected.',
          'هذا التاريخ محدد بالفعل.',
        );
      }
    });
  }

  Future<void> _undo(HistoricalMealCopyReceipt receipt) async {
    if (!_current || _undone || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repository.undoHistoricalMealCopy(receipt);
      if (_current) setState(() => _undone = true);
    } on Object {
      if (_current) {
        setState(
          () => _error = t(
            'The copy could not be undone. Check for edits or closed diary days. Your entries were kept.',
            'تعذر التراجع عن النسخ. راجع التعديلات أو الأيام المغلقة. بقيت سجلاتك محفوظة.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(mealRepositoryProvider, (previous, next) {
      if (!identical(previous, next)) setState(() => _retired = true);
    });
    final title = t('Copy previous meal', 'نسخ وجبة سابقة');
    if (_retired) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: Text(
            t(
              'Account changed. Reopen the meal.',
              'تغيّر الحساب. أعد فتح الوجبة.',
            ),
          ),
        ),
      );
    }
    final receipt = _receipt;
    final enabled = !_saving && receipt == null;
    final dates = receipt?.dates ?? ([_date, ..._additionalDates]..sort());
    final localizations = MaterialLocalizations.of(context);
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: BilPinnedHeaderBody(
          header: Padding(
            key: const Key('meal-copy-pinned-header'),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.source.meal.name,
                  style: bilPageHeadingStyle(context),
                ),
                Text(localizations.formatFullDate(widget.source.meal.date)),
              ],
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              for (final item in widget.source.items)
                ListTile(
                  title: Text(
                    widget.source.foodsById[item.foodId] == null
                        ? t('Saved food', 'طعام مسجّل')
                        : FoodPresentationLocalizer.foodName(
                            name: widget.source.foodsById[item.foodId]!.name,
                            arabicName: widget
                                .source
                                .foodsById[item.foodId]!
                                .arabicName,
                            localeTag: locale,
                            isCustom:
                                widget.source.foodsById[item.foodId]!.isCustom,
                            source:
                                widget.source.foodsById[item.foodId]!.source,
                          ),
                  ),
                  trailing: Text(
                    MealItemEvidencePresenter.quantityLabel(
                      item: item,
                      languageCode: Localizations.localeOf(
                        context,
                      ).languageCode,
                    ),
                  ),
                ),
              const Divider(),
              nutritionDestinationFields(
                context,
                date: _date,
                type: _type,
                enabled: enabled,
                onDate: (date) {
                  if (!_current) return;
                  setState(() {
                    _date = DateUtils.dateOnly(date);
                    _additionalDates.remove(_date);
                    _error = null;
                  });
                },
                onType: (type) => setState(() => _type = type),
              ),
              const SizedBox(height: 12),
              Text(
                t('Selected copy dates', 'تواريخ النسخ المحددة'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final date in dates)
                    InputChip(
                      key: ValueKey(('meal-copy-date', date)),
                      label: Text(localizations.formatMediumDate(date)),
                      onDeleted: !enabled || date == _date
                          ? null
                          : () => setState(() {
                              _additionalDates.remove(date);
                              _error = null;
                            }),
                      deleteButtonTooltipMessage: t(
                        'Remove date',
                        'إزالة التاريخ',
                      ),
                    ),
                ],
              ),
              if (receipt == null)
                TextButton.icon(
                  key: const Key('add-meal-copy-date'),
                  onPressed:
                      enabled &&
                          dates.length < HistoricalMealCopyReceipt.maximumDates
                      ? _addDate
                      : null,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(t('Add another date', 'أضف تاريخًا آخر')),
                ),
              CheckboxListTile(
                value: _append,
                onChanged: enabled
                    ? (value) => setState(() => _append = value == true)
                    : null,
                title: Text(
                  t(
                    'Append if this meal already contains food',
                    'ضمّها إلى الأطعمة الموجودة إن كانت الوجهة تحتوي على وجبة',
                  ),
                ),
                subtitle: Text(
                  t(
                    'Your selection applies to every date shown above.',
                    'ينطبق اختيارك على جميع التواريخ أعلاه.',
                  ),
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (receipt == null)
                FilledButton.icon(
                  key: const Key('confirm-copy-selected-meal'),
                  onPressed: enabled ? _save : null,
                  icon: const Icon(Icons.content_copy),
                  label: Text(
                    _saving
                        ? t('Copying…', 'جارٍ النسخ…')
                        : t('Confirm copy', 'تأكيد النسخ'),
                  ),
                )
              else ...[
                Text(
                  _undone
                      ? t('Copy undone.', 'تم التراجع عن النسخ.')
                      : t('Meal copied.', 'تم نسخ الوجبة.'),
                  key: const Key('meal-copy-result'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (!_undone)
                  TextButton.icon(
                    key: const Key('undo-meal-copy'),
                    onPressed: _saving ? null : () => _undo(receipt),
                    icon: const Icon(Icons.undo),
                    label: Text(t('Undo copy', 'تراجع عن النسخ')),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
