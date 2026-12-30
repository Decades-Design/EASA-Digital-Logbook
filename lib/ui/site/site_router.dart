import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../settings/about_logbook_screen.dart';
import '../welcome/welcome_screen.dart';
import '../widgets/adaptive.dart';
import 'leave_guard.dart'
    if (dart.library.js_interop) 'leave_guard_web.dart'
    show guardLeaving;
import 'site_pages.dart';
import 'site_shell.dart';

/// Where the website is: a section, and the pages opened from it one after
/// another. Keeps the browser's address and its Back and Forward in step.
///
/// The screens open each other with `Navigator.push`, on the website as on a
/// phone. This watches the navigator they do it on, rather than owning a list
/// of pages, so a screen need not know which of the two it is on.
class SiteRouter extends RouterDelegate<Uri> with ChangeNotifier {
  SiteRouter() {
    guardLeaving(() => _pages.any((page) => _holdsUnsaved(page.route)));
  }

  /// Dialogs open here, over the whole window. Pages open on [pagesKey], under
  /// the menu.
  final _rootKey = GlobalKey<NavigatorState>();
  final pagesKey = GlobalKey<NavigatorState>();

  late final pagesObserver = _Observer(this);

  SiteSection _section = SiteSection.logbook;
  SiteSection get section => _section;

  final _pages = <({Route<dynamic> route, Uri uri, String label})>[];

  /// The label of each page opened from the section, with what goes back to it.
  List<(String, VoidCallback)> get trail => [
    (_section.label, () => unawaited(go(_section.uri))),
    for (final page in _pages) (page.label, () => unawaited(go(page.uri))),
  ];

  String get title => trail.last.$1;

  @override
  Uri get currentConfiguration => _pages.lastOrNull?.uri ?? _section.uri;

  /// Whether the browser asked for an address that has no page of its own, so
  /// the address to show instead takes its place in the browser's history.
  bool replacesAddress = false;

  /// Where to start, once the menu and the pages under it are there: after the
  /// first frame, or once a new pilot has read what comes before the app.
  Uri? _startAt;

  /// A page to go to once the unsaved form in the way has closed.
  ({Route<dynamic> blocked, Uri target})? _pending;

  static bool _holdsUnsaved(Route<dynamic> route) =>
      route.popDisposition == RoutePopDisposition.doNotPop;

  /// Opens [uri], closing whatever is not on the way to it. A form with
  /// unsaved changes asks first, and stays if the pilot says so.
  Future<void> go(Uri uri) async {
    _pending = null;
    final root = _rootKey.currentState;
    final navigator = pagesKey.currentState;
    if (root == null || navigator == null) {
      _startAt = uri;
      return;
    }
    root.popUntil((route) => route.isFirst || _holdsUnsaved(route));

    final open = _pages.lastIndexWhere((page) => page.uri == uri);
    while (_pages.length > open + 1) {
      final route = _pages.last.route;
      if (_holdsUnsaved(route)) {
        _pending = (blocked: route, target: uri);
        await navigator.maybePop();
        // Puts the address back if Back was what got us here.
        notifyListeners();
        return;
      }
      navigator.pop();
    }
    if (open >= 0) return;

    final screen = screenAt(uri);
    final section = sectionOf(uri);
    replacesAddress = screen == null && uri != section.uri;
    _section = section;
    notifyListeners();
    if (screen != null) {
      unawaited(navigator.push<void>(AppPageRoute(builder: (_) => screen)));
    }
  }

  void start() {
    if (_startAt case final uri?) {
      _startAt = null;
      unawaited(go(uri));
    }
  }

  /// Any use of the page itself means the pilot stayed on it.
  void forgetPending() => _pending = null;

  void _opened(Route<dynamic> route) {
    if (route is! AppPageRoute) return;
    final page = sitePageOf(route.builder(route.navigator!.context));
    final from = currentConfiguration;
    final uri = page.uri(from);
    _pages.add((route: route, uri: uri, label: page.label));
    _changed();
  }

  void _closed(Route<dynamic> route) {
    _pages.removeWhere((page) => page.route == route);
    _changed();
    if (_pending case final pending? when pending.blocked == route) {
      _pending = null;
      scheduleMicrotask(() => go(pending.target));
    }
  }

  /// A navigator can be told of a change while the frame is being built.
  void _changed() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }

  @override
  Future<void> setInitialRoutePath(Uri configuration) {
    _startAt = configuration;
    _section = sectionOf(configuration);
    return SynchronousFuture(null);
  }

  @override
  Future<void> setNewRoutePath(Uri configuration) => go(configuration);

  /// Only a phone's own Back button asks this. A browser's arrives as an
  /// address.
  @override
  Future<bool> popRoute() async {
    if (await _rootKey.currentState?.maybePop() ?? false) return true;
    return await pagesKey.currentState?.maybePop() ?? false;
  }

  Widget _before(Widget page) => SiteShell(router: this, before: page);

  @override
  Widget build(BuildContext context) => Navigator(
    key: _rootKey,
    pages: [
      MaterialPage<void>(
        child: AboutLogbookGate(
          frame: _before,
          child: WelcomeGate(
            frame: _before,
            child: SiteShell(router: this),
          ),
        ),
      ),
    ],
    onDidRemovePage: (_) {},
  );
}

class _Observer extends NavigatorObserver {
  _Observer(this._router);

  final SiteRouter _router;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _router._opened(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _router._closed(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _router._closed(route);
}

/// An address is all there is to say about where the website is.
class SiteAddressParser extends RouteInformationParser<Uri> {
  const SiteAddressParser();

  @override
  Future<Uri> parseRouteInformation(
    RouteInformation routeInformation,
  ) => SynchronousFuture(
    // Without a trailing slash, so that each page has one address.
    Uri(
      path:
          '/${routeInformation.uri.pathSegments.where((part) => part.isNotEmpty).join('/')}',
    ),
  );

  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

/// Tells the browser about a new address, replacing the present one where it
/// led nowhere. Adding to the history there would trap Back: it would return
/// to the address that sends the pilot on again.
class SiteAddressProvider extends PlatformRouteInformationProvider {
  SiteAddressProvider({
    required super.initialRouteInformation,
    required this.router,
  });

  final SiteRouter router;

  @override
  void routerReportsNewRouteInformation(
    RouteInformation routeInformation, {
    RouteInformationReportingType type = RouteInformationReportingType.none,
  }) {
    super.routerReportsNewRouteInformation(
      routeInformation,
      type: router.replacesAddress
          ? RouteInformationReportingType.neglect
          : type,
    );
    router.replacesAddress = false;
  }
}
