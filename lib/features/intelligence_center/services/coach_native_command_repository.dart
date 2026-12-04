import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/database_scope.dart';
import '../../../data/database/date_keys.dart';
import '../../../data/repositories/body_measurement_repository.dart';
import '../../../data/repositories/goal_repository.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../../data/repositories/user_profile_repository.dart';
import '../../../data/repositories/water_repository.dart';
import '../../../data/repositories/weight_repository.dart';
import '../../daily_log/domain/diary_day_evidence.dart';
import '../../daily_log/domain/diary_day_observation.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../domain/bil_tool_registry.dart';
import '../domain/coach_action_admission.dart';
import '../app_commands/coach_health_adapter.dart';
import '../app_commands/coach_health_tools.dart';
import 'coach_memory_repository.dart';

part 'coach_native_command_models.dart';
part 'coach_native_command_snapshot.dart';
part 'coach_native_command_journal.dart';
part 'coach_native_command_writes.dart';
part 'coach_native_command_undo.dart';
part '../app_commands/coach_health_receipt_recovery.dart';

/// The native Coach owns one transaction, one immutable proposal and one
/// durable readback. Ordinary editors keep their existing repository APIs.
final class CoachNativeCommandRepository {
  CoachNativeCommandRepository(
    this.database, {
    WaterRepository? water,
    WeightRepository? weights,
    UserProfileRepository? profiles,
    GoalRepository? goals,
    BodyMeasurementRepository? measurements,
    PreferencesRepository? preferences,
    this.healthCommands,
  }) : water = water ?? WaterRepository(database),
       weights = weights ?? WeightRepository(database),
       profiles = profiles ?? UserProfileRepository(database),
       goals = goals ?? GoalRepository(database),
       measurements = measurements ?? BodyMeasurementRepository(database),
       preferences = preferences ?? PreferencesRepository(database);

  final AppDatabase database;
  final WaterRepository water;
  final WeightRepository weights;
  final UserProfileRepository profiles;
  final GoalRepository goals;
  final BodyMeasurementRepository measurements;
  final PreferencesRepository preferences;
  final CoachHealthCommandAdapter? healthCommands;

  CoachHealthCommandAdapter get _healthCommands =>
      healthCommands ?? (throw StateError('Health adapters are unavailable'));

  Future<CoachNativeCommand> prepare({
    required String toolId,
    required String operationId,
    required Map<String, Object?> arguments,
    required CoachNativeOwnerScope scope,
    required DateTime now,
    Future<DiaryDayAssignment>? diaryAssignment,
  }) async {
    final kind = _nativeKind(toolId);
    if (!CoachActionAdmission.validOperationId(operationId)) {
      throw const CoachNativeConflict(
        CoachNativeConflictReason.operationMismatch,
      );
    }
    final validated = const BilToolRegistry()
        .lookup(toolId)
        ?.validateArguments(arguments);
    if (validated == null ||
        kind == CoachNativeCommandKind.memory && validated['text'] is! String) {
      throw ArgumentError('Invalid native command arguments');
    }
    final inputDigest = _nativeDigest({
      'toolId': toolId,
      'arguments': validated,
    });
    return database.transaction(() async {
      final prior = await _readJournal(operationId, scope);
      if (prior != null) {
        if (prior.command.toolId != toolId ||
            prior.command.inputDigest != inputDigest) {
          throw const CoachNativeConflict(
            CoachNativeConflictReason.operationMismatch,
          );
        }
        return prior.command;
      }
      var resolved = <String, Object?>{
        ...validated,
        'occurredAt':
            (kind == CoachNativeCommandKind.water
                    ? validated['date'] != null
                          ? DateTime.parse(validated['date']! as String)
                          : DateTime.fromMillisecondsSinceEpoch(
                              now.millisecondsSinceEpoch ~/ 1000 * 1000,
                              isUtc: now.isUtc,
                            )
                    : now)
                .toIso8601String(),
      };
      if (kind == CoachNativeCommandKind.water &&
          validated['date'] == null &&
          diaryAssignment != null) {
        final assignment = await _awaitOwner(() => diaryAssignment, scope);
        if (!assignment.eventInstant.isAtSameMomentAs(now)) {
          throw ArgumentError(
            'Diary assignment must use the captured event instant',
          );
        }
        resolved['diaryDate'] = assignment.dayKey;
        final evidence = await _awaitOwner(
          () => captureLocalDiaryDayEvidence(assignment, occurredAt: now),
          scope,
        );
        resolved['diaryDayEvidence'] = evidence.encode();
        resolved['occurredAt'] = DateTime.fromMillisecondsSinceEpoch(
          now.millisecondsSinceEpoch ~/ 1000 * 1000,
          isUtc: true,
        ).toIso8601String();
      }
      if (kind == CoachNativeCommandKind.health) {
        resolved = await _awaitOwner(
          () => _healthCommands.resolve(
            toolId: toolId,
            operationId: operationId,
            arguments: validated,
            now: now,
            checkAccess: () => scope.check(database.localOwnerId),
          ),
          scope,
        );
      }
      if (kind == CoachNativeCommandKind.weight ||
          kind == CoachNativeCommandKind.measurements) {
        resolved['date'] = validated['date'] ?? dayKeyFor(now);
      }
      if (kind == CoachNativeCommandKind.memory) {
        resolved['text'] = (validated['text']! as String).trim();
        resolved['kind'] = validated['kind'] ?? 'user_fact';
      }
      final before = await _readSnapshot(kind, resolved, scope);
      if (kind == CoachNativeCommandKind.goal && before.profile == null) {
        throw const CoachNativeConflict(
          CoachNativeConflictReason.missingRecord,
        );
      }
      if (kind == CoachNativeCommandKind.memory) {
        final matching = before.memories!.where(
          (entry) =>
              (entry['text']! as String).toLowerCase() ==
              (resolved['text']! as String).toLowerCase(),
        );
        resolved['memoryId'] = matching.isEmpty
            ? const Uuid().v4()
            : matching.first['id'];
      }
      scope.check(database.localOwnerId);
      return CoachNativeCommand._(
        operationId: operationId,
        toolId: toolId,
        kind: kind,
        inputDigest: inputDigest,
        arguments: validated,
        resolved: resolved,
        before: before,
      );
    });
  }

  Future<CoachNativeCommit> commit({
    required CoachNativeCommand command,
    required CoachNativeOwnerScope scope,
    void Function()? checkWritePermission,
    String? healthRecoveryConversationId,
  }) async {
    final recovery = healthRecoveryConversationId == null
        ? null
        : _HealthReceiptRecovery.pending(healthRecoveryConversationId);
    if (recovery != null && command.kind != CoachNativeCommandKind.health) {
      throw ArgumentError(
        'Receipt recovery is only available for health commands',
      );
    }
    checkWritePermission?.call();
    var replayed = false;
    await database.transaction(() async {
      checkWritePermission?.call();
      final prior = await _readJournal(command.operationId, scope);
      if (prior != null) {
        _requireMatchingOperation(prior, command);
        if (recovery != null &&
            prior.healthReceiptRecovery?.conversationId !=
                recovery.conversationId) {
          throw const CoachNativeConflict(
            CoachNativeConflictReason.operationMismatch,
          );
        }
        replayed = true;
        return;
      }
      final before = await _readSnapshot(command.kind, command.resolved, scope);
      if (!_sameNativeSnapshot(command.before, before)) {
        throw const CoachNativeConflict(CoachNativeConflictReason.staleRecord);
      }
      checkWritePermission?.call();
      final after = await _apply(command, before, scope);
      final journal = _NativeJournal(
        command: command,
        ownerScope: LocalDatabaseScope.keyForOwner(database.localOwnerId),
        committedAt: DateTime.now(),
        after: after,
        healthReceiptRecovery: recovery,
      );
      await _writeJournal(journal, scope);
      scope.check(database.localOwnerId);
      checkWritePermission?.call();
    });
    return _commitReadback(command.operationId, scope, replayed: replayed);
  }

  /// Read a persisted operation and its current rows atomically. This never
  /// prepares, replays, commits, compensates, or repairs a serialized command.
  /// An absent journal is not an error and grants no mutation authority.
  Future<CoachNativeCommit?> readOperation({
    required String operationId,
    required CoachNativeOwnerScope scope,
  }) =>
      _operationReadback(operationId, scope, replayed: false, committed: false);

  /// Returns only unacknowledged health journals for this exact conversation.
  /// This bounded discovery never applies or repairs a command.
  Future<List<String>> listPendingHealthReceiptOperationIds({
    required CoachNativeOwnerScope scope,
    required String conversationId,
    int limit = 16,
  }) => _listPendingHealthReceiptOperationIds(scope, conversationId, limit);

  /// Acknowledges an independently verified, durable conversation receipt.
  /// Only existing journal metadata changes; health rows and Undo do not.
  Future<void> markHealthReceiptPersisted({
    required String operationId,
    required CoachNativeOwnerScope scope,
    required String conversationId,
  }) => _markHealthReceiptPersisted(operationId, scope, conversationId);

  Future<CoachNativeCommit> undo({
    required String operationId,
    required String toolId,
    required String argumentsDigest,
    required CoachNativeOwnerScope scope,
    void Function()? checkWritePermission,
  }) async {
    checkWritePermission?.call();
    var replayed = false;
    await database.transaction(() async {
      checkWritePermission?.call();
      final journal = await _readJournal(operationId, scope);
      if (journal == null ||
          journal.command.toolId != toolId ||
          journal.command.argumentsDigest != argumentsDigest) {
        throw const CoachNativeConflict(
          CoachNativeConflictReason.operationMismatch,
        );
      }
      if (journal.undoneAt != null) {
        replayed = true;
        return;
      }
      final current = await _readSnapshot(
        journal.command.kind,
        journal.command.resolved,
        scope,
        waterId: journal.after.water?.id,
      );
      final superseded =
          journal.command.kind == CoachNativeCommandKind.health &&
          await _laterOverlappingHealthOperation(journal, scope);
      if (superseded || !_sameNativeSnapshot(journal.after, current)) {
        throw const CoachNativeConflict(CoachNativeConflictReason.staleRecord);
      }
      checkWritePermission?.call();
      final undoAfter = await _compensate(journal, scope);
      await _writeJournal(journal.compensated(undoAfter), scope);
      scope.check(database.localOwnerId);
      // A revoked attempt rolls back rows and journal together, even if the
      // permission is later granted again. Readback after commit stays truthful.
      checkWritePermission?.call();
    });
    return _commitReadback(operationId, scope, replayed: replayed);
  }
}
