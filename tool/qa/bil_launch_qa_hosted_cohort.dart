import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/analytics/bil_launch_qa_report.dart';

const _project = 'tkwtnoycdelthnxwtpdo';
final _endpoint = Uri.https(
  '$_project.supabase.co',
  '/rest/v1/rpc/bil_qa_launch_ops_v1',
);
const _usage = '''
dart tool/qa/bil_launch_qa_hosted_cohort.dart create <cohort> <deviceQa|syntheticQa> <expiry-UTC>
dart tool/qa/bil_launch_qa_hosted_cohort.dart import <cohort> <deviceQa|syntheticQa> <explicitly-shared.json> [...]
dart tool/qa/bil_launch_qa_hosted_cohort.dart report <cohort> <cutoff-UTC>
dart tool/qa/bil_launch_qa_hosted_cohort.dart purge-expired

Runs only against BIL isolated QA. Set BIL_QA_LAUNCH_OPERATOR_JWT using the
authorized QA secret mechanism. Device inputs must be explicitly shared.
''';

Future<void> main(List<String> args) async {
  final operation = args.firstOrNull;
  final valid = switch (operation) {
    'create' => args.length == 4,
    'import' => args.length >= 4,
    'report' => args.length == 3,
    'purge-expired' => args.length == 1,
    _ => false,
  };
  if (!valid) {
    stderr.write(_usage);
    exitCode = 64;
    return;
  }
  final key = Platform.environment['BIL_QA_LAUNCH_OPERATOR_JWT'];
  if (key == null || !_matchesQaOperator(key)) {
    stderr.writeln(
      'An operator credential for exact isolated BIL QA is required.',
    );
    exitCode = 77;
    return;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final cohort = args.length > 1 ? args[1] : null;
    if (cohort != null &&
        !RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(cohort)) {
      throw const FormatException('Invalid cohort.');
    }
    switch (operation) {
      case 'create':
        final source = _source(args[2]);
        final result = await _invoke(client, key, {
          'p_operation': 'create_cohort',
          'p_cohort': cohort,
          'p_source': source.name,
          'p_at': _utc(args[3]).toIso8601String(),
        });
        if (result != true) {
          throw const FormatException('Unexpected cohort receipt.');
        }
        stdout.writeln(jsonEncode({'created': true}));
      case 'import':
        final source = _source(args[2]);
        final records = <BilLaunchQaRecord>[];
        // Validate the entire set locally before making any write.
        for (final name in args.skip(3)) {
          final file = File(name);
          if (file.lengthSync() > 4096) {
            throw const FormatException('Snapshot too large.');
          }
          final record = BilLaunchQaRecord.fromJson(
            jsonDecode(file.readAsStringSync()),
          );
          if (record.source != source) {
            throw const FormatException('Wrong snapshot source.');
          }
          records.add(record);
        }
        final statuses = {'stored': 0, 'replayed': 0, 'withdrawn': 0};
        for (final record in records) {
          final result = await _invoke(client, key, {
            'p_operation': 'import_snapshot',
            'p_cohort': cohort,
            'p_snapshot': record.toJson(),
          });
          if (result is! String || !statuses.containsKey(result)) {
            throw const FormatException('Unexpected import receipt.');
          }
          statuses.update(result, (count) => count + 1);
        }
        stdout.writeln(jsonEncode(statuses));
      case 'report':
        final report = await _invoke(client, key, {
          'p_operation': 'aggregate',
          'p_cohort': cohort,
          'p_at': _utc(args[2]).toIso8601String(),
        });
        if (report is! Map ||
            report['schema'] != 'BIL_QA_LAUNCH_AGGREGATE_V1') {
          throw const FormatException('Unexpected report.');
        }
        stdout.writeln(const JsonEncoder.withIndent('  ').convert(report));
      case 'purge-expired':
        final result = await _invoke(client, key, {
          'p_operation': 'purge_expired',
        });
        if (result is! int || result < 0) {
          throw const FormatException('Unexpected purge receipt.');
        }
        stdout.writeln(jsonEncode({'expired_cohorts_purged': result}));
    }
  } on Object {
    // Never print credentials, supplied paths or source snapshot data.
    stderr.writeln(
      'The isolated QA operation failed. Verify access and the selected inputs.',
    );
    exitCode = 65;
  } finally {
    client.close();
  }
}

BilLaunchQaSource _source(String name) =>
    BilLaunchQaSource.values.where((source) => source.name == name).first;

DateTime _utc(String value) {
  if (!value.endsWith('Z')) {
    throw const FormatException('UTC timestamp required.');
  }
  return DateTime.parse(value);
}

// This is a routing guard, not authentication. Supabase verifies the signature.
bool _matchesQaOperator(String jwt) {
  try {
    final fields = jwt.split('.');
    if (fields.length != 3) return false;
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(fields[1]))),
    );
    return claims is Map &&
        claims['ref'] == _project &&
        claims['role'] == 'service_role';
  } on FormatException {
    return false;
  }
}

Future<Object?> _invoke(
  HttpClient client,
  String key,
  Map<String, Object?> payload,
) async {
  final request = await client.postUrl(_endpoint);
  request.followRedirects = false;
  request.headers.contentType = ContentType.json;
  request.headers.set('apikey', key);
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
  request.write(jsonEncode(payload));
  final response = await request.close().timeout(const Duration(seconds: 20));
  if (response.statusCode != HttpStatus.ok) {
    await response.drain<void>().timeout(const Duration(seconds: 20));
    throw const FormatException('QA server rejected the operation.');
  }
  return jsonDecode(
    await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 20)),
  );
}
