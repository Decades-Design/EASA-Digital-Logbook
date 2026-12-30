import 'package:flutter/material.dart';

/// Which pages are open on top of the app's tabs.
///
/// A form holds the entry as it was when it was opened, and saves all of it. If
/// syncing replaced that entry meanwhile, saving the form would undo what the
/// other device changed, without anyone noticing. So nothing is received while
/// a page is open, other than one that [allow]s it.
class OpenPages extends NavigatorObserver with ChangeNotifier {
  final _routes = <Route<dynamic>>[];
  final _allowed = <Route<dynamic>>{};

  bool get atRest => _routes.length <= 1 || _allowed.contains(_routes.last);

  void allow(Route<dynamic> route) {
    if (_allowed.add(route)) notifyListeners();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    notifyListeners();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _gone(oldRoute);
    if (newRoute != null) didPush(newRoute, null);
  }

  void _gone(Route<dynamic> route) {
    _routes.remove(route);
    _allowed.remove(route);
    notifyListeners();
  }
}
