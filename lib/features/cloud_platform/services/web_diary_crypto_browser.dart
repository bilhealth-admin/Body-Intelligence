import 'dart:js_interop';
import 'dart:typed_data';

import 'aes_gcm_cloud_payload_cipher.dart';

@JS('globalThis.isSecureContext')
external bool? get _secureContext;

@JS('globalThis.crypto')
external _BrowserCrypto? get _browserCrypto;

extension type _BrowserCrypto(JSObject value) implements JSObject {
  external _SubtleCrypto? get subtle;
  external JSUint8Array getRandomValues(JSUint8Array bytes);
}

extension type _SubtleCrypto(JSObject value) implements JSObject {
  external JSPromise<JSObject> importKey(
    String format,
    JSUint8Array raw,
    String algorithm,
    bool extractable,
    JSArray<JSString> usages,
  );
  external JSPromise<JSArrayBuffer> encrypt(
    _AesParams parameters,
    JSObject key,
    JSUint8Array clear,
  );
  external JSPromise<JSArrayBuffer> decrypt(
    _AesParams parameters,
    JSObject key,
    JSUint8Array sealed,
  );
}

extension type _AesParams._(JSObject value) implements JSObject {
  external _AesParams({
    required String name,
    required JSUint8Array iv,
    required int tagLength,
  });
}

SystemAesGcmPrimitive? webDiaryCrypto() {
  if (_secureContext != true) return null;
  final crypto = _browserCrypto;
  final subtle = crypto?.subtle;
  return crypto == null || subtle == null ? null : _WebAesGcm(crypto, subtle);
}

final class _WebAesGcm implements SystemAesGcmPrimitive {
  const _WebAesGcm(this.crypto, this.subtle);
  final _BrowserCrypto crypto;
  final _SubtleCrypto subtle;
  static const _algorithm = 'AES-GCM';

  @override
  bool get isSupported => _secureContext == true;

  Future<JSObject> _key(Uint8List key, String usage) => subtle
      .importKey('raw', key.toJS, _algorithm, false, [usage.toJS].toJS)
      .toDart;

  _AesParams _parameters(Uint8List nonce) =>
      _AesParams(name: _algorithm, iv: nonce.toJS, tagLength: 128);

  @override
  Future<SystemAesGcmSealedPayload> encrypt({
    required Uint8List key,
    required Uint8List plaintext,
  }) async {
    final nonce = crypto.getRandomValues(Uint8List(12).toJS).toDart;
    final sealed = await subtle
        .encrypt(_parameters(nonce), await _key(key, 'encrypt'), plaintext.toJS)
        .toDart;
    return SystemAesGcmSealedPayload(
      nonce: nonce,
      protectedBytes: sealed.toDart.asUint8List(),
    );
  }

  @override
  Future<Uint8List> decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List protectedBytes,
  }) async {
    try {
      final clear = await subtle
          .decrypt(
            _parameters(nonce),
            await _key(key, 'decrypt'),
            protectedBytes.toJS,
          )
          .toDart;
      return clear.toDart.asUint8List();
    } on Object {
      throw const FormatException('Browser AES-GCM authentication failed.');
    }
  }
}
