import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/analytics/bil_launch_qa_report.dart';

/// Reads explicitly shared local QA snapshots and writes an aggregate JSON
/// report to stdout. No network, production account or store access is needed.
void main(List<String> args) {
  const usage =
      'Usage: dart tool/qa/bil_launch_qa_report.dart '
      '<deviceQa|syntheticQa> <UTC-cutoff> <snapshot.json> [snapshot.json ...]';
  if (args.length < 3) {
    stderr.writeln(usage);
    exitCode = 64;
    return;
  }
  final source = BilLaunchQaSource.values
      .where((item) => item.name == args.first)
      .firstOrNull;
  final cutoff = DateTime.tryParse(args[1]);
  if (source == null || cutoff == null || !cutoff.isUtc) {
    stderr.writeln(usage);
    exitCode = 64;
    return;
  }

  final records = <BilLaunchQaRecord>[];
  for (final (index, path) in args.skip(2).indexed) {
    try {
      final snapshot = File(path);
      if (snapshot.lengthSync() > 16384) {
        throw const FormatException('QA snapshot is too large');
      }
      records.add(
        BilLaunchQaRecord.fromJson(jsonDecode(snapshot.readAsStringSync())),
      );
    } on Object {
      // Avoid echoing paths, raw input or participant codes to the terminal.
      stderr.writeln('Invalid QA snapshot at file argument ${index + 1}.');
      exitCode = 65;
      return;
    }
  }
  try {
    final report = BilLaunchQaReport.aggregate(
      records,
      source: source,
      asOfUtc: cutoff,
    );
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(report.toJson()));
  } on FormatException {
    stderr.writeln('Conflicting snapshots. Review the local QA input set.');
    exitCode = 65;
  }
}
