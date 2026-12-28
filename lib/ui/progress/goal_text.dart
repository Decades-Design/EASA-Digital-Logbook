import '../../domain/experience/experience_progress.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../../domain/totals/totals_summary.dart';

/// "144:00 / 200:00", or null for a requirement that is not a number.
String? amountText(Amount amount) => switch (amount) {
  TimeAmount(:final total, :final target) => '${total.text} / ${target.text}',
  CountAmount(:final total, :final target) => '$total / $target',
  SingleFlightAmount() || EitherAmount() => null,
};

/// What is still missing, or null once it is met.
String? shortfall(RequirementProgress progress, AppDateFormat format) {
  final amount = progress.amount;
  if (amount.met) return null;
  return switch (amount) {
    TimeAmount(:final missing) => '${missing.text} to go',
    CountAmount(:final missing) => '$missing to go',
    SingleFlightAmount(flight: null) => 'Not flown yet',
    SingleFlightAmount(:final flight?, :final problems) =>
      'Closest so far, on ${format.format(flightDate(flight))}: '
          '${problems.join(', ')}',
    EitherAmount() => 'None of these is met yet',
  };
}

/// Hours or stops that were flown but do not count yet.
String? pendingText(Amount amount) {
  final pending = switch (amount) {
    TimeAmount(:final pending) => pending.inMinutes == 0 ? null : pending.text,
    CountAmount(:final pending) => pending == 0 ? null : '$pending',
    _ => null,
  };
  return pending == null
      ? null
      : '$pending more ${amount is TimeAmount ? 'is' : 'are'} in the logbook '
            'but not counted';
}

/// How much of what counts has no instructor's signature.
String? unsignedText(Amount amount) => switch (amount) {
  TimeAmount(:final unsigned) when unsigned.inMinutes > 0 =>
    'Unsigned: ${unsigned.text} of this',
  CountAmount(:final unsigned) when unsigned > 0 =>
    'Unsigned: $unsigned of these',
  SingleFlightAmount(unsigned: true) => 'Unsigned flight',
  _ => null,
};

String cappedTitle(CappedTime part) => part.title ?? 'Simulator time';

/// Why less counts than was logged.
String cappedDetail(CappedTime part) => [
  '${part.logged.text} in the logbook',
  if (part.logged > part.credited) 'at most ${part.limit.text} counts',
  if (part.pending.inMinutes > 0)
    '${part.pending.text} not counted, because a signature or a detail is '
        'missing',
].join(', ');

/// What the pilot has to know about how a requirement was counted.
String assumptionText(Assumption assumption) => switch (assumption) {
  Assumption.startingAircraft =>
    'Your starting totals do not say what you flew, so all of the hours you '
        'carried over count as time in the right aircraft.',
  Assumption.startingExceptions =>
    'PICUS and SPIC do not count as PIC here. Take off any that is in the PIC '
        'time you carried over.',
  Assumption.startingMissing =>
    'Lines marked "app only" leave out flights that are only in your old '
        'logbook, because your starting totals have no figure for them.',
  Assumption.overlap =>
    'Where only part of a flight was at night or by instruments, the app counts '
        'the part that certainly meets both conditions.',
};

/// The assumptions behind any part of [goal], each once.
Set<Assumption> assumptionsOf(GoalProgress goal) {
  Iterable<RequirementProgress> walk(RequirementProgress r) => [
    r,
    ...r.ofWhich.expand(walk),
    if (r.amount case EitherAmount(:final options)) ...options.expand(walk),
  ];
  return {for (final r in goal.requirements.expand(walk)) ...r.assumptions};
}
