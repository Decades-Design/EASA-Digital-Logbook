import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pilot_record/licence_order.dart';
import '../../domain/primitives/default_primitives.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import '../preferences/app_preferences.dart';
import 'aerodrome_providers.dart';
import 'jurisdiction_providers.dart';
import 'pilot_profile_providers.dart';

/// The jurisdictions the pilot holds a licence under, in the pilot's own order.
final heldJurisdictionIdsProvider = FutureProvider<List<String>>((ref) async {
  final heldRatings = await ref.watch(heldRatingsProvider.future);
  final profile = await ref.watch(pilotProfileProvider.future);
  return orderLicences(
    [for (final rating in heldRatings) rating.jurisdictionId],
    primaryJurisdictionId: profile?.primaryJurisdictionId,
    savedOrder: ref.watch(licenceOrderProvider),
  );
});

/// One [JurisdictionProjection] per jurisdiction the pilot holds a licence
/// under (distinct `HeldRating.jurisdictionId` values — see
/// `pilot_profile_providers.dart`'s note on why that's the source of truth
/// rather than a separate stored list), keyed by jurisdiction id so a
/// screen's jurisdiction dropdown is a cheap lookup rather than a reload —
/// the same shape every screen's own former `_load()` built by hand.
///
/// Iterates in the pilot's own licence order, so every screen that lists one
/// licence after another agrees.
final jurisdictionProjectionsProvider =
    FutureProvider<Map<String, JurisdictionProjection>>((ref) async {
      final registry = await ref.watch(jurisdictionRegistryProvider.future);
      final aerodromes = await ref.watch(aerodromeDirectoryProvider.future);
      final jurisdictionIds = await ref.watch(
        heldJurisdictionIdsProvider.future,
      );
      return {
        for (final jurisdictionId in jurisdictionIds)
          jurisdictionId: JurisdictionProjection(
            registry: registry,
            primitives: defaultPrimitives,
            aerodromes: aerodromes,
            jurisdictionId: jurisdictionId,
          ),
      };
    });
