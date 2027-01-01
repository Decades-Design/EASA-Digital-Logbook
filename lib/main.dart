import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:shared_preferences/shared_preferences.dart';

import 'brand.dart';
import 'data/app_database_bootstrap.dart';
import 'data/logbook_storage.dart';
import 'ui/feedback/last_error.dart';
import 'ui/preferences/app_preferences.dart';
import 'ui/providers/database_provider.dart';
import 'ui/recovery/database_recovery_screen.dart';
import 'ui/recovery/storage_unavailable_screen.dart';
import 'ui/settings/about_logbook_screen.dart';
import 'ui/shell/app_shell.dart';
import 'ui/site/site_app.dart';
import 'ui/sync/sync_controller.dart';
import 'ui/theme/app_theme.dart';
import 'ui/welcome/welcome_screen.dart';
import 'ui/widgets/date_format.dart';
import 'ui/widgets/keyboard_done_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  keepLastError(prefs);
  runApp(RootApp(prefs: prefs));
}

/// #90 AC5: owns the one decision that has to happen before the rest of the
/// app can exist at all — did the database open healthy? A plain
/// `runApp(App())` can't express "actually, show a recovery screen instead"
/// once it's already committed to a widget tree, so this stays a
/// `StatefulWidget` at the root and re-bootstraps in place after a restore,
/// rather than main() picking one branch once and being stuck with it.
///
/// It also owns the app's only [ProviderScope]. Don't split the overrides
/// across an outer and a nested scope: a provider that isn't itself
/// overridden lives in the outermost scope, so every repository would read
/// `databaseProvider` from there and miss the nested override.
class RootApp extends StatefulWidget {
  const RootApp({
    required this.prefs,
    this.bootstrap = bootstrapRealAppDatabase,
    super.key,
  });

  final SharedPreferences prefs;

  /// Replaced in tests, which have no platform app-support directory.
  final Future<DatabaseBootstrapResult> Function() bootstrap;

  @override
  State<RootApp> createState() => _RootAppState();
}

class _RootAppState extends State<RootApp> {
  DatabaseBootstrapResult? _result;
  bool _swapped = false;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    final result = await widget.bootstrap();
    if (result is DatabaseBootstrapReady) {
      await result.storage.takeSnapshot(result.db);
    }
    if (mounted) {
      setState(() => _result = result);
    }
  }

  /// Passed to `DatabaseRecoveryScreen` as `onRestored` — re-runs bootstrap
  /// against whatever file restoration just put in place. A database that's
  /// healthy this time swaps this screen for the real app; one that isn't
  /// (a bad backup file) keeps the pilot on the recovery screen with the
  /// new failure reason, rather than looping silently.
  Future<void> _retryAfterRestore() => _bootstrap();

  /// See [RestoreLogbook].
  Future<void> _restore(StagedLogbook staged, {required String message}) async {
    final ready = _result as DatabaseBootstrapReady;
    await ready.storage.keepReplaced(ready.db);

    await _swapDatabase(
      ready,
      staged.putInPlace,
      done: message,
      failed: 'The backup could not be restored. Nothing was changed.',
    );
  }

  /// See [EraseEverything].
  Future<void> _erase() async {
    final ready = _result as DatabaseBootstrapReady;
    await _swapDatabase(
      ready,
      () async {
        await ready.storage.erase();
        await widget.prefs.clear();
      },
      done: 'Everything was erased.',
      failed: 'Not everything could be erased. Please try again.',
    );
  }

  /// Closes the database, runs [change] on its file, and starts the app again
  /// on what is there then.
  Future<void> _swapDatabase(
    DatabaseBootstrapReady ready,
    Future<void> Function() change, {
    required String done,
    required String failed,
  }) async {
    // Takes down every screen and provider, so that nothing still reads the
    // database when it closes.
    setState(() {
      _result = null;
      _swapped = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    var outcome = done;
    try {
      await ready.db.close();
      await change();
    } catch (error, stack) {
      reportFailure('replacing the logbook', error, stack);
      outcome = failed;
    }
    await _bootstrap();
    await WidgetsBinding.instance.endOfFrame;
    _messenger.currentState?.showSnackBar(SnackBar(content: Text(outcome)));
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;

    if (result == null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        // Not `home`, whose navigator would put its own address in a browser.
        builder: (_, _) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    if (result is DatabaseBootstrapCorrupt) {
      return MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: DatabaseRecoveryScreen(
          storage: result.storage,
          detail: result.detail,
          onRestored: _retryAfterRestore,
        ),
      );
    }

    if (result is DatabaseBootstrapUnavailable) {
      return MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: StorageUnavailableScreen(
          message: result.message,
          onRetry: _bootstrap,
        ),
      );
    }

    final ready = result as DatabaseBootstrapReady;
    return ProviderScope(
      observers: const [_FailureLogger()],
      overrides: [
        sharedPreferencesProvider.overrideWithValue(widget.prefs),
        databaseProvider.overrideWithValue(ready.db),
        logbookStorageProvider.overrideWithValue(ready.storage),
        restoreLogbookProvider.overrideWithValue(_restore),
        eraseEverythingProvider.overrideWithValue(_erase),
      ],
      child: MainApp(
        messengerKey: _messenger,
        // After a restore or an erase, the page it was asked for on no longer
        // fits what is there.
        startAt: _swapped ? Uri(path: '/') : null,
      ),
    );
  }
}

/// Screens show a plain "could not be loaded" message when a provider fails;
/// this keeps the actual error, and puts it in the `flutter run` output.
final class _FailureLogger extends ProviderObserver {
  const _FailureLogger();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    // Another provider's failure, already seen here.
    if (error is ProviderException) return;
    recordError('loading data', error, stackTrace);
    if (kDebugMode) {
      debugPrint('${context.provider} failed: $error\n$stackTrace');
    }
  }
}

class MainApp extends ConsumerWidget {
  const MainApp({
    super.key,
    this.messengerKey,
    this.website = kIsWeb,
    this.startAt,
  });

  final GlobalKey<ScaffoldMessengerState>? messengerKey;

  /// Only tests say otherwise.
  final bool website;

  /// The website's address to start from, in place of the browser's.
  final Uri? startAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (website) return SiteApp(messengerKey: messengerKey, startAt: startAt);
    return MaterialApp(
      title: appName,
      scaffoldMessengerKey: messengerKey,
      navigatorObservers: [ref.watch(openPagesProvider)],
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      // Above the navigator, so dialogs and pushed screens get it too.
      builder: (context, child) => DateFormatScope(
        format: ref.watch(dateFormatProvider),
        child: KeyboardDoneBar(child: child!),
      ),
      home: const AboutLogbookGate(child: WelcomeGate(child: AppShell())),
    );
  }
}
