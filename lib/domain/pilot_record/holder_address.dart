import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/calendar_date.dart';

part 'holder_address.freezed.dart';

/// Somewhere the logbook holder has lived, for the address page of a printed
/// logbook (`docs/amc1-fcl050-layout.md` §1).
///
/// Entirely optional: a pilot may prefer to write addresses in by hand, and
/// either date may be left out the same way. [to] is null both for the current
/// address and for one whose end is not known, so nothing prints for it.
@freezed
abstract class HolderAddress with _$HolderAddress {
  const factory HolderAddress({
    /// As typed, with its line breaks.
    required String address,
    CalendarDate? from,
    CalendarDate? to,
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

  /// Oldest first, which is the order the printed page fills in. One with no
  /// dates comes first, as the original address does.
  static int compare(HolderAddress a, HolderAddress b) {
    final (first, second) = (a.from ?? a.to, b.from ?? b.to);
    if (first == null || second == null) {
      return (first == null ? 0 : 1) - (second == null ? 0 : 1);
    }
    return first.compareTo(second);
  }
}
