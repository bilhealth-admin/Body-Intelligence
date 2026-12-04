part of 'web_diary_app.dart';

extension _WebDiaryPortionAction on _WebDiaryPageState {
  Future<void> _portion({Food? add, MealItem? edit}) => _act(() async {
    final date = _date, meal = _meal;
    if (date == null) return null;
    final assignment = _selection.assignmentForWrite(widget.clock());
    var quantity = '${edit?.quantity ?? add!.servingSize}';
    var submitted = false;
    final saved = await showDialog<double>(
      context: context,
      builder: (context) => BilPearlMaterialAlertDialog(
        title: Text(_text(context, 'Quantity', 'الكمية')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(MaterialLocalizations.of(context).formatFullDate(date)),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (value) => quantity = value,
              decoration: InputDecoration(
                labelText:
                    add?.servingUnit ??
                    _text(context, 'Existing unit', 'الوحدة الحالية'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (submitted) return;
              submitted = true;
              Navigator.pop(context);
            },
            child: Text(_text(context, 'Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () {
              if (submitted) return;
              final amount = parseNutritionNumber(quantity);
              if (amount != null && amount > 0 && amount <= 100000) {
                submitted = true;
                Navigator.pop(context, amount);
              }
            },
            child: Text(_text(context, 'Save', 'حفظ')),
          ),
        ],
      ),
    );
    if (!_current || saved == null) return null;
    final evidence =
        edit == null &&
            assignment != null &&
            assignment.dayKey == dayKeyFor(date)
        ? await captureLocalDiaryDayEvidence(
            assignment,
            occurredAt: widget.clock(),
          )
        : null;
    if (!_current) return null;
    await _database.transaction(() async {
      if (!_current) throw StateError('The diary owner changed.');
      if (edit != null) {
        await _meals.updateMealItem(id: edit.id, quantity: saved);
      } else {
        await _meals.addReviewedMealItemsAtomically(
          date: date,
          mealType: meal,
          items: [(foodId: add!.id, quantity: saved)],
          quantitiesInGrams: add.servingUnit == 'g',
          dayEvidence: evidence,
        );
      }
      if (!_current) throw StateError('The diary owner changed.');
    });
    if (!mounted || !_current) return null;
    _query.clear();
    _results = const [];
    _searchTicket++;
    return _message(
      'Saved on this device. Sync to update your other device.',
      'حُفظ على هذا الجهاز. زامِن لتحديث جهازك الآخر.',
    );
  });
}
