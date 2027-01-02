import 'package:flutter/widgets.dart';

/// For a form whose save button closes it. A second tap while the first is
/// being written would store the entry twice, and close the page below too.
mixin SaveOnce<T extends StatefulWidget> on State<T> {
  bool _saving = false;

  Future<void> saveOnce(Future<void> Function() save) async {
    if (_saving) return;
    _saving = true;
    try {
      await save();
    } finally {
      _saving = false;
    }
  }
}
