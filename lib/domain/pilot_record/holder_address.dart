import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/calendar_date.dart';

part 'holder_address.freezed.dart';

/// Somewhere the logbook holder has lived, for the address page of a printed
/// logbook (`docs/amc1-fcl050-layout.md` §1).
///
/// Entirely optional: a pilot may prefer to write addresses in by hand. There
/// is no end date, because each address ends on the day the next one starts
/// ([untilDates]).
@freezed
abstract class HolderAddress with _$HolderAddress {
  const factory HolderAddress({
    /// As typed, with its line breaks.
    required String address,

    /// Null only for the original address, when the pilot leaves its start out.
    CalendarDate? from,
  }) = _HolderAddress;

  const HolderAddress._();

  /// The rules each address block has on the printed page.
  static const maxLines = 3;

  /// [address] as at most [maxLines] printed lines. Any beyond that join the
  /// last one, so that nothing typed goes missing.
  List<String> get lines {
    final all = [
      for (final line in address.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (all.length <= maxLines) return all;
    return [...all.take(maxLines - 1), all.skip(maxLines - 1).join(', ')];
  }

  /// When each of [addresses], oldest first, stopped being the pilot's: the day
  /// the next one started. Null for the last, which is current.
  static List<CalendarDate?> untilDates(List<HolderAddress> addresses) => [
    for (final next in addresses.skip(1)) next.from,
    if (addresses.isNotEmpty) null,
  ];

  /// Oldest first, which is the order the printed page fills in. One with no
  /// date comes first, as the original address does.
  static int compare(HolderAddress a, HolderAddress b) {
    final (first, second) = (a.from, b.from);
    if (first == null || second == null) {
      return (first == null ? 0 : 1) - (second == null ? 0 : 1);
    }
    return first.compareTo(second);
  }
}
