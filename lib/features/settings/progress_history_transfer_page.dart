import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/localization/runtime_copy_fasting_history.dart';
import '../../app/services/data_export_service.dart';
import '../../app/services/progress_history_csv.dart';
import '../../app/services/progress_history_transfer.dart';
import '../../data/database/database_provider.dart';
import '../../shared/widgets/bil_page_heading.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/calendar/bil_crystal_date_picker.dart';
import '../analytics/weekly_report_provider.dart';
import '../connected_health/providers/connected_health_provider.dart'
    show connectedHealthGatewayProvider, readCachedConnectedWorkoutDays;
import '../profile/providers/profile_auth_identity_provider.dart';

class ProgressHistoryTransferPage extends ConsumerStatefulWidget {
  const ProgressHistoryTransferPage({this.chooseFile, super.key});

  final Future<XFile?> Function()? chooseFile;

  @override
  ConsumerState<ProgressHistoryTransferPage> createState() =>
      _ProgressHistoryTransferPageState();
}

class _ProgressHistoryTransferPageState
    extends ConsumerState<ProgressHistoryTransferPage> {
  static const _csvGroup = XTypeGroup(
    label: 'CSV',
    extensions: ['csv'],
    mimeTypes: ['text/csv', 'text/comma-separated-values'],
    uniformTypeIdentifiers: ['public.comma-separated-values-text'],
  );

  ProgressHistoryTransfer? _transfer;
  ProgressHistoryPreview? _preview;
  ProgressHistoryPendingUndo? _undo;
  ({String text, bool report, int count})? _prepared;
  String? _filename;
  String? _notice;
  int? _cachedWorkoutMatches;
  DateTime? _from;
  DateTime? _to;
  var _visit = 0;
  var _busy = false;

  String _text(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar'
      ? ar
      : context.strings.text(en);

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      profileAuthIdentityProvider,
      (_, _) => _bind(),
      fireImmediately: true,
    );
    ref.listenManual(databaseProvider, (_, _) => _bind());
  }

  void _bind() {
    if (!mounted) return;
    final identity = ref.read(profileAuthIdentityProvider);
    final database = ref.read(databaseProvider);
    final ready =
        identity.asData?.value.ownerId == database.localOwnerId &&
        !identity.isLoading &&
        !identity.hasError &&
        identity.asData != null;
    final currentTransfer = _transfer;
    if (ready &&
        currentTransfer != null &&
        identical(database, currentTransfer.database) &&
        currentTransfer.isCurrent()) {
      return;
    }
    final visit = ++_visit;

    bool current() {
      if (!mounted ||
          _visit != visit ||
          !identical(database, ref.read(databaseProvider))) {
        return false;
      }
      final live = ref.read(profileAuthIdentityProvider);
      return !live.isLoading &&
          !live.hasError &&
          live.asData != null &&
          live.asData!.value.ownerId == database.localOwnerId;
    }

    final transfer = ready
        ? ProgressHistoryTransfer(
            database,
            isCurrent: current,
            readConnectedWorkoutDays: (days) async {
              if (!current()) throw const ProgressHistoryOwnerChanged();
              final gateway = ref.read(connectedHealthGatewayProvider);
              final matches = await readCachedConnectedWorkoutDays(
                gateway,
                days,
              );
              if (!current()) throw const ProgressHistoryOwnerChanged();
              _cachedWorkoutMatches = matches?.length;
              return matches ?? const <String>{};
            },
          )
        : null;
    setState(() {
      _transfer = transfer;
      _preview = null;
      _undo = null;
      _prepared = null;
      _filename = null;
      _notice = null;
      _cachedWorkoutMatches = null;
      _busy = false;
    });
    if (transfer != null) _loadUndo(transfer);
  }

  bool _active(ProgressHistoryTransfer transfer) =>
      mounted && identical(_transfer, transfer) && transfer.isCurrent();

  Future<void> _loadUndo(ProgressHistoryTransfer transfer) async {
    try {
      final undo = await transfer.pendingUndo();
      if (_active(transfer)) setState(() => _undo = undo);
    } on ProgressHistoryOwnerChanged {
      return;
    } on Object {
      if (_active(transfer)) {
        setState(
          () => _notice = _text(
            'The most recent import receipt could not be read.',
            'تعذّر قراءة إيصال آخر عملية استيراد.',
          ),
        );
      }
    }
  }

  Future<void> _perform(
    Future<void> Function(ProgressHistoryTransfer) action,
  ) async {
    final transfer = _transfer;
    if (transfer == null || _busy || !_active(transfer)) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await action(transfer);
    } on ProgressHistoryOwnerChanged {
      return;
    } on FormatException {
      if (_active(transfer)) {
        setState(
          () => _notice = _text(
            'Choose a supported BIL or MyFitnessPal CSV file.',
            'اختر ملف CSV مدعومًا من BIL أو MyFitnessPal.',
          ),
        );
      }
    } on Object {
      if (_active(transfer)) {
        setState(
          () => _notice = _text(
            'Could not finish this action. Try again.',
            'تعذّر إتمام الإجراء. حاول مرة أخرى.',
          ),
        );
      }
    } finally {
      if (_active(transfer)) setState(() => _busy = false);
    }
  }

  Future<void> _pickCsv() => _perform((transfer) async {
    final file =
        await (widget.chooseFile?.call() ??
            openFile(acceptedTypeGroups: const [_csvGroup]));
    if (file == null || !_active(transfer)) return;
    setState(() {
      _filename = null;
      _preview = null;
      _cachedWorkoutMatches = null;
    });
    final builder = BytesBuilder(copy: false);
    await for (final part in file.openRead()) {
      if (!_active(transfer)) return;
      if (builder.length + part.length > ProgressHistoryCsv.maxBytes) {
        throw const FormatException('progress_csv_size');
      }
      builder.add(part);
    }
    final document = await compute(
      ProgressHistoryCsv.decode,
      builder.takeBytes(),
    );
    if (!_active(transfer)) return;
    final preview = await transfer.preview(document);
    if (!_active(transfer)) return;
    setState(() {
      _filename = file.name;
      _preview = preview;
    });
  });

  Future<void> _import() async {
    final transfer = _transfer;
    final approved = _preview;
    if (transfer == null || approved == null || !_active(transfer) || _busy) {
      return;
    }
    final inserts = approved.count(ProgressHistoryOutcome.insert);
    final agreed = await _confirm(
      _text('Import progress records?', 'هل تستورد سجلات التقدّم؟'),
      _text(
        '${inserts == 1 ? 'One new record' : '$inserts new records'} will be added. Conflicting and unsupported entries will be skipped.',
        'سيُضاف $inserts من السجلات الجديدة، وستُتخطى السجلات المتعارضة أو غير المدعومة.',
      ),
      _text('Import records', 'استيراد السجلات'),
    );
    if (agreed != true ||
        !_active(transfer) ||
        !identical(_preview, approved)) {
      return;
    }
    await _perform((_) async {
      try {
        final result = await transfer.commit(approved);
        if (!_active(transfer)) return;
        if (result.imported > 0 &&
            approved.rows.any(
              (row) =>
                  row.outcome == ProgressHistoryOutcome.insert &&
                  row.input.value?.kind == ProgressHistoryKind.fasting,
            )) {
          ref.invalidate(weeklyReportProvider);
        }
        setState(() {
          _preview = null;
          _filename = null;
          _notice = _text(
            'Imported ${result.imported}. Duplicates ${result.duplicate}. Conflicts ${result.conflict}. Invalid or unsupported ${result.invalid + result.unsupported}.',
            'استُورد ${result.imported}. المكرّر ${result.duplicate}. المتعارض ${result.conflict}. غير الصالح أو المدعوم ${result.invalid + result.unsupported}.',
          );
        });
        await _loadUndo(transfer);
      } on ProgressHistoryPreviewChanged {
        if (!_active(transfer)) return;
        final fresh = await transfer.preview(approved.document);
        if (!_active(transfer)) return;
        setState(() {
          _preview = fresh;
          _notice = _text(
            'Records changed. Review the refreshed preview.',
            'تغيّرت السجلات. راجع المعاينة المحدّثة.',
          );
        });
      }
    });
  }

  Future<void> _undoImport() async {
    final transfer = _transfer;
    final batch = _undo;
    if (transfer == null || batch == null || !_active(transfer) || _busy) {
      return;
    }
    final confirmed = await _confirm(
      _text('Undo the last import?', 'هل تتراجع عن آخر استيراد؟'),
      _text(
        'Undo removes records that this import created and that you have not edited since.',
        'يحذف التراجع السجلات التي أنشأها هذا الاستيراد والتي لم تعدّلها بعده.',
      ),
      _text('Undo import', 'التراجع عن الاستيراد'),
    );
    if (confirmed != true || !_active(transfer) || _undo?.id != batch.id) {
      return;
    }
    await _perform((_) async {
      final undone = await transfer.undo(batch.id);
      if (!_active(transfer)) return;
      if (batch.includesFasting && undone.removed > 0) {
        ref.invalidate(weeklyReportProvider);
      }
      setState(() {
        _undo = null;
        _preview = null;
        _filename = null;
        _notice = _text(
          'Removed ${undone.removed}. Left ${undone.kept} edited or unavailable records.',
          'أُزيل ${undone.removed}. بقي ${undone.kept} من السجلات المعدّلة أو غير المتاحة.',
        );
      });
    });
  }

  Future<bool?> _confirm(String title, String body, String action) =>
      showDialog<bool>(
        context: context,
        builder: (dialogContext) => BilPearlMaterialAlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_text('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      );

  Future<void> _selectDate(bool start) async {
    final transfer = _transfer;
    if (transfer == null || _busy) return;
    final date = await showBilCrystalDatePicker(
      context: context,
      initialDate: (start ? _from : _to) ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (date == null || !_active(transfer)) return;
    setState(() {
      if (start) {
        _from = date;
      } else {
        _to = date;
      }
      _prepared = null;
    });
  }

  Future<void> _prepareExport(bool report) => _perform((transfer) async {
    final rows = await transfer.export(from: _from, to: _to);
    if (!_active(transfer)) return;
    var value = '';
    if (report) {
      value = [
        _text('BIL progress history', 'سجل التقدّم في BIL'),
        for (final row in rows)
          '${row.dayKey} · ${_describe(row)}${row.note == null ? '' : '\n${row.note}'}',
      ].join('\n\n');
    } else {
      value = await compute(ProgressHistoryCsv.encode, rows);
      if (!_active(transfer)) return;
    }
    if (utf8.encode(value).length > ProgressHistoryCsv.maxBytes ||
        rows.length > ProgressHistoryCsv.maxRows) {
      setState(
        () => _notice = _text(
          'Choose a shorter date range.',
          'اختر نطاقًا زمنيًا أقصر.',
        ),
      );
      return;
    }
    setState(
      () => _prepared = (text: value, report: report, count: rows.length),
    );
  });

  String _describe(ProgressHistoryRecord record) {
    final locale = Localizations.localeOf(context);
    final number = NumberFormat('0.###', locale.toLanguageTag()).format;
    if (record.kind == ProgressHistoryKind.exerciseNotes) {
      return record.note ?? '';
    }
    if (record.completedFast case final fast?) {
      final target = FastingHistoryRuntimeCopy.text(
        FastingHistoryRuntimeCopy.editTarget,
        locale,
      );
      final duration = _describeImportedAmount(
        'durationMinutes',
        number(fast.duration.inMinutes),
      );
      return '${_text('Intermittent fasting', 'الصيام المتقطع')} · $duration · '
          '$target ${number(fast.targetHours)}';
    }
    if (record.kind == ProgressHistoryKind.mealSummary ||
        record.kind == ProgressHistoryKind.workout) {
      final label = record.kind == ProgressHistoryKind.mealSummary
          ? switch (record.label) {
              'breakfast' => _text('Breakfast', 'الفطور'),
              'lunch' => _text('Lunch', 'الغداء'),
              'dinner' => _text('Dinner', 'العشاء'),
              'snack' => _text('Snacks', 'الوجبات الخفيفة'),
              _ => record.label ?? '',
            }
          : record.label ?? '';
      return [
        label,
        if (record.portableWorkout case final workout?) ...[
          _text('Imported workout', 'تمرين مستورد'),
          if (workout.recordedAt case final time?)
            DateFormat.yMd(
              locale.toLanguageTag(),
            ).add_jm().format(time.toLocal()),
        ],
        for (final entry in record.values.entries)
          _describeImportedAmount(entry.key, number(entry.value)),
      ].join(' · ');
    }
    return record.kind == ProgressHistoryKind.weight
        ? '${number(record.values['weightKg'])} ${_text('kg', 'كغ')}'
        : [
            for (final entry in record.values.entries)
              '${_measurementLabel(entry.key)} ${number(entry.value)} ${_text('cm', 'سم')}',
          ].join(' · ');
  }

  String _describeImportedAmount(String key, String value) => switch (key) {
    'energyKcal' => '$value ${_text('kcal', 'سعرة')}',
    'proteinG' => '$value ${_text('g protein', 'غ بروتين')}',
    'carbohydrateG' => '$value ${_text('g carbs', 'غ كربوهيدرات')}',
    'fatG' => '$value ${_text('g fat', 'غ دهون')}',
    'fiberG' => '$value ${_text('g fiber', 'غ ألياف')}',
    'totalSugarsG' => '$value ${_text('g sugar', 'غ سكر')}',
    'sodiumMg' => '$value ${_text('mg sodium', 'مغ صوديوم')}',
    'saturatedFatG' => '$value ${_text('g saturated fat', 'غ دهون مشبعة')}',
    'durationMinutes' => '$value ${_text('min', 'دقيقة')}',
    'sets' => '$value ${_text('sets', 'مجموعات')}',
    'repsPerSet' => '$value ${_text('reps per set', 'تكرار لكل مجموعة')}',
    'weightKg' => '$value ${_text('kg', 'كغ')}',
    _ => value,
  };

  String _describeImport(
    ProgressHistoryDocument document,
  ) => switch (document.externalKind) {
    ProgressHistoryKind.mealSummary => _text(
      'Meal totals are added to the meal named in the file. Individual foods are unavailable in this file.',
      'تُضاف القيم الإجمالية إلى الوجبة المبيّنة في الملف. لا يتضمن هذا الملف الأطعمة بصورة منفردة.',
    ),
    ProgressHistoryKind.workout => _text(
      'Workouts keep the date from the file. Device steps and calorie adjustments are skipped.',
      'تحتفظ التمارين بتاريخها من الملف. تُتخطّى خطوات الأجهزة وتسويات السعرات.',
    ),
    _ =>
      document.isExerciseNotes
          ? _text(
              'Manual notes only. Workouts and device steps are skipped.',
              'الملاحظات اليدوية فقط. تُتخطّى التمارين وخطوات الجهاز.',
            )
          : _text(
              'Canonical units are kilograms and centimeters.',
              'وحدات الحفظ هي الكيلوغرام والسنتيمتر.',
            ),
  };

  String _describeWorkoutCoverage() {
    final matches = _cachedWorkoutMatches;
    if (matches == null) {
      return _text(
        'No connected-workout history is available to check. Review your device history before importing.',
        'لا يتوفر سجل تمارين جهاز متصل للمقارنة. راجع سجل جهازك قبل الاستيراد.',
      );
    }
    if (matches == 0) {
      return _text(
        'No matching days were found in saved device history. That history may be incomplete.',
        'لا توجد أيام مطابقة في سجل الجهاز المحفوظ. قد يكون السجل غير مكتمل.',
      );
    }
    return _text(
      'Saved device workouts overlap $matches days. Review the conflicts below.',
      'تتداخل تمارين الجهاز المحفوظة مع $matches من الأيام. راجع التعارضات أدناه.',
    );
  }

  String _measurementLabel(String key) => switch (key) {
    'neckCm' => _text('Neck', 'الرقبة'),
    'waistCm' => _text('Waist', 'الخصر'),
    'hipsCm' => _text('Hips', 'الوركان'),
    'chestCm' => _text('Chest', 'الصدر'),
    'armCm' => _text('Arm', 'الذراع'),
    'thighCm' => _text('Thigh', 'الفخذ'),
    _ => key,
  };

  String _status(ProgressHistoryOutcome result) => switch (result) {
    ProgressHistoryOutcome.insert => _text('New', 'جديد'),
    ProgressHistoryOutcome.conflict => _text('Conflict', 'متعارض'),
    ProgressHistoryOutcome.duplicate => _text('Duplicate', 'مكرّر'),
    ProgressHistoryOutcome.invalid => _text('Invalid', 'غير صالح'),
    ProgressHistoryOutcome.unsupported => _text('Unsupported', 'غير مدعوم'),
  };

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final prepared = _prepared;
    final enabled = _transfer != null && !_busy;
    final datesValid = _from == null || _to == null || !_from!.isAfter(_to!);
    final dateFormat = MaterialLocalizations.of(context).formatMediumDate;
    return Scaffold(
      appBar: AppBar(title: Text(_text('Progress history', 'سجل التقدّم'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              _text('Import progress', 'استيراد التقدّم'),
              style: bilPageHeadingStyle(context),
            ),
            Text(
              _text(
                'Review BIL progress or exercise notes, or MyFitnessPal meal summaries and workouts.',
                'راجع سجل التقدّم أو ملاحظات التمارين من BIL، أو ملخّصات الوجبات والتمارين من MyFitnessPal.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: enabled ? _pickCsv : null,
              icon: const Icon(Icons.file_upload_outlined),
              label: Text(_text('Choose CSV file', 'اختر ملف CSV')),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_notice != null)
              Text(_notice!, key: const Key('progress-transfer-result')),
            if (preview != null) ...[
              const SizedBox(height: 12),
              Text(_filename!, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(preview.document.columns.join(' · ')),
              Text(_describeImport(preview.document)),
              if (preview.document.externalKind == ProgressHistoryKind.workout)
                Text(
                  _describeWorkoutCoverage(),
                  key: const Key('progress-transfer-workout-coverage'),
                ),
              if (preview.document.ignoredColumns.isNotEmpty)
                Text(
                  '${_text('Skipped columns', 'الأعمدة المتخطاة')} · '
                  "${preview.document.ignoredColumns.join(' · ')}",
                ),
              if (preview.document.usesDeviceCalendar)
                Text(
                  _text(
                    'This file uses the current device calendar for timestamps.',
                    'يستخدم هذا الملف تقويم الجهاز الحالي للتواريخ الموقّتة.',
                  ),
                ),
              Wrap(
                spacing: 12,
                children: [
                  for (final result in ProgressHistoryOutcome.values)
                    Text('${_status(result)} ${preview.count(result)}'),
                ],
              ),
              for (final row in preview.rows.take(8))
                ListTile(
                  dense: true,
                  title: Text(
                    row.input.value?.dayKey ??
                        _text(
                          'Record ${row.input.row}',
                          'السجل ${row.input.row}',
                        ),
                  ),
                  subtitle: row.input.value == null
                      ? null
                      : Text(
                          _describe(row.input.value!),
                          maxLines: preview.document.isExerciseNotes ? 2 : null,
                          overflow: preview.document.isExerciseNotes
                              ? TextOverflow.ellipsis
                              : null,
                        ),
                  trailing: Text(_status(row.outcome)),
                ),
              FilledButton.tonal(
                onPressed:
                    enabled && preview.count(ProgressHistoryOutcome.insert) > 0
                    ? _import
                    : null,
                child: Text(_text('Review and import', 'راجع واستورد')),
              ),
            ],
            if (_undo case final batch?)
              OutlinedButton(
                onPressed: enabled ? _undoImport : null,
                child: Text(
                  _text(
                    'Undo import of ${batch.count} records',
                    'تراجع عن استيراد ${batch.count} من السجلات',
                  ),
                ),
              ),
            const SizedBox(height: 26),
            Text(
              _text('Export progress', 'تصدير التقدّم'),
              style: bilPageHeadingStyle(context),
            ),
            ListTile(
              title: Text(_text('Start date', 'تاريخ البداية')),
              subtitle: Text(
                _from == null
                    ? _text('All dates', 'جميع التواريخ')
                    : dateFormat(_from!),
              ),
              onTap: enabled ? () => _selectDate(true) : null,
            ),
            ListTile(
              title: Text(_text('End date', 'تاريخ النهاية')),
              subtitle: Text(
                _to == null
                    ? _text('All dates', 'جميع التواريخ')
                    : dateFormat(_to!),
              ),
              onTap: enabled ? () => _selectDate(false) : null,
            ),
            if (!datesValid)
              Text(
                _text(
                  'Choose an end date on or after the start date.',
                  'اختر تاريخ نهاية يوافق تاريخ البداية أو يأتي بعده.',
                ),
              ),
            if (_from != null || _to != null)
              TextButton(
                onPressed: enabled
                    ? () => setState(() {
                        _from = null;
                        _to = null;
                        _prepared = null;
                      })
                    : null,
                child: Text(_text('Use all dates', 'استخدم جميع التواريخ')),
              ),
            OutlinedButton(
              onPressed: enabled && datesValid
                  ? () => _prepareExport(false)
                  : null,
              child: Text(
                _text(
                  'Prepare re-importable CSV',
                  'جهّز ملف CSV قابلًا للاستيراد',
                ),
              ),
            ),
            OutlinedButton(
              onPressed: enabled && datesValid
                  ? () => _prepareExport(true)
                  : null,
              child: Text(
                _text('Prepare readable report', 'جهّز تقريرًا للقراءة'),
              ),
            ),
            if (prepared != null) ...[
              Text(
                _text(
                  '${prepared.count} records prepared locally.',
                  'جُهّز محليًا ${prepared.count} من السجلات.',
                ),
              ),
              Builder(
                builder: (buttonContext) => FilledButton.tonal(
                  onPressed: enabled
                      ? () => _perform((transfer) async {
                          final box =
                              buttonContext.findRenderObject() as RenderBox;
                          await const DataExportService()
                              .shareProgressHistoryFile(
                                value: prepared.text,
                                report: prepared.report,
                                origin:
                                    box.localToGlobal(Offset.zero) & box.size,
                              );
                        })
                      : null,
                  child: Text(
                    _text('Share prepared file', 'شارك الملف المُجهّز'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
