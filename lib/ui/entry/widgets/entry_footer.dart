import 'package:flutter/material.dart';

import '../../../domain/projection/derived_quantity.dart';
import '../../../domain/projection/licence_comparison.dart';
import '../../../domain/projection/projection_result.dart';
import '../../jurisdiction_display.dart';
import '../../site/site_page_body.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu.dart';
import 'entry_section_label.dart';
import '../../widgets/adaptive.dart';
import '../../widgets/duration_text.dart';

/// Named-quantity display order + labels per jurisdiction — presentation
/// concerns only (which of a [ProjectionResult]'s named quantities are
/// worth a pilot's attention, and what to call them), never a
/// re-derivation of what value they hold. The values themselves always
/// come from `JurisdictionProjection` via `flight_draft_mapper.dart`.
const _labelsByJurisdiction = {
  'eu.easa.part-fcl': _easaLabels,
  'us.faa.part61': _faaLabels,
};

const Map<String, String> _easaLabels = {
  'pic': 'PIC',
  'dual': 'Dual',
  'spic': 'SPIC',
  'picus': 'PICUS',
  'copilot': 'Co-pilot',
  'instructor': 'Instructor',
  // easa_instrument_time.dart's whole-block-or-nothing 'ifr' quantity —
  // the only visible effect of §6's "IFR flight plan filed" toggle, so
  // without this row the toggle looks like it does nothing.
  'ifr': 'IFR',
};

const Map<String, String> _faaLabels = {
  'actingPic': 'Acting PIC',
  'loggedPic': 'PIC',
  'dualReceived': 'Dual',
  'sic': 'SIC',
  'solo': 'Solo',
  // faa_instrument_time.dart carries §6's actual/simulated instrument
  // fields straight through — same reasoning as 'ifr' above.
  'actualInstrument': 'Actual instrument',
  'simulatedInstrument': 'Simulated instrument',
};

class _Line {
  const _Line(this.label, this.quantity);
  final String label;
  final DerivedQuantity quantity;
}

List<_Line> _nonZeroLines(ProjectionResult result) {
  final lines = <_Line>[];
  final labels = _labelsByJurisdiction[result.jurisdictionId] ?? const {};
  for (final entry in labels.entries) {
    final q = result[entry.key];
    if (q == null) continue;
    if (q.value.inMinutes == 0 && q.creditable) continue;
    lines.add(_Line(entry.value, q));
  }
  return lines;
}

String _describe(List<_Line> lines) {
  if (lines.isEmpty) return 'no time logged';
  return lines
      .map(
        (l) => l.quantity.creditable
            ? '${l.label} ${l.quantity.value.text}'
                  '${l.quantity.unsigned ? ' (unsigned)' : ''}'
            : '${l.label} ${l.quantity.value.text} (pending)',
      )
      .join(', ');
}

/// §7 + §3 of docs/entry-form.md: what this entry logs under each licence,
/// pinned above the save button. Tapping it shows the working, each line
/// traceable to the rule that produced it ([DerivedQuantity.explanation]) —
/// no "Override" affordance yet, since §8's override-with-reason mechanism
/// doesn't exist in this codebase yet; rendering a button that doesn't do
/// anything would be worse than not having one.
class EntryFooter extends StatefulWidget {
  const EntryFooter({
    super.key,
    required this.results,
    required this.onSave,
    this.saveLabel = 'Save flight',
  });

  /// One per licence, in the pilot's order. Empty until there is enough to
  /// work anything out.
  final List<ProjectionResult> results;
  final VoidCallback onSave;
  final String saveLabel;

  @override
  State<EntryFooter> createState() => _EntryFooterState();
}

class _EntryFooterState extends State<EntryFooter> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.surfaces.nav,
        border: Border(top: BorderSide(color: context.surfaces.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: _layout(context),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context) {
    final results = widget.results;
    final figures = NeuCard(
      radius: 16,
      depth: NeuDepth.small,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      onTap: results.isEmpty
          ? null
          : () => setState(() => _expanded = !_expanded),
      child: results.isEmpty
          ? const EntryHint(
              'Enter the times and crew to see what each licence '
              'logs.',
            )
          : _expanded
          // The working can be longer than the screen, and the save
          // button has to stay in reach.
          ? ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
              ),
              child: SingleChildScrollView(child: _summary(context)),
            )
          : _summary(context),
    );
    final save = NeuButton(
      label: widget.saveLabel,
      style: NeuButtonStyle.accent,
      onPressed: widget.onSave,
    );
    if (context.hasTwoPanes) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: figures),
          const SizedBox(width: 18),
          if (context.isSitePage) save else SizedBox(width: 260, child: save),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [figures, const SizedBox(height: 13), save],
    );
  }

  Widget _summary(BuildContext context) {
    final theme = Theme.of(context);
    final results = widget.results;
    final differ = results
        .skip(1)
        .any((other) => countDifferences(results.first, other) > 0);
    final line = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w700,
      height: 1.5,
    );
    return Column(
      // Beside the save button it is offered the height of the whole screen.
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final result in results) ...[
          Text(
            '${jurisdictionShortLabels[result.jurisdictionId] ?? result.jurisdictionId}: '
            '${_describe(_nonZeroLines(result))}',
            style: line,
          ),
          if (_expanded)
            for (final quantity in _nonZeroLines(result))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _WorkingRow(quantity),
              ),
        ],
        const SizedBox(height: 2),
        Text(
          '${differ ? '⇄ Licences differ. ' : ''}'
          '${_expanded ? 'Hide' : 'Show'} working',
          style: line?.copyWith(color: context.surfaces.link),
        ),
      ],
    );
  }
}

class _WorkingRow extends StatelessWidget {
  const _WorkingRow(this.line);

  final _Line line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall?.copyWith(
      color: context.inkTiers.muted,
      height: 1.4,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: line.quantity.creditable
                      ? theme.colorScheme.onSurface
                      : context.surfaces.warn,
                ),
              ),
              Text(line.quantity.explanation, style: small),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          line.quantity.value.text,
          style: AppMonoText.value(
            theme.colorScheme.onSurface,
            size: 13,
            weight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
