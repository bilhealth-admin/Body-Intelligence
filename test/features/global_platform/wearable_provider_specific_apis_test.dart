import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/provider_specific_wearable_apis.dart';
import 'package:body_intelligence_log/features/global_platform/wearables/provider_wearable_adapters.dart';

final class _Transport implements WearableHttpTransport {
  const _Transport(this.status, this.headers, this.payload);

  final int status;
  final Map<String, String> headers;
  final Map<String, Object?> payload;

  @override
  Future<WearableHttpResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    Uint8List? body,
  }) async => WearableHttpResponse(
    statusCode: status,
    headers: this.headers,
    body: Uint8List.fromList(utf8.encode(jsonEncode(payload))),
  );
}

void main() {
  test('native provider APIs preserve cursors and deletes', () async {
    final cases = <(WearableRemoteApi, WearableVendor, String)>[
      (
        AppleWatchWearableApi(
          const _Transport(200, <String, String>{}, <String, Object?>{
            'records': <Object?>[],
            'deletedIds': <String>['a-deleted'],
            'anchor': 'a',
          }),
        ),
        WearableVendor.appleWatch,
        'a',
      ),
      (
        WearOsWearableApi(
          const _Transport(200, <String, String>{}, <String, Object?>{
            'records': <Object?>[],
            'deletedIds': <String>['w-deleted'],
            'changeToken': 'w',
          }),
        ),
        WearableVendor.wearOs,
        'w',
      ),
    ];

    for (final (api, vendor, expectedCursor) in cases) {
      final result = await api.fetch(
        vendor: vendor,
        accessTokenRef: 'token',
        cursor: null,
        asOf: DateTime.utc(2026),
      );
      expect(result['nextCursor'], expectedCursor);
      expect(result['deletedIds'], isNotEmpty);
    }
  });

  test('native credentials cannot be reused by cloud partners', () async {
    const broker = NativeWearableCredentialBroker();
    expect(await broker.session(WearableVendor.appleWatch.name), isNotNull);
    expect(await broker.session(WearableVendor.wearOs.name), isNotNull);
    expect(await broker.session(WearableVendor.garmin.name), isNull);
    expect(await broker.session(WearableVendor.fitbit.name), isNull);
    expect(await broker.session(WearableVendor.samsung.name), isNull);
  });

  test('provider errors are mapped', () async {
    expect(
      () =>
          WearOsWearableApi(
            const _Transport(429, <String, String>{
              'retry-after': '30',
            }, <String, Object?>{}),
          ).fetch(
            vendor: WearableVendor.wearOs,
            accessTokenRef: 'x',
            cursor: null,
            asOf: DateTime.utc(2026),
          ),
      throwsStateError,
    );
  });
}
