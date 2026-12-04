import 'dart:io';

import 'package:path/path.dart' as path;
import 'health_storage_directory_native.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../data/database/app_database.dart';
import '../../features/cloud_platform/services/local_data_account_boundary.dart';
import 'local_data_lifecycle_service.dart';

typedef RecoveryDirectoryResolver = Future<Directory> Function();

class RecoverySnapshotException implements Exception {
  const RecoverySnapshotException(this.message);
  final String message;

  @override
  String toString() => message;
}

class LocalRecoveryService {
  LocalRecoveryService(
    this.database, {
    RecoveryDirectoryResolver? directoryResolver,
  }) : _directoryResolver =
           directoryResolver ?? getProtectedApplicationSupportDirectory;

  static const snapshotFormatVersion = 1;
  static const _fileNamePrefix = 'bil_local_recovery_v1';
  static const _v24Additions = <String, String>{
    'daily_logs': 'final_printed_label_net_json',
    'foods': 'printed_label_nutrition_json',
    'meal_items': 'printed_label_nutrition_json',
  };
  static const _tables = <String>[
    'daily_logs',
    'user_profile',
    'weight_entries',
    'body_measurement_entries',
    'foods',
    'meals',
    'meal_items',
    'favorites',
    'recent_foods',
    'goals',
    'water_entries',
    'preferences',
    'life_context_entries',
    'decision_memories',
    'plan_settings',
    'personal_experiments',
    'challenges',
  ];

  final AppDatabase database;
  final RecoveryDirectoryResolver _directoryResolver;
  bool _restoring = false;

  Future<File> _snapshotFile() async {
    final root = await _directoryResolver();
    final directory = Directory(path.join(root.path, 'recovery'));
    if (!directory.existsSync()) {
      await directory.create(recursive: true);
    }
    final target = File(
      path.join(
        directory.path,
        '${_fileNamePrefix}_${database.localStorageScope}.sqlite',
      ),
    );
    final previous = File('${target.path}.previous');
    if (!target.existsSync() && previous.existsSync()) {
      await previous.rename(target.path);
    }
    return target;
  }

  Future<bool> hasValidSnapshot() async {
    final file = await _snapshotFile();
    if (!file.existsSync()) return false;
    try {
      _validate(file);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> createSnapshot() async {
    final target = await _snapshotFile();
    final temporary = File('${target.path}.tmp');
    if (temporary.existsSync()) await temporary.delete();

    final escaped = temporary.path.replaceAll("'", "''");
    await database.customStatement("VACUUM INTO '$escaped'");

    final snapshot = sqlite3.open(temporary.path);
    try {
      snapshot.execute(
        'CREATE TABLE bil_recovery_metadata ('
        'format_version INTEGER NOT NULL, '
        'schema_version INTEGER NOT NULL, '
        'created_at TEXT NOT NULL, '
        'owner_scope TEXT NOT NULL)',
      );
      snapshot
          .execute('INSERT INTO bil_recovery_metadata VALUES (?, ?, ?, ?)', [
            snapshotFormatVersion,
            database.schemaVersion,
            DateTime.now().toUtc().toIso8601String(),
            database.localStorageScope,
          ]);
    } finally {
      snapshot.close();
    }

    _validate(temporary);
    final previous = File('${target.path}.previous');
    if (previous.existsSync()) await previous.delete();
    if (target.existsSync()) await target.rename(previous.path);
    try {
      await temporary.rename(target.path);
    } catch (_) {
      if (!target.existsSync() && previous.existsSync()) {
        await previous.rename(target.path);
      }
      rethrow;
    }
    _validate(target);
    if (previous.existsSync()) await previous.delete();
  }

  Future<void> resetWithRecovery() async {
    await createSnapshot();
    await LocalDataLifecycleService(database).clearAll();
  }

  Future<void> restore() async {
    if (_restoring) {
      throw const RecoverySnapshotException(
        'A local restore is already in progress.',
      );
    }
    _restoring = true;
    try {
      final snapshot = await _snapshotFile();
      final columnsByTable = _validate(snapshot);
      final escaped = snapshot.path.replaceAll("'", "''");
      await database.customStatement("ATTACH DATABASE '$escaped' AS recovery");
      try {
        await database.transaction(() async {
          for (final table in _tables.reversed) {
            await database.customStatement('DELETE FROM main.$table');
          }
          for (final table in _tables) {
            final columns = columnsByTable[table]!
                .map((column) => '"$column"')
                .join(', ');
            await database.customStatement(
              'INSERT INTO main.$table ($columns) '
              'SELECT $columns FROM recovery.$table',
            );
          }
        });
      } finally {
        await database.customStatement('DETACH DATABASE recovery');
      }
      final result = await database
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      if (result.data.values.single != 'ok') {
        throw const RecoverySnapshotException(
          'Restored local data failed integrity validation.',
        );
      }
    } finally {
      _restoring = false;
    }
  }

  Map<String, List<String>> _validate(File file) {
    if (!file.existsSync() || file.lengthSync() == 0) {
      throw const RecoverySnapshotException(
        'No valid local recovery snapshot exists.',
      );
    }
    final snapshot = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      final integrity = snapshot.select('PRAGMA integrity_check');
      if (integrity.isEmpty || integrity.first.values.first != 'ok') {
        throw const RecoverySnapshotException(
          'The local recovery snapshot is damaged.',
        );
      }
      final tables = snapshot
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((table) => table['name'] as String)
          .toSet();
      if (!tables.contains('bil_recovery_metadata') ||
          !tables.containsAll(_tables)) {
        throw const RecoverySnapshotException(
          'The local recovery snapshot is incomplete.',
        );
      }

      final metadata = snapshot.select(
        'SELECT * FROM bil_recovery_metadata LIMIT 2',
      );
      if (metadata.length != 1 ||
          metadata.single['format_version'] != snapshotFormatVersion) {
        throw const RecoverySnapshotException(
          'The local recovery snapshot is incompatible.',
        );
      }
      final row = metadata.single;
      final schema = row['schema_version'];
      final upgradeFromV23 = schema == 23 && database.schemaVersion == 24;
      if ((!upgradeFromV23 && schema != database.schemaVersion) ||
          schema !=
              snapshot.select('PRAGMA user_version').single['user_version']) {
        throw const RecoverySnapshotException(
          'The local recovery snapshot is incompatible.',
        );
      }
      _validateOwner(snapshot, row);

      final columns = <String, List<String>>{};
      for (final table in database.allTables) {
        final name = table.actualTableName;
        if (!_tables.contains(name)) continue;
        // Drift's table declarations are the allowlist. The untrusted source
        // confirms the resulting set but cannot affect the SQL projection.
        final expected = [
          for (final column in table.$columns)
            if (!upgradeFromV23 || column.$name != _v24Additions[name])
              column.$name,
        ];
        final actual = snapshot
            .select('PRAGMA table_info("$name")')
            .map((column) => column['name'] as String)
            .toSet();
        if (actual.length != expected.length || !actual.containsAll(expected)) {
          throw const RecoverySnapshotException(
            'The local recovery snapshot has unexpected table columns.',
          );
        }
        columns[name] = expected;
      }
      if (columns.length != _tables.length ||
          snapshot.select('PRAGMA foreign_key_check').isNotEmpty) {
        throw const RecoverySnapshotException(
          'The local recovery snapshot is damaged.',
        );
      }
      return columns;
    } finally {
      snapshot.close();
    }
  }

  void _validateOwner(Database snapshot, Row metadata) {
    final scope = metadata['owner_scope'];
    if (metadata.keys.contains('owner_scope') &&
        scope != database.localStorageScope) {
      throw const RecoverySnapshotException(
        'The local recovery snapshot belongs to another account.',
      );
    }
    // Legacy snapshots rely on the protected scope-specific filename. If the
    // database holds an explicit binding, it must agree with that scope.
    final ownerRows = snapshot.select(
      'SELECT value FROM preferences WHERE key = ? LIMIT 2',
      [LocalDataAccountBoundary.ownerPreferenceKey],
    );
    final expected = database.localOwnerId;
    if (ownerRows.length > 1 ||
        ownerRows.isNotEmpty && ownerRows.single['value'] != expected) {
      throw const RecoverySnapshotException(
        'The local recovery snapshot belongs to another account.',
      );
    }
  }
}
