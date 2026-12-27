import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Empty settings, for any screen that reads one: `main()` normally supplies
/// the real ones. Pass [values] to start from settings already chosen.
Future<Override> preferencesOverride([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  return sharedPreferencesProvider.overrideWithValue(
    await SharedPreferences.getInstance(),
  );
}
