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
  const times = [RequiredFact.offBlocks, RequiredFact.onBlocks];
  final either = orTotal && times.every(missing.contains);
  final labels = [
    for (final fact in missing)
      if (either && fact == RequiredFact.offBlocks)
        'times, or the total time'
      else if (!either || fact != RequiredFact.onBlocks)
        requiredFactLabel(fact),
  ];
  return 'Missing: ${labels.join(', ')}';
}
