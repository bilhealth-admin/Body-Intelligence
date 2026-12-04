import 'diary_event_sync_codec.dart';
import 'diary_event_sync_journal.dart';
import 'diary_event_sync_ports.dart';

export 'diary_event_sync_ports.dart' show DiaryEventSyncResult;

/// Moves authenticated pages between the scoped transport and the owner
/// journal. Each successful page advances only in the application transaction.
final class DiaryEventSyncEngine {
  DiaryEventSyncEngine({
    required this._remote,
    required this._journal,
    required this._deviceId,
    required this._apply,
    this.prepareAfterPull,
  }) {
    if (_remote.ownerId != _journal.ownerId ||
        _remote.scope != _journal.scope) {
      throw ArgumentError('Mismatched diary event sync owner or scope');
    }
  }

  final DiaryEventSyncTransport _remote;
  final DiaryEventSyncJournal _journal;
  final String _deviceId;
  final ApplyDiaryEvent _apply;
  final Future<bool> Function(DiaryEventSyncCodec codec)? prepareAfterPull;
  bool _running = false;

  /// One bounded sync cycle. A failed or lost response keeps its sealed
  /// operations in the local outbox with their original operation IDs.
  Future<DiaryEventSyncResult> run({
    int pageBudget = 10,
    DiaryEventConsent? observedConsent,
  }) async {
    RangeError.checkValueInInterval(pageBudget, 1, 50, 'pageBudget');
    if (_running) throw StateError('Diary event sync is already running');
    _running = true;
    try {
      final consent = observedConsent ?? await _remote.readConsent();
      await _journal.observeConsent(consent);
      final epoch = consent.epoch;
      if (epoch == null) {
        return (
          consented: false,
          caughtUp: true,
          pages: 0,
          uploaded: 0,
          downloaded: 0,
        );
      }

      final codec = await _remote.resolveCodec(epoch);
      var pages = 0;
      var uploaded = 0;
      var downloaded = 0;
      var batch = await _journal.beginBatch(codec);
      var caughtUp = false;
      while (pages < pageBudget) {
        final page = await _remote.exchange(
          epoch: epoch,
          deviceId: _deviceId,
          cursor: batch.cursor,
          sealedOperations: batch.operations,
        );
        await _journal.commitPage(
          codec: codec,
          batch: batch,
          page: page,
          apply: _apply,
        );
        pages++;
        uploaded += page.receipts
            .where((row) => row['disposition'] == 'applied')
            .length;
        downloaded += page.records.length;
        batch = await _journal.beginBatch(codec);
        if (!page.hasMore && batch.operationJson.isEmpty) {
          final prepare = prepareAfterPull;
          final ready = prepare == null || await prepare(codec);
          if (prepare != null) batch = await _journal.beginBatch(codec);
          if (batch.operationJson.isEmpty) {
            caughtUp = ready;
            break;
          }
        }
      }
      return (
        consented: true,
        caughtUp: caughtUp,
        pages: pages,
        uploaded: uploaded,
        downloaded: downloaded,
      );
    } finally {
      _running = false;
    }
  }
}
