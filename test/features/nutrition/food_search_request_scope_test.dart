import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/features/community/services/community_owner_http_client.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_search_request_scope.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test(
    'retiring a typed food search aborts the dispatched HTTP request',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final started =
          Completer<({String path, String? authorization, String body})>();
      final release = Completer<void>();
      final client = CommunityOwnerHttpClient(http.Client());
      final scope = FoodSearchRequestScope();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        client.close();
        await server.close(force: true);
      });
      server.listen((request) async {
        final body = await request.expand((chunk) => chunk).toList();
        started.complete((
          path: request.uri.path,
          authorization: request.headers.value(HttpHeaders.authorizationHeader),
          body: String.fromCharCodes(body),
        ));
        await release.future;
        await request.response.close();
      });
      final url = Uri.http(
        '127.0.0.1:${server.port}',
        '/functions/v1/food-search',
      );
      final operation = scope.run(
        () => client.post(
          url,
          headers: {'Authorization': 'Bearer synthetic'},
          body: '{"query":"banana"}',
        ),
      );
      final abort = expectLater(
        operation,
        throwsA(isA<http.RequestAbortedException>()),
      );
      expect(await started.future.timeout(const Duration(seconds: 5)), (
        path: '/functions/v1/food-search',
        authorization: 'Bearer synthetic',
        body: '{"query":"banana"}',
      ));
      scope.cancel();
      await abort;
      release.complete();
    },
  );

  test('retired search fences only its read endpoints before send', () async {
    final scope = FoodSearchRequestScope()..cancel();
    await scope.run(() async {
      for (final path in [
        '/functions/v1/food-search',
        '/rest/v1/rpc/bil_search_community_foods',
        '/rest/v1/rpc/bil_qa_search_food_catalog_previews',
        '/rest/v1/rpc/bil_qa_get_food_catalog_details',
      ]) {
        final request = http.Request(
          'POST',
          Uri.https('example.invalid', path),
        );
        expect(
          () => FoodSearchRequestScope.bind(request),
          throwsA(isA<http.RequestAbortedException>()),
        );
      }
      for (final path in [
        '/auth/v1/token',
        '/rest/v1/rpc/bil_qa_search_food_catalog',
        '/rest/v1/rpc/bil_upsert_community_food_contribution',
      ]) {
        final request = http.Request(
          'POST',
          Uri.https('example.invalid', path),
        );
        expect(FoodSearchRequestScope.bind(request), same(request));
      }
    });
  });
}
