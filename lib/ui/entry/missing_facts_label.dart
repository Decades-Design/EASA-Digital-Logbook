import '../../domain/model/incomplete_flight.dart';

String requiredFactLabel(RequiredFact fact) => switch (fact) {
  RequiredFact.aircraft => 'aircraft',
  RequiredFact.date => 'date',
  RequiredFact.route => 'departure and destination',
  RequiredFact.offBlocks => 'off blocks',
  RequiredFact.onBlocks => 'on blocks',
  RequiredFact.crew => 'crew',
};

String missingFactsLabel(List<RequiredFact> missing) => missing.isEmpty
    ? 'Nothing missing: open it to check and save'
    : 'Missing: ${missing.map(requiredFactLabel).join(', ')}';
