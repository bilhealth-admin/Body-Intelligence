import '../../../app/services/data_export_service.dart';
import '../../../app/services/local_data_lifecycle_service.dart';

const _exportDatasetFiles = <String, String>{
  'progress': 'BIL-progress.csv',
  'meal_nutrition': 'BIL-meal-nutrition.csv',
  'exercise_notes': 'BIL-exercise.csv',
  'meal_summaries': 'BIL-meal-summaries-v1.csv',
  'workout_records': 'BIL-workouts-v1.csv',
};

abstract interface class CoachExportDataGateway {
  Future<Map<String, String>> exportCsvFiles({DateTime? from, DateTime? to});
}

class LocalDataExportGateway implements CoachExportDataGateway {
  const LocalDataExportGateway(this.lifecycle);
  final LocalDataLifecycleService lifecycle;

  @override
  Future<Map<String, String>> exportCsvFiles({DateTime? from, DateTime? to}) =>
      lifecycle.exportCsvFiles(from: from, to: to);
}

abstract interface class CoachExportShareGateway {
  Future<void> sharePortableCsvFiles(Map<String, String> files);
}

class DataExportShareGateway implements CoachExportShareGateway {
  const DataExportShareGateway(this.service);
  final DataExportService service;

  @override
  Future<void> sharePortableCsvFiles(Map<String, String> files) =>
      service.sharePortableCsvFiles(files);
}

class CoachPreparedExport {
  const CoachPreparedExport({
    required this.from,
    required this.to,
    required this.datasets,
    required this.files,
    required this.preparedAt,
  });

  final DateTime? from;
  final DateTime? to;
  final Set<String> datasets;
  final Map<String, String> files;
  final DateTime preparedAt;
}

enum CoachExportShareStatus {
  /// The app handed the prepared bytes to the OS-owned share UI and control
  /// returned. The current platform boundary does not prove recipient delivery.
  handoffReturned,
}

class CoachExportCommandService {
  const CoachExportCommandService({
    required this.data,
    required this.share,
    this.exportMealSummaries,
    this.exportWorkouts,
  });

  factory CoachExportCommandService.production(
    LocalDataLifecycleService lifecycle,
  ) => CoachExportCommandService(
    data: LocalDataExportGateway(lifecycle),
    share: const DataExportShareGateway(DataExportService()),
    exportMealSummaries: lifecycle.exportPortableMealSummariesCsv,
    exportWorkouts: lifecycle.exportPortableWorkoutsCsv,
  );

  final CoachExportDataGateway data;
  final CoachExportShareGateway share;
  final Future<String> Function({DateTime? from, DateTime? to})?
  exportMealSummaries;
  final Future<String> Function({DateTime? from, DateTime? to})? exportWorkouts;

  Future<CoachPreparedExport> prepare({
    DateTime? from,
    DateTime? to,
    Set<String> datasets = const {
      'progress',
      'meal_nutrition',
      'exercise_notes',
    },
  }) async {
    final normalizedFrom = from == null ? null : _dateOnly(from);
    final normalizedTo = to == null ? null : _dateOnly(to);
    if (normalizedFrom != null &&
        normalizedTo != null &&
        normalizedFrom.isAfter(normalizedTo)) {
      throw ArgumentError('Export start date must not follow end date.');
    }
    if (datasets.isEmpty || !datasets.every(_exportDatasetFiles.containsKey)) {
      throw ArgumentError.value(datasets, 'datasets');
    }
    final all =
        datasets.any(
          (dataset) =>
              dataset != 'meal_summaries' && dataset != 'workout_records',
        )
        ? await data.exportCsvFiles(from: normalizedFrom, to: normalizedTo)
        : const <String, String>{};
    final selected = <String, String>{};
    for (final dataset in datasets) {
      final name = _exportDatasetFiles[dataset]!;
      final contents = switch (dataset) {
        'meal_summaries' => await exportMealSummaries?.call(
          from: normalizedFrom,
          to: normalizedTo,
        ),
        'workout_records' => await exportWorkouts?.call(
          from: normalizedFrom,
          to: normalizedTo,
        ),
        _ => all[name],
      };
      if (contents == null) {
        throw StateError('Selected export dataset is unavailable: $dataset');
      }
      selected[name] = contents;
    }
    return CoachPreparedExport(
      from: normalizedFrom,
      to: normalizedTo,
      datasets: Set<String>.unmodifiable(datasets),
      files: Map<String, String>.unmodifiable(selected),
      preparedAt: DateTime.now().toUtc(),
    );
  }

  /// This must be invoked by a second explicit user action. Preparing an export
  /// never calls this method and never sends health data outside the app.
  Future<CoachExportShareStatus> sharePrepared(
    CoachPreparedExport prepared,
  ) async {
    if (prepared.files.isEmpty) {
      throw StateError('No prepared export files to share.');
    }
    await share.sharePortableCsvFiles(prepared.files);
    return CoachExportShareStatus.handoffReturned;
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
