import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brand.dart';
import '../preferences/app_preferences.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import 'site_router.dart';

/// What a browser gets in place of the phone's app: the same screens and look,
/// arranged as a website (`site_shell.dart`), each with an address.
class SiteApp extends ConsumerStatefulWidget {
  const SiteApp({super.key, this.messengerKey, this.startAt});

  final GlobalKey<ScaffoldMessengerState>? messengerKey;

  /// Null for the address in the browser.
  final Uri? startAt;

  @override
  ConsumerState<SiteApp> createState() => _SiteAppState();
}

class _SiteAppState extends ConsumerState<SiteApp> {
  final _router = SiteRouter();
  late final _addresses = SiteAddressProvider(
    router: _router,
    initialRouteInformation: RouteInformation(
      uri:
          widget.startAt ??
          Uri.parse(
            WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          ),
    ),
  );

  @override
  void dispose() {
    _addresses.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: appName,
    scaffoldMessengerKey: widget.messengerKey,
    debugShowCheckedModeBanner: false,
    theme: _forMouse(AppTheme.light()),
    darkTheme: _forMouse(AppTheme.dark()),
    themeMode: ref.watch(themeModeProvider),
    routerDelegate: _router,
    routeInformationParser: const SiteAddressParser(),
    routeInformationProvider: _addresses,
    builder: (context, child) => Website(
      child: DateFormatScope(
        format: ref.watch(dateFormatProvider),
        child: child!,
      ),
    ),
  );

  /// Hovering and the keyboard's focus have to show, and a message need not
  /// cross the whole window.
  static ThemeData _forMouse(ThemeData theme) => theme.copyWith(
    visualDensity: VisualDensity.standard,
    hoverColor: theme.colorScheme.primary.withValues(alpha: 0.06),
    focusColor: theme.colorScheme.primary.withValues(alpha: 0.2),
    snackBarTheme: theme.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      width: 520,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
