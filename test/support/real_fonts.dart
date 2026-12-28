import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the app's own fonts. Without this a test draws every letter as a
/// square of the font size, which is wider than the real ones, so a test about
/// what fits on a screen would be about the wrong text.
Future<void> loadAppFonts() async {
  const families = {
    'Inter': ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold'],
    'Space Grotesk': ['SemiBold', 'Bold'],
    'IBM Plex Sans': ['Regular', 'Medium', 'SemiBold', 'Bold', 'Italic'],
    'IBM Plex Mono': ['Regular', 'Medium', 'SemiBold'],
  };
  for (final MapEntry(key: family, value: weights) in families.entries) {
    final loader = FontLoader(family);
    for (final weight in weights) {
      final name = '${family.replaceAll(' ', '')}-$weight.ttf';
      loader.addFont(
        File(
          'assets/fonts/$name',
        ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await loader.load();
  }
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}
