import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Safe `GoRouter` navigation helpers that prevent `GoError: There is nothing
/// to pop` on rapid double-taps, async dismissal races, or root-mounted sheets.
extension SafeGoRouterContext on BuildContext {
  void safePop<T extends Object?>([T? result]) {
    final router = GoRouter.maybeOf(this);
    if (router != null && router.canPop()) {
      router.pop<T>(result);
    }
  }
}
