import 'dart:async';

final bilConsentPresentationQueue = ConsentPresentationQueue();

/// Presents one app-owned privacy decision at a time, including native forms.
final class ConsentPresentationQueue {
  Future<void>? _pending;

  Future<T> run<T>(Future<T> Function() present) {
    final previous = _pending;
    final completed = Completer<void>();
    _pending = completed.future;
    final operation = previous == null
        ? Future<T>.sync(present)
        : previous.then((_) => present());
    return operation.whenComplete(() {
      if (identical(_pending, completed.future)) _pending = null;
      completed.complete();
    });
  }
}
