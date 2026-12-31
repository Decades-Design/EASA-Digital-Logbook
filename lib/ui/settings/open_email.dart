import 'package:flutter/services.dart';

/// Opens [email], a `mailto:` address, in the pilot's email app. Nothing is
/// sent until they send it there. False if no email app is known to have
/// opened.
Future<bool> openEmail(Uri email) async {
  try {
    // Answered by MainActivity.kt and AppDelegate.swift.
    return await const MethodChannel(
          'logbook/email',
        ).invokeMethod<bool>('open', '$email') ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
