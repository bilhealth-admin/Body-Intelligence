import 'cloud_nutrition_snapshot_codec.dart';
import 'cloud_restore_v2_engine.dart';
import 'cloud_restore_v2_journal.dart';

final class CloudRestoreConflictChoice {
  const CloudRestoreConflictChoice(
    this.engine,
    this.row,
    this.remote,
    this.local,
    this.token,
  );
  final CloudRestoreV2Engine engine;
  final RestoreJournalEntry row;
  final CloudNutritionSnapshot remote;
  final CloudNutritionSnapshot? local;
  final String token;

  bool get isPrintedLabel => remote.type == 'printed_label';
  bool get isCustomLayout => remote.type == 'slot_layout';
  bool get isCustomMeal => remote.type == 'slot_meal';
  bool get canUseCloud =>
      (!isPrintedLabel || token.isNotEmpty) &&
      (!isCustomMeal || remote.data['compatible'] == true);

  bool get canKeepLocal => isCustomLayout || isCustomMeal
      ? local != null
      : canUseCloud &&
            !remote.deleted &&
            (remote.type != 'closed_day' ||
                const {
                  'closed',
                  'open',
                }.contains(local?.data['lifecycleState']));
}

/// The prepared engine retains the exact consent/session lease of this review.
final class CloudRestoreConflictService {
  const CloudRestoreConflictService(this.prepare);
  final Future<CloudRestoreV2Engine> Function() prepare;

  Future<List<CloudRestoreConflictChoice>> read() async {
    final engine = await prepare();
    final choices = <CloudRestoreConflictChoice>[];
    for (final row in await engine.conflicts({'nutrition', 'goals'})) {
      final printedLabel = await engine.printedLabelConflictPreview(row);
      if (printedLabel != null) {
        choices.add(
          CloudRestoreConflictChoice(
            engine,
            row,
            printedLabel.remote,
            printedLabel.local,
            printedLabel.token,
          ),
        );
        continue;
      }
      final custom = await engine.customDiaryConflictPreview(row);
      if (custom != null) {
        choices.add(
          CloudRestoreConflictChoice(
            engine,
            row,
            custom.remote,
            custom.local,
            custom.token,
          ),
        );
        continue;
      }
      final remote = await engine.conflictSnapshot(row);
      final local = await engine.conflictLocalSnapshot(row);
      choices.add(
        CloudRestoreConflictChoice(
          engine,
          row,
          remote,
          local,
          await engine.conflictToken(row),
        ),
      );
    }
    return choices;
  }

  Future<CloudRestoreV2Report> resolve(
    CloudRestoreConflictChoice choice, {
    required bool keepLocal,
  }) async {
    await choice.engine.resolveConflict(
      choice.row.key,
      keepLocal: keepLocal,
      expectedToken: choice.token,
    );
    return choice.engine.run({choice.remote.scope});
  }
}
