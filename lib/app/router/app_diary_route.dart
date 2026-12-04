part of 'app_router.dart';

Widget _buildDailyLogRoute(BuildContext _, GoRouterState state) {
  final foodLogMode = state.uri.queryParameters['foodLog'] == '1';
  final returnPath = ResponsiveAppShell.safeQuickAddReturnPath(
    state.uri.queryParameters['from'],
  );
  if (foodLogMode) {
    final photo = state.extra is DiaryMealPhotoRoute
        ? state.extra! as DiaryMealPhotoRoute
        : null;
    return DiaryRouteDay.wrap(
      state.extra,
      FoodLogPage(
        startGuide: state.uri.queryParameters['guide'] == '1',
        initialMealType: state.uri.queryParameters['meal'],
        initialAction: state.uri.queryParameters['action'],
        directPhotoCapture: state.uri.queryParameters['source'] == 'camera',
        initialImage: state.extra is XFile ? state.extra! as XFile : null,
        initialCapturedPhoto: photo,
        preferNavigatorPop: photo?.returnByPop ?? false,
        returnPath: returnPath,
      ),
    );
  }
  return DiaryRouteDay.wrap(
    state.extra,
    DailyLogPage(
      initialMealType: state.uri.queryParameters['meal'],
      focusMealEntry: state.uri.queryParameters['focus'] == 'meal',
      initialAction: state.uri.queryParameters['action'],
      directPhotoCapture: state.uri.queryParameters['source'] == 'camera',
      returnPath: returnPath,
    ),
  );
}
