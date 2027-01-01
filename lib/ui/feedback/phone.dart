import 'package:flutter/services.dart';

// Answered by MainActivity.kt and AppDelegate.swift.
const _channel = MethodChannel('logbook/feedback');

/// Opens [email], a `mailto:` address, in the pilot's email app. Nothing is
/// sent until they send it there. False if no email app is known to have
/// opened.
Future<bool> openEmail(Uri email) async {
  try {
    return await _channel.invokeMethod<bool>('openEmail', '$email') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// What the app runs on, by what to call each part: the make and model, never
/// anything that tells this device from another of its kind.
Future<Map<String, String>> describeDevice() async {
  try {
    return await _channel.invokeMapMethod<String, String>('device') ?? const {};
  } on PlatformException {
    return const {};
  } on MissingPluginException {
    return const {};
  }
}
