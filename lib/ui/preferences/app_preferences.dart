import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../export/pilot_signature.dart';
import '../widgets/date_format.dart';

/// The app's first real Riverpod state (`ProviderScope` has wrapped
/// `main.dart` since M0, but nothing used it until Settings). Overridden in
/// `main()` with the real instance from `SharedPreferences.getInstance()`
/// before `runApp` — reading this before that override is a programming
/// error, not a recoverable one.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in main() before runApp',
  );
});

const _themeModeKey = 'settings.theme_mode';

ThemeMode _decodeThemeMode(String? value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String _encodeThemeMode(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};

/// The app's theme override — Light/Dark/System, persisted via
/// `shared_preferences`. `ThemeMode.system` (follow the device) is the
/// default for a pilot who has never opened Settings.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => _decodeThemeMode(
    ref.watch(sharedPreferencesProvider).getString(_themeModeKey),
  );

  void set(ThemeMode mode) {
    state = mode;
    ref
        .read(sharedPreferencesProvider)
        .setString(_themeModeKey, _encodeThemeMode(mode));
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// Whether the Settings clock-sample row shows the device's local time
/// alongside Zulu, or Zulu only. Doesn't yet drive any rendering outside
/// Settings itself — no other screen in the app currently displays a flight
/// time in anything but UTC (CLAUDE.md rule 3), so there is nowhere else for
/// this preference to apply yet.
enum TimeDisplayPreference { localWithUtc, utcOnly }

const _timeDisplayKey = 'settings.time_display';

TimeDisplayPreference _decodeTimeDisplay(String? value) => value == 'utcOnly'
    ? TimeDisplayPreference.utcOnly
    : TimeDisplayPreference.localWithUtc;

String _encodeTimeDisplay(TimeDisplayPreference preference) =>
    switch (preference) {
      TimeDisplayPreference.utcOnly => 'utcOnly',
      TimeDisplayPreference.localWithUtc => 'localWithUtc',
    };

class TimeDisplayNotifier extends Notifier<TimeDisplayPreference> {
  @override
  TimeDisplayPreference build() => _decodeTimeDisplay(
    ref.watch(sharedPreferencesProvider).getString(_timeDisplayKey),
  );

  void set(TimeDisplayPreference preference) {
    state = preference;
    ref
        .read(sharedPreferencesProvider)
        .setString(_timeDisplayKey, _encodeTimeDisplay(preference));
  }
}

final timeDisplayProvider =
    NotifierProvider<TimeDisplayNotifier, TimeDisplayPreference>(
      TimeDisplayNotifier.new,
    );

const _saveSyncKeyKey = 'sync.save_key';

/// Whether to keep the key to the online logbook in the pilot's Google or Apple
/// account. On unless they turned it off.
class SaveSyncKeyNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(_saveSyncKeyKey) ?? true;

  void set(bool save) {
    state = save;
    ref.read(sharedPreferencesProvider).setBool(_saveSyncKeyKey, save);
  }
}

final saveSyncKeyProvider = NotifierProvider<SaveSyncKeyNotifier, bool>(
  SaveSyncKeyNotifier.new,
);

const _dateFormatKey = 'settings.date_format';

/// The date format chosen in Settings, stored by enum name. Screens read it
/// through `context.dateFormat`, not this provider.
class DateFormatNotifier extends Notifier<AppDateFormat> {
  @override
  AppDateFormat build() =>
      AppDateFormat.values.asNameMap()[ref
          .watch(sharedPreferencesProvider)
          .getString(_dateFormatKey)] ??
      AppDateFormat.dayFirstDashes;

  void set(AppDateFormat format) {
    state = format;
    ref.read(sharedPreferencesProvider).setString(_dateFormatKey, format.name);
  }
}

final dateFormatProvider = NotifierProvider<DateFormatNotifier, AppDateFormat>(
  DateFormatNotifier.new,
);

const _hasEditedCommittedEntryKey = 'entry.has_edited_committed';

/// Whether the pilot has ever gone through editing a committed flight
/// before (#59) — gates the one-line explanation of why that differs from
/// editing a draft, shown only the first time so it doesn't become a
/// dismiss-and-ignore ritual on every later edit.
class HasEditedCommittedEntryNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref
          .watch(sharedPreferencesProvider)
          .getBool(_hasEditedCommittedEntryKey) ??
      false;

  void markSeen() {
    if (state) return;
    state = true;
    ref
        .read(sharedPreferencesProvider)
        .setBool(_hasEditedCommittedEntryKey, true);
  }
}

final hasEditedCommittedEntryProvider =
    NotifierProvider<HasEditedCommittedEntryNotifier, bool>(
      HasEditedCommittedEntryNotifier.new,
    );

/// Raised when the page's meaning changes, so that everyone reads it again.
const aboutLogbookVersion = 1;

const aboutLogbookAcceptedKey = 'about.accepted_version';

/// Whether the pilot has accepted what the app can and can't do (#94).
class AboutLogbookAcceptedNotifier extends Notifier<bool> {
  @override
  bool build() =>
      (ref.watch(sharedPreferencesProvider).getInt(aboutLogbookAcceptedKey) ??
          0) >=
      aboutLogbookVersion;

  void accept() {
    state = true;
    ref
        .read(sharedPreferencesProvider)
        .setInt(aboutLogbookAcceptedKey, aboutLogbookVersion);
  }
}

final aboutLogbookAcceptedProvider =
    NotifierProvider<AboutLogbookAcceptedNotifier, bool>(
      AboutLogbookAcceptedNotifier.new,
    );

const welcomeFinishedKey = 'welcome.finished';
const _welcomeStepKey = 'welcome.step';

/// How far the pilot is through the welcome guide on a new install. The step is
/// kept because the phone may close the app while a file is being chosen in
/// another one. Null until the guide has been started.
class WelcomeProgressNotifier extends Notifier<({bool finished, int? step})> {
  @override
  ({bool finished, int? step}) build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return (
      finished: prefs.getBool(welcomeFinishedKey) ?? false,
      step: prefs.getInt(_welcomeStepKey),
    );
  }

  void goTo(int step) {
    state = (finished: state.finished, step: step);
    ref.read(sharedPreferencesProvider).setInt(_welcomeStepKey, step);
  }

  void finish() {
    state = (finished: true, step: null);
    ref.read(sharedPreferencesProvider)
      ..setBool(welcomeFinishedKey, true)
      ..remove(_welcomeStepKey);
  }
}

final welcomeProgressProvider =
    NotifierProvider<WelcomeProgressNotifier, ({bool finished, int? step})>(
      WelcomeProgressNotifier.new,
    );

/// The entries needing information that the pilot has waved away on one screen,
/// by id, so a notice about them comes back when a later import adds another.
class DismissedIncompleteNotifier extends Notifier<Set<String>> {
  DismissedIncompleteNotifier(this.screen);

  final String screen;

  String get _key => 'notices.incomplete_flights_dismissed.$screen';

  @override
  Set<String> build() => {
    ...?ref.watch(sharedPreferencesProvider).getStringList(_key),
  };

  void dismiss(Iterable<String> ids) {
    state = ids.toSet();
    ref.read(sharedPreferencesProvider).setStringList(_key, state.toList());
  }
}

final dismissedIncompleteProvider =
    NotifierProvider.family<DismissedIncompleteNotifier, Set<String>, String>(
      DismissedIncompleteNotifier.new,
    );

const _lastBackupKey = 'backup.last_saved';
const _backupReminderDismissedKey = 'backup.reminder_dismissed';

/// When this device last saved a backup, and when its reminder was last
/// closed. Kept out of the database, or a restored logbook would claim the
/// backup times of the device it came from.
class BackupTimesNotifier
    extends Notifier<({DateTime? saved, DateTime? dismissed})> {
  @override
  ({DateTime? saved, DateTime? dismissed}) build() => (
    saved: _read(_lastBackupKey),
    dismissed: _read(_backupReminderDismissedKey),
  );

  DateTime? _read(String key) {
    final at = ref.watch(sharedPreferencesProvider).getInt(key);
    return at == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);
  }

  void markSaved(DateTime at) {
    state = (saved: at, dismissed: state.dismissed);
    _write(_lastBackupKey, at);
  }

  void dismissReminder(DateTime at) {
    state = (saved: state.saved, dismissed: at);
    _write(_backupReminderDismissedKey, at);
  }

  void _write(String key, DateTime at) => ref
      .read(sharedPreferencesProvider)
      .setInt(key, at.millisecondsSinceEpoch);
}

final backupTimesProvider =
    NotifierProvider<
      BackupTimesNotifier,
      ({DateTime? saved, DateTime? dismissed})
    >(BackupTimesNotifier.new);

const savedSignatureKey = 'export.saved_signature';

/// The pilot's own signature, kept to sign later exports with. Null when none
/// is saved.
///
/// Kept out of the database so that it is in no backup or data export: those
/// files are not encrypted and get sent around, and a signature is easy to
/// misuse and quick to draw again. The phone's own backup to the pilot's Google
/// or Apple account does include it, as it does the logbook. Erasing everything clears it with the other
/// preferences.
class SavedSignatureNotifier extends Notifier<PilotSignature?> {
  @override
  PilotSignature? build() => PilotSignature.tryParse(
    ref.watch(sharedPreferencesProvider).getString(savedSignatureKey),
  );

  void save(PilotSignature signature) {
    state = signature;
    ref
        .read(sharedPreferencesProvider)
        .setString(savedSignatureKey, signature.toJson());
  }

  void delete() {
    state = null;
    ref.read(sharedPreferencesProvider).remove(savedSignatureKey);
  }
}

final savedSignatureProvider =
    NotifierProvider<SavedSignatureNotifier, PilotSignature?>(
      SavedSignatureNotifier.new,
    );
