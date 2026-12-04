import 'dart:js_interop';

import 'web_diary_print_surface.dart';

@JS('window')
external _PrintWindow get _window;

extension type _PrintWindow(JSObject value) implements JSObject {
  external _PrintWindow? open(String url, String target, String features);
  external _PrintDocument get document;
  external set opener(JSObject? value);
  external void print();
  external void addEventListener(String event, JSFunction callback);
}

extension type _PrintDocument(JSObject value) implements JSObject {
  external set title(String value);
  external _PrintElement get body;
  external _PrintElement createElement(String tag);
}

extension type _PrintElement(JSObject value) implements JSObject {
  external set textContent(String value);
  external set dir(String value);
  external void setAttribute(String name, String value);
  external void appendChild(_PrintElement element);
  external void remove();
}

extension type _PrintFrame(JSObject value) implements _PrintElement {
  external _PrintWindow? get contentWindow;
}

void _writeReport(
  _PrintWindow window,
  String title,
  List<String> lines, {
  required bool rtl,
  String? localeTag,
}) {
  final document = window.document;
  document.title = title;
  final body = document.body;
  body.dir = rtl ? 'rtl' : 'ltr';
  if (localeTag != null) body.setAttribute('lang', localeTag);
  body.setAttribute('style', 'font: 16px system-ui,sans-serif; margin: 32px');
  body.appendChild(document.createElement('h1')..textContent = title);
  for (final line in lines) {
    body.appendChild(document.createElement('p')..textContent = line);
  }
}

bool printWebDiary(
  String title,
  List<String> lines, {
  required bool rtl,
  required String localeTag,
}) {
  final window = _window.open('about:blank', '_blank', 'popup');
  if (window == null) return false;
  window.opener = null;
  _writeReport(window, title, lines, rtl: rtl, localeTag: localeTag);
  window.print();
  return true;
}

/// Reserve a blank, same-origin document without moving focus to another tab.
PrivateWebPrintSurface? openPrivateWebPrintSurface() {
  final frame = _PrintFrame(_window.document.createElement('iframe').value);
  frame.setAttribute('aria-hidden', 'true');
  frame.setAttribute('tabindex', '-1');
  frame.setAttribute(
    'style',
    'position:fixed;inset:auto 0 0 auto;width:1px;height:1px;border:0;'
        'opacity:0;pointer-events:none',
  );
  _window.document.body.appendChild(frame);
  if (frame.contentWindow == null) {
    frame.remove();
    return null;
  }
  return _FramePrintSurface(frame);
}

final class _FramePrintSurface implements PrivateWebPrintSurface {
  _FramePrintSurface(this._frame);

  final _PrintFrame _frame;
  bool _closed = false;

  @override
  bool present(String title, List<String> lines, {required bool rtl}) {
    final window = _frame.contentWindow;
    if (_closed || window == null) return false;
    try {
      _writeReport(window, title, lines, rtl: rtl);
      window.addEventListener('afterprint', ((JSAny? _) => scrub()).toJS);
      window.print();
      return true;
    } on Object {
      scrub();
      return false;
    }
  }

  @override
  void scrub() {
    if (_closed) return;
    _closed = true;
    try {
      _frame.contentWindow?.document.body.textContent = '';
    } on Object {
      // The browser can retire the print document before the callback.
    } finally {
      _frame.remove();
    }
  }
}
