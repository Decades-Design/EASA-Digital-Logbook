import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu_field.dart';
import 'entry_section_label.dart';
import '../../widgets/duration_text.dart';

/// §2 of docs/entry-form.md, the lower half of the "Route and time" card. Block time (off blocks → on blocks) is the
/// legal figure under both EASA and FAA — this is not an "air time first"
/// mode dressed up, it's the one time figure every jurisdiction agrees on.
///
/// Entry is Zulu, not local — CLAUDE.md rule 3 ("all stored times are
/// UTC... never persist a naive DateTime") applies just as much to what the
/// pilot types as to what ends up in `Flight`, so there is no separate
/// "local entry, UTC echo" mode to get out of sync with each other. A local
/// reference under each field, computed from the departure/destination
/// ICAO's timezone, was scoped for this pass but deferred: it needs either
/// a bundled lat/lon→IANA-timezone dataset (the one Dart package found for
/// this is a ~150MB geo-boundary database, impractical for a mobile app and
/// a per-keystroke field) or a smaller airport-keyed dataset like
/// OpenFlights' `airports.dat`, neither of which is in this repo yet. Land
/// that as its own pass rather than half-wiring it here.
///
/// The block figure is worked out from the two times, which are what `Flight`
/// stores. Only a flight without them has a total of its own, see [totalField].
class TimesSection extends StatelessWidget {
  const TimesSection({
    super.key,
    required this.offBlocks,
    required this.onBlocks,
    required this.onTapOffBlocks,
    required this.onTapOnBlocks,
    required this.blockTime,
    required this.startLabel,
    required this.endLabel,
    required this.takeoff,
    required this.landing,
    required this.onTapTakeoff,
    required this.onTapLanding,
    required this.onClearTakeoff,
    required this.onClearLanding,
    required this.onClearOwnPower,
    this.onClearOffBlocks,
    this.onClearOnBlocks,
    this.totalField,
    this.ownPower,
    this.ownPowerOutsideBlocks = false,
    this.onTapOwnPower,
  });

  final TimeOfDay? offBlocks;
  final TimeOfDay? onBlocks;
  final VoidCallback onTapOffBlocks;
  final VoidCallback onTapOnBlocks;
  final Duration? blockTime;

  /// "Off blocks"/"On blocks" for an aeroplane, "Rotors start"/"Rotors
  /// stop" for a helicopter — read from the resolved aircraft's category.
  final String startLabel;
  final String endLabel;

  final TimeOfDay? takeoff;
  final TimeOfDay? landing;
  final VoidCallback onTapTakeoff;
  final VoidCallback onTapLanding;

  /// Only a time that is not required can be taken out again. The block times
  /// are not where a total will do.
  final VoidCallback? onClearOffBlocks;
  final VoidCallback? onClearOnBlocks;

  /// Takes the place of the block figure where a total will do and neither
  /// block time is given.
  final Widget? totalField;
  final VoidCallback onClearTakeoff;
  final VoidCallback onClearLanding;
  final VoidCallback onClearOwnPower;

  /// First movement under own power, after a pushback or tow. FAA flight time
  /// starts there (`§1.1`). Not shown without [onTapOwnPower].
  final TimeOfDay? ownPower;
  final bool ownPowerOutsideBlocks;
  final VoidCallback? onTapOwnPower;

  /// Shown only, like the block figure: the two times are what is stored.
  String? get _airTimeText {
    final (takeoff, landing) = (this.takeoff, this.landing);
    if (takeoff == null || landing == null) return null;
    var minutes =
        landing.hour * 60 + landing.minute - takeoff.hour * 60 - takeoff.minute;
    if (minutes < 0) minutes += 24 * 60; // past midnight
    return formatHoursMinutes(Duration(minutes: minutes));
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.inkTiers.muted;
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    TextStyle figure(Color color) =>
        AppMonoText.value(color, size: 14.5, weight: FontWeight.w600);

    Widget time(
      String label,
      TimeOfDay? value,
      VoidCallback onTap, {
      VoidCallback? onClear,
      String? warning,
    }) => NeuField(
      label: label,
      onTap: onTap,
      below: value == null || onClear == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (warning != null)
                  Text(
                    warning,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: context.semanticColors.currencyWarning,
                    ),
                  ),
                TextButton(
                  onPressed: onClear,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: theme.textTheme.labelMedium,
                  ),
                  child: Text(
                    'Clear',
                    semanticsLabel: 'Clear ${label.toLowerCase()}',
                  ),
                ),
              ],
            ),
      child: Text(
        value == null ? '--:--' : '${_formatTimeOfDay(value)}Z',
        style: figure(value == null ? muted : ink),
      ),
    );

    Widget workedOut(String label, String? value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
        const SizedBox(height: 6),
        SizedBox(
          height: 46,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              value ?? '—:—',
              style: figure(value == null ? muted : ink),
            ),
          ),
        ),
      ],
    );

    return EntryGrid(
      columns: 3,
      children: [
        time(startLabel, offBlocks, onTapOffBlocks, onClear: onClearOffBlocks),
        time(endLabel, onBlocks, onTapOnBlocks, onClear: onClearOnBlocks),
        totalField ??
            workedOut(
              'Block',
              blockTime == null ? null : formatHoursMinutes(blockTime!),
            ),
        time('Take-off', takeoff, onTapTakeoff, onClear: onClearTakeoff),
        time('Landing', landing, onTapLanding, onClear: onClearLanding),
        workedOut('Air time', _airTimeText),
        if (onTapOwnPower case final onTap?)
          time(
            'Own power',
            ownPower,
            onTap,
            onClear: onClearOwnPower,
            warning: ownPowerOutsideBlocks
                ? 'not within the block times'
                : null,
          ),
      ],
    );
  }
}

String _formatTimeOfDay(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
