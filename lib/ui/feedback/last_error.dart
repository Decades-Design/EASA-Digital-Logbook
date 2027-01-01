import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const lastErrorKey = 'feedback.last_error';

SharedPreferences? _prefs;
String? _version;

/// Keeps the app's latest error on the device, for the pilot to send with a
/// problem report. Erasing everything clears it with the other preferences.
void keepLastError(SharedPreferences prefs) {
  _prefs = prefs;
  unawaited(
    PackageInfo.fromPlatform().then(
      (app) => _version = '${app.version} (${app.buildNumber})',
    ),
  );
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    if (!details.silent) {
      recordError('using a screen', details.exception, details.stack);
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    recordError('working in the background', error, stack);
    // Not handled, so that it is still printed.
    return false;
  };
}

/// For an error the app catches and tells the pilot about in plain words.
/// [doing] is a fixed phrase, and goes into the report.
void reportFailure(String doing, Object error, StackTrace stack) {
  debugPrint('$doing failed: $error');
  recordError(doing, error, stack);
}

void recordError(String doing, Object error, StackTrace? stack) {
  final prefs = _prefs;
  if (prefs == null) return;
  final now = DateTime.now().toUtc();
  final what = '$doing: ${_describe(error)}';
  final last = _read(prefs);
  // One that comes back with every frame would otherwise be written each time.
  if (last != null &&
      last['what'] == what &&
      now.difference(DateTime.parse(last['at'] as String)).inMinutes < 1) {
    return;
  }
  unawaited(
    prefs.setString(
      lastErrorKey,
      jsonEncode({
        'at': now.toIso8601String(),
        'version': _version,
        'what': what,
        'where': _ownFrames(stack),
      }),
    ),
  );
}

/// The latest error as text for a report, or null if there was none.
String? lastError(SharedPreferences prefs) {
  final last = _read(prefs);
  if (last == null) return null;
  final at = (last['at'] as String).substring(0, 16).replaceFirst('T', ' ');
  final version = last['version'];
  return [
    '$at UTC${version == null ? '' : ', version $version'}',
    last['what'],
    ...last['where'] as List,
  ].join('\n  ');
}

Map<String, Object?>? _read(SharedPreferences prefs) {
  final text = prefs.getString(lastErrorKey);
  return text == null ? null : jsonDecode(text) as Map<String, Object?>;
}

/// What kind of error it was. Its message is left out, because it can quote
/// what the pilot entered: a database error lists the row's values, and a
/// format error the text. A type error's names only types.
String _describe(Object error) => switch (error) {
  TypeError() => '$error',
  PlatformException(:final code) => 'PlatformException $code',
  _ => '${error.runtimeType}',
};

/// Where it happened: the first few lines of this app's own code, or of any
/// where they can't be told apart, as in a browser. Few and short, because
/// some email apps cut off a long `mailto:` address.
List<String> _ownFrames(StackTrace? stack) {
  final lines = [
    for (final line in '${stack ?? ''}'.split('\n'))
      if (line.trim() case final frame when frame.isNotEmpty)
        frame.length > 120 ? frame.substring(0, 120) : frame,
  ];
  final own = lines.where((line) => line.contains('package:easa_digital_log/'));
  return (own.isEmpty ? lines : own).take(4).toList();
}
