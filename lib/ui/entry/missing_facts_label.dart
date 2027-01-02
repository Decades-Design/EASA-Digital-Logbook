import '../../domain/model/incomplete_flight.dart';

String requiredFactLabel(RequiredFact fact) => switch (fact) {
  RequiredFact.aircraft => 'aircraft',
  RequiredFact.date => 'date',
  RequiredFact.route => 'departure and destination',
  RequiredFact.offBlocks => 'off blocks',
  RequiredFact.onBlocks => 'on blocks',
  RequiredFact.crew => 'crew',
};

/// [orTotal] is whether a total would do in place of the block times.
String missingFactsLabel(List<RequiredFact> missing, {bool orTotal = false}) {
  if (missing.isEmpty) return 'Nothing missing: open it to check and save';
  final noTimes =
      orTotal &&
      missing.contains(RequiredFact.offBlocks) &&
      missing.contains(RequiredFact.onBlocks);
  return 'Missing: ${[for (final fact in missing)
    if (!noTimes || fact != RequiredFact.onBlocks) noTimes && fact == RequiredFact.offBlocks ? 'times, or the total time' : requiredFactLabel(fact)].join(', ')}';
}
