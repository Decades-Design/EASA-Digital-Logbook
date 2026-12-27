import 'database.dart';
import 'logbook_storage.dart';
import 'logbook_storage_io.dart'
    if (dart.library.js_interop) 'logbook_storage_web.dart';

/// What [bootstrapRealAppDatabase] found — #90 AC5's detection step. A
/// sealed result rather than a thrown exception, since "the database is
/// corrupt" is an expected, recoverable startup outcome here (`main()`
/// routes to `DatabaseRecoveryScreen`), not a bug to crash on.
sealed class DatabaseBootstrapResult {
  const DatabaseBootstrapResult();
}

class DatabaseBootstrapReady extends DatabaseBootstrapResult {
  const DatabaseBootstrapReady(this.db, {required this.storage});

  final AppDatabase db;
  final LogbookStorage storage;
}

class DatabaseBootstrapCorrupt extends DatabaseBootstrapResult {
  const DatabaseBootstrapCorrupt({required this.storage, this.detail});

  final LogbookStorage storage;

  /// The exception or `quick_check` result that triggered recovery mode —
  /// shown on `DatabaseRecoveryScreen` so a pilot who contacts support has
  /// something concrete to quote, not a debugging aid this code relies on.
  final String? detail;
}

/// The logbook cannot be reached, but nothing says it is damaged.
class DatabaseBootstrapUnavailable extends DatabaseBootstrapResult {
  const DatabaseBootstrapUnavailable(this.message);

  final String message;
}

/// Finds this platform's [LogbookStorage], opens the logbook in it, and checks
/// it's healthy (#90 AC5, `isDatabaseHealthy`). Called from `main()` before
/// the rest of the app exists — see
/// `lib/ui/providers/database_provider.dart` for why a ready result's
/// [AppDatabase] is threaded in as a provider override rather than resolved
/// lazily inside a provider body.
Future<DatabaseBootstrapResult> bootstrapRealAppDatabase() async {
  final LogbookStorage storage;
  try {
    storage = await openLogbookStorage();
  } on LogbookStorageUnavailable catch (unavailable) {
    return DatabaseBootstrapUnavailable(unavailable.message);
  }

  final AppDatabase db;
  try {
    db = await storage.open();
  } on LogbookStorageUnavailable catch (unavailable) {
    return DatabaseBootstrapUnavailable(unavailable.message);
  } catch (error) {
    return DatabaseBootstrapCorrupt(storage: storage, detail: error.toString());
  }

  if (await isDatabaseHealthy(db)) {
    return DatabaseBootstrapReady(db, storage: storage);
  }

  // A corrupt database that still opened (SQLite's own quick_check caught
  // something the open/migration path didn't) must not be left holding a
  // live connection while recovery mode replaces the file underneath it.
  await db.close();
  return DatabaseBootstrapCorrupt(
    storage: storage,
    detail: 'PRAGMA quick_check reported a problem with the database file.',
  );
}
