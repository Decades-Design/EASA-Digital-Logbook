import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/primitives/default_primitives.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import 'aerodrome_providers.dart';
import 'jurisdiction_providers.dart';
import 'pilot_profile_providers.dart';

/// The jurisdictions the pilot holds a licence under, in the pilot's own order.
final heldJurisdictionIdsProvider = FutureProvider<List<String>>((ref) async {
  final licences = await ref.watch(licencesProvider.future);
  return [for (final licence in licences) licence.jurisdictionId];
});

/// One [JurisdictionProjection] per jurisdiction the pilot holds a licence
/// under, keyed by jurisdiction id so a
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
