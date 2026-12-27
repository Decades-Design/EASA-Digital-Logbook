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
/// The block figure is itself editable: typing a value that differs from
/// the computed one is an override (docs/entry-form.md §2 — "store the
/// override alongside the raw times; never silently rewrite the times to
/// match"). The override is display-only for now: it never rewrites
/// [offBlocks]/[onBlocks], and — since `Flight` has nowhere to persist a
/// block-time override yet — it isn't fed into the draft `Flight` used for
/// the derivation strip either. That's `flight_draft_mapper.dart`'s
/// [DraftFlightInputs] deliberately not taking one.
class TimesSection extends StatefulWidget {
  const TimesSection({
    super.key,
    required this.offBlocks,
    required this.onBlocks,
    required this.onTapOffBlocks,
    required this.onTapOnBlocks,
    required this.blockTime,
    required this.blockOverrideText,
    required this.onBlockOverrideChanged,
    required this.startLabel,
    required this.endLabel,
    required this.takeoff,
    required this.landing,
    required this.onTapTakeoff,
    required this.onTapLanding,
    this.ownPower,
    this.ownPowerOutsideBlocks = false,
    this.onTapOwnPower,
  });

  final TimeOfDay? offBlocks;
  final TimeOfDay? onBlocks;
  final VoidCallback onTapOffBlocks;
  final VoidCallback onTapOnBlocks;
  final Duration? blockTime;

  /// The pilot's raw override text, or `null`/empty when not overridden.
  final String? blockOverrideText;
  final ValueChanged<String> onBlockOverrideChanged;

  /// "Off blocks"/"On blocks" for an aeroplane, "Rotors start"/"Rotors
  /// stop" for a helicopter — read from the resolved aircraft's category.
  final String startLabel;
  final String endLabel;

  final TimeOfDay? takeoff;
  final TimeOfDay? landing;
  final VoidCallback onTapTakeoff;
  final VoidCallback onTapLanding;

  /// First movement under own power, after a pushback or tow. FAA flight time
  /// starts there (`§1.1`). Not shown without [onTapOwnPower].
  final TimeOfDay? ownPower;
  final bool ownPowerOutsideBlocks;
  final VoidCallback? onTapOwnPower;

  @override
  State<TimesSection> createState() => _TimesSectionState();
}

class _TimesSectionState extends State<TimesSection> {
  late final TextEditingController _blockController;

  String get _computedText =>
      widget.blockTime != null ? formatHoursMinutes(widget.blockTime!) : '—:—';

  @override
  void initState() {
    super.initState();
    _blockController = TextEditingController(
      text: widget.blockOverrideText?.isNotEmpty == true
          ? widget.blockOverrideText
          : _computedText,
    );
  }

  @override
  void didUpdateWidget(TimesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final overridden = widget.blockOverrideText?.isNotEmpty == true;
    final shown = overridden ? widget.blockOverrideText! : _computedText;
    if (_blockController.text != shown && !overridden) {
      _blockController.text = shown;
    }
  }

  @override
  void dispose() {
    _blockController.dispose();
    super.dispose();
  }

  /// Shown only, like the block figure: the two times are what is stored.
  String? get _airTimeText {
    final (takeoff, landing) = (widget.takeoff, widget.landing);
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
    final overridden =
        widget.blockOverrideText?.isNotEmpty == true &&
        widget.blockOverrideText != _computedText;
    TextStyle figure(Color color) =>
        AppMonoText.value(color, size: 14.5, weight: FontWeight.w600);

    Widget time(
      String label,
      TimeOfDay? value,
      VoidCallback onTap, {
      Widget? below,
    }) => NeuField(
      label: label,
      onTap: onTap,
      below: below,
      child: Text(
        value == null ? '--:--' : '${_formatTimeOfDay(value)}Z',
        style: figure(value == null ? muted : ink),
      ),
    );

    return EntryGrid(
      columns: 3,
      children: [
        time(widget.startLabel, widget.offBlocks, widget.onTapOffBlocks),
        time(widget.endLabel, widget.onBlocks, widget.onTapOnBlocks),
        NeuTextField(
          label: 'Block',
          controller: _blockController,
          mono: true,
          onChanged: widget.onBlockOverrideChanged,
          below: Text(
            overridden ? 'was $_computedText' : 'computed',
            style: theme.textTheme.labelSmall?.copyWith(
              color: overridden
                  ? context.semanticColors.currencyWarning
                  : muted,
            ),
          ),
        ),
        time('Take-off', widget.takeoff, widget.onTapTakeoff),
        time('Landing', widget.landing, widget.onTapLanding),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Air time',
              style: theme.textTheme.labelMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 46,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _airTimeText ?? '—:—',
                  style: figure(_airTimeText == null ? muted : ink),
                ),
              ),
            ),
          ],
        ),
        if (widget.onTapOwnPower case final onTap?)
          time(
            'Own power',
            widget.ownPower,
            onTap,
            below: widget.ownPowerOutsideBlocks
                ? Text(
                    'not within the block times',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: context.semanticColors.currencyWarning,
                    ),
                  )
                : null,
          ),
      ],
    );
  }
}

String _formatTimeOfDay(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
