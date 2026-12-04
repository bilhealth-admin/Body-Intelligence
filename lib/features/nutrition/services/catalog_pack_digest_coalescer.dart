import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

final class CatalogPackVerificationCancelled implements Exception {
  const CatalogPackVerificationCancelled();
}

typedef _DigestKey = ({String path, int size, String sha256, Object identity});

/// Shares only a currently running read of the same public catalog bytes.
/// Completed results, owner rows and query results are never cached here.
final class CatalogPackDigestCoalescer {
  final _jobs = <_DigestKey, _DigestJob>{};

  Future<Digest> read(
    File file, {
    required String canonicalPath,
    required Object identity,
    required int size,
    required String expectedSha256,
    Future<void>? retired,
    bool Function()? isRetired,
  }) async {
    if (isRetired?.call() ?? false) {
      throw const CatalogPackVerificationCancelled();
    }
    final key = (
      path: canonicalPath,
      size: size,
      sha256: expectedSha256.toLowerCase(),
      identity: identity,
    );
    var job = _jobs[key];
    if (job == null) {
      final created = _DigestJob(
        file,
        size,
        key.sha256,
        () => _jobs.remove(key),
      );
      _jobs[key] = created;
      job = created;
    }
    final selected = job;
    selected.waiters++;
    var detached = false;
    Future<void> detach() async {
      if (detached) return;
      detached = true;
      selected.waiters--;
      if (selected.waiters == 0) await selected.cancelIfRunning();
    }

    final cancelled = Completer<Digest>();
    if (retired != null) {
      unawaited(
        retired.then((_) async {
          if (detached) return;
          await detach();
          if (!cancelled.isCompleted) {
            cancelled.completeError(const CatalogPackVerificationCancelled());
          }
        }),
      );
    }
    selected.start();
    try {
      return await (retired == null
          ? selected.future
          : Future.any([selected.future, cancelled.future]));
    } finally {
      await detach();
    }
  }
}

final class _DigestJob {
  _DigestJob(this.file, this.expectedSize, this.expectedHash, this.remove) {
    // All callers can retire before a cancellation error is delivered.
    _result.future.ignore();
  }
  final File file;
  final int expectedSize;
  final String expectedHash;
  final void Function() remove;
  final _result = Completer<Digest>();
  final _digest = _DigestValue();
  late final _input = sha256.startChunkedConversion(_digest);
  StreamSubscription<List<int>>? _subscription;
  bool _started = false, _finished = false;
  int _received = 0;
  int waiters = 0;
  Future<Digest> get future => _result.future;

  void start() {
    if (_started || _finished) return;
    _started = true;
    try {
      _subscription = file.openRead().listen(
        (bytes) {
          if (_finished) return;
          _received += bytes.length;
          if (_received > expectedSize) {
            unawaited(
              _fail(StateError('Catalog stream exceeds expected size')),
            );
            return;
          }
          try {
            _input.add(bytes);
          } on Object catch (error, stack) {
            unawaited(_fail(error, stack));
          }
        },
        onError: (Object error, StackTrace stack) {
          unawaited(_fail(error, stack));
        },
        onDone: () {
          if (_finished) return;
          if (_received != expectedSize) {
            unawaited(_fail(StateError('Catalog stream size changed')));
            return;
          }
          _input.close();
          final digest = _digest.value!;
          if (digest.toString() != expectedHash) {
            unawaited(
              _fail(StateError('Catalog integrity verification failed')),
            );
            return;
          }
          _finished = true;
          remove(); // A later caller must start a new read, even in this process.
          _result.complete(digest);
        },
      );
      if (_finished) unawaited(_subscription!.cancel());
    } on Object catch (error, stack) {
      unawaited(_fail(error, stack));
    }
  }

  Future<void> cancelIfRunning() =>
      _fail(const CatalogPackVerificationCancelled());

  Future<void> _fail(Object error, [StackTrace? stack]) async {
    if (_finished) return;
    _finished = true;
    remove(); // Never let a new waiter attach to a cancelled/failed read.
    try {
      await _subscription?.cancel();
    } on Object {
      // Cleanup must not replace the original cancellation/integrity failure.
    } finally {
      _result.completeError(error, stack);
    }
  }
}

final class _DigestValue implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest digest) => value = digest;
  @override
  void close() {}
}
