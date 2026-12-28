import 'dart:js_interop';

import 'package:web/web.dart' as web;

JSFunction? _current;

/// Asks before the browser closes or reloads the page while [unsaved] says
/// there is something to lose. The browser chooses the words.
void guardLeaving(bool Function() unsaved) {
  // The app starts afresh after a restore, and brings a new guard.
  if (_current case final old?) {
    web.window.removeEventListener('beforeunload', old);
  }
  final listener = ((web.Event event) {
    if (unsaved()) event.preventDefault();
  }).toJS;
  _current = listener;
  web.window.addEventListener('beforeunload', listener);
}
