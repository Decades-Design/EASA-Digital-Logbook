import 'package:web/web.dart' as web;

/// Always false: a browser doesn't say whether it had an email app to open.
Future<bool> openEmail(Uri email) async {
  web.window.location.href = '$email';
  return false;
}

/// A browser describes itself and its system in one line.
Future<Map<String, String>> describeDevice() async => {
  'Browser': web.window.navigator.userAgent,
};
