import 'dart:async';

import 'package:http/http.dart' as http;

/// Ties read-only food lookups to the lifetime of the current typed query.
/// Supabase still supplies the normal request headers and session handling.
final class FoodSearchRequestScope {
  static final _zoneKey = Object();
  final _retired = Completer<void>();

  static FoodSearchRequestScope? get current =>
      Zone.current[_zoneKey] as FoodSearchRequestScope?;
  bool get isRetired => _retired.isCompleted;
  Future<void> get retired => _retired.future;

  Future<T> run<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {_zoneKey: this});

  void cancel() {
    if (!_retired.isCompleted) _retired.complete();
  }

  /// Selection surfaces expose a lifetime predicate instead of a stream.
  Future<T> runWhileCurrent<T>(
    bool Function() isCurrent,
    Future<T> Function() action,
  ) async {
    final retirement = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!isCurrent()) cancel();
    });
    try {
      if (!isCurrent()) cancel();
      return await run(action);
    } finally {
      retirement.cancel();
      cancel();
    }
  }

  static http.BaseRequest bind(http.BaseRequest request) {
    final scope = Zone.current[_zoneKey] as FoodSearchRequestScope?;
    if (scope == null || request is! http.Request) return request;
    final path = request.url.path;
    if (path != '/functions/v1/food-search' &&
        path != '/rest/v1/rpc/bil_qa_search_food_catalog_previews' &&
        path != '/rest/v1/rpc/bil_qa_get_food_catalog_details' &&
        path != '/rest/v1/rpc/bil_shared_food_search_v1' &&
        path != '/rest/v1/rpc/bil_shared_food_get_v1' &&
        path != '/rest/v1/rpc/bil_search_community_foods') {
      return request;
    }
    if (scope._retired.isCompleted) {
      throw http.RequestAbortedException(request.url);
    }
    return http.AbortableRequest(
        request.method,
        request.url,
        abortTrigger: scope._retired.future,
      )
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
  }
}
