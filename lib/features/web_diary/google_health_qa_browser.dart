import 'dart:async';
import 'dart:js_interop';

import 'google_health_qa_link.dart';

@JS('window')
external _QaWindow get _window;

extension type _QaWindow(JSObject value) implements JSObject {
  external _QaWindow? open(String url, String target, String features);
  external _QaLocation get location;
  external set opener(JSObject? value);
  external void close();
}

extension type _QaLocation(JSObject value) implements JSObject {
  external set href(String value);
}

@JS('BroadcastChannel')
extension type _QaChannel._(JSObject value) implements JSObject {
  external _QaChannel(String name);
  external set onmessage(JSFunction listener);
  external void close();
}

extension type _QaMessageEvent(JSObject value) implements JSObject {
  external String get origin;
  external JSAny? get data;
}

GoogleHealthQaTab? openGoogleHealthQaTab() {
  try {
    final popup = _window.open('about:blank', '_blank', 'popup');
    if (popup == null) return null;
    popup.opener = null;
    return _GoogleHealthQaPopup(popup);
  } on Object {
    return null;
  }
}

final class _GoogleHealthQaPopup implements GoogleHealthQaTab {
  _GoogleHealthQaPopup(this.popup);
  final _QaWindow popup;
  _QaChannel? _channel;
  Completer<GoogleHealthQaRelayMessage?>? _result;

  @override
  Future<GoogleHealthQaRelayMessage?> authorize({
    required Uri target,
    required String state,
    required String origin,
  }) {
    final response = Completer<GoogleHealthQaRelayMessage?>();
    _result = response;
    try {
      final channel = _QaChannel('bil-google-health-qa:$state');
      _channel = channel;
      channel.onmessage = ((_QaMessageEvent event) {
        final value = event.data;
        if (response.isCompleted ||
            event.origin != origin ||
            value == null ||
            !value.isA<JSString>()) {
          return;
        }
        response.complete((
          origin: event.origin,
          data: (value as JSString).toDart,
        ));
      }).toJS;
      popup.location.href = target.toString();
    } on Object {
      close();
    }
    return response.future.timeout(
      const Duration(minutes: 10),
      onTimeout: () {
        close();
        return null;
      },
    );
  }

  @override
  void close() {
    _channel?.close();
    _channel = null;
    final pending = _result;
    if (pending != null && !pending.isCompleted) pending.complete(null);
    _result = null;
    try {
      popup.close();
    } on Object {
      // A Google browsing-context transition can sever this tab handle.
    }
  }
}
