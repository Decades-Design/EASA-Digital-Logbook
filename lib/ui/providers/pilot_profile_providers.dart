import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pilot_record/held_aircraft_qualification.dart';
import '../../domain/pilot_record/held_rating.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/pilot_record/medical_certificate.dart';
import '../../domain/pilot_record/pilot_profile.dart';
import '../../domain/totals/starting_totals.dart';
import 'repository_providers.dart';

/// The single pilot profile this installation holds — `null` until one has
/// ever been saved (a fresh install, before any onboarding/Settings flow
/// writes one). CLAUDE.md scopes this app to one pilot; see
/// `PilotProfileRepository`'s own dartdoc for the singleton-row rationale.
final pilotProfileProvider = FutureProvider<PilotProfile?>((ref) {
  return ref.watch(pilotProfileRepositoryProvider).find();
});

/// The licences the pilot holds, in the pilot's own order, primary first. The
/// one source for which authorities a screen covers and in what order.
final licencesProvider = FutureProvider<List<Licence>>((ref) {
  return ref.watch(licenceRepositoryProvider).findAll();
});

/// Every rating/certificate the pilot currently holds, across every
/// jurisdiction.
final heldRatingsProvider = FutureProvider<List<HeldRating>>((ref) {
  return ref.watch(heldRatingRepositoryProvider).findAll();
});

/// Every aircraft-feature qualification (type rating aside — see
/// [heldRatingsProvider]) the pilot currently holds, across every
/// jurisdiction — the entry form's #105 qualification-gap check reads this
/// alongside [heldRatingsProvider] rather than each screen querying the
/// repository directly.
final heldAircraftQualificationsProvider =
    FutureProvider<List<HeldAircraftQualification>>((ref) {
      return ref.watch(heldAircraftQualificationRepositoryProvider).findAll();
    });

/// Every medical certificate on record, current and lapsed.
final medicalCertificatesProvider = FutureProvider<List<MedicalCertificate>>((
  ref,
) {
  return ref.watch(medicalCertificateRepositoryProvider).findAll();
});

/// [heldRatingsProvider] with row ids, for the screen that removes them.
final heldRatingRowsProvider = FutureProvider(
  (ref) => ref.watch(heldRatingRepositoryProvider).findAllWithIds(),
);

/// [medicalCertificatesProvider] with row ids, for the same reason.
final medicalCertificateRowsProvider = FutureProvider(
  (ref) => ref.watch(medicalCertificateRepositoryProvider).findAllWithIds(),
);

/// Where the pilot has lived, oldest first, with row ids for editing.
final holderAddressRowsProvider = FutureProvider(
  (ref) => ref.watch(holderAddressRepositoryProvider).findAllWithIds(),
);

/// Every saved version of the totals carried over from a paper logbook, newest
/// first. Invalidate this one after a save.
final startingTotalsHistoryProvider = FutureProvider(
  (ref) => ref.watch(startingTotalsRepositoryProvider).history(),
);

/// The starting totals in force, or null when the pilot has none.
final startingTotalsProvider = FutureProvider<StartingTotals?>(
  (ref) async => (await ref.watch(
    startingTotalsHistoryProvider.future,
  )).firstOrNull?.totals,
);
