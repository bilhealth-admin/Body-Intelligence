import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/localization/diary_meal_slot_copy.dart';
import '../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../daily_log/domain/diary_meal_slot.dart';
import '../daily_log/domain/food_log_meal_selector.dart';
import '../daily_log/providers/diary_meal_slots_provider.dart';

class DiaryMealSlotsPage extends ConsumerStatefulWidget {
  const DiaryMealSlotsPage({super.key});

  @override
  ConsumerState<DiaryMealSlotsPage> createState() => _DiaryMealSlotsPageState();
}

class _DiaryMealSlotsPageState extends ConsumerState<DiaryMealSlotsPage> {
  bool _saving = false;

  Future<void> _write(Future<bool> Function(bool Function()) update) async {
    if (_saving) return;
    final owner = ref.read(diaryMealSlotsRepositoryProvider);
    bool current() =>
        mounted && identical(owner, ref.read(diaryMealSlotsRepositoryProvider));
    setState(() => _saving = true);
    try {
      if (!await update(current) && current()) _showSaveError();
    } on Object {
      if (current()) _showSaveError();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSaveError() => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(context.strings.text('Could not save changes.'))),
  );

  Future<void> _nameSlot([DiaryMealSlot? slot]) async {
    final owner = ref.read(diaryMealSlotsRepositoryProvider);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _MealSlotNameDialog(initial: slot?.displayName),
    );
    if (name == null ||
        !mounted ||
        !identical(owner, ref.read(diaryMealSlotsRepositoryProvider))) {
      return;
    }
    await _write(
      (current) => slot == null
          ? owner.add(name, isCurrent: current)
          : owner.rename(slot.id, name, isCurrent: current),
    );
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.strings;
    final slots = ref.watch(diaryMealSlotsProvider);
    final repository = ref.watch(diaryMealSlotsRepositoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(diaryMealSlotsLabel(context)),
        actions: [
          IconButton(
            key: const Key('diary-meal-slots-add'),
            tooltip: copy.text('Add'),
            onPressed: _saving || slots.isLoading || slots.hasError
                ? null
                : _nameSlot,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: slots.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(diaryMealSlotsProvider),
            child: Text(copy.text('Retry')),
          ),
        ),
        data: (rows) {
          final active = rows.where((row) => !row.archived).toList();
          final archived = rows.where((row) => row.archived);
          Widget row(DiaryMealSlot slot, {int? index}) {
            final title =
                slot.displayName ?? copy.text(foodLogMealTitle(slot.id));
            return ListTile(
              key: ValueKey('diary-meal-slot-${slot.id}'),
              title: Text(title),
              subtitle: slot.isLegacy
                  ? null
                  : Text(copy.text('On this device')),
              onTap: _saving ? null : () => _nameSlot(slot),
              trailing: PopupMenuButton<_SlotAction>(
                key: ValueKey('diary-meal-slot-menu-${slot.id}'),
                enabled: !_saving,
                onSelected: (action) {
                  if (!identical(
                    repository,
                    ref.read(diaryMealSlotsRepositoryProvider),
                  )) {
                    return;
                  }
                  switch (action) {
                    case _SlotAction.rename:
                      _nameSlot(slot);
                    case _SlotAction.up:
                    case _SlotAction.down:
                      _write(
                        (current) => repository.move(
                          slot.id,
                          action == _SlotAction.up ? -1 : 1,
                          isCurrent: current,
                        ),
                      );
                    case _SlotAction.archive:
                    case _SlotAction.restore:
                      _write(
                        (current) => repository.setArchived(
                          slot.id,
                          action == _SlotAction.archive,
                          isCurrent: current,
                        ),
                      );
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _SlotAction.rename,
                    child: Text(copy.text('Edit')),
                  ),
                  if (index != null && index > 0)
                    PopupMenuItem(
                      value: _SlotAction.up,
                      child: Text(copy.text('Move up')),
                    ),
                  if (index != null && index + 1 < active.length)
                    PopupMenuItem(
                      value: _SlotAction.down,
                      child: Text(copy.text('Move down')),
                    ),
                  if (slot.archived)
                    PopupMenuItem(
                      value: _SlotAction.restore,
                      child: Text(copy.text('Restore')),
                    )
                  else if (active.length > 1)
                    PopupMenuItem(
                      value: _SlotAction.archive,
                      child: Text(
                        diaryMealSlotCopy(
                          Localizations.localeOf(context),
                        ).archive,
                      ),
                    ),
                ],
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final (index, slot) in active.indexed)
                row(slot, index: index),
              if (archived.isNotEmpty) ...[
                const Divider(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    diaryMealSlotCopy(Localizations.localeOf(context)).archived,
                  ),
                ),
                for (final slot in archived) row(slot),
              ],
            ],
          );
        },
      ),
    );
  }
}

enum _SlotAction { rename, up, down, archive, restore }

String diaryMealSlotsLabel(BuildContext context) =>
    diaryMealSlotCopy(Localizations.localeOf(context)).title;

class _MealSlotNameDialog extends StatefulWidget {
  const _MealSlotNameDialog({this.initial});

  final String? initial;

  @override
  State<_MealSlotNameDialog> createState() => _MealSlotNameDialogState();
}

class _MealSlotNameDialogState extends State<_MealSlotNameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.strings;
    return BilPearlAlertDialog(
      title: Text(diaryMealSlotsLabel(context)),
      content: TextField(
        key: const Key('diary-meal-slot-name'),
        autofocus: true,
        controller: _name,
        maxLength: 40,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: copy.text('Name')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(copy.text('Cancel')),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, _name.text.trim()),
          child: Text(copy.text('Save')),
        ),
      ],
    );
  }
}
