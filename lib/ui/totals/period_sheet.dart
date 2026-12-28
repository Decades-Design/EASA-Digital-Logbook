import 'package:flutter/material.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/totals/totals_period.dart';
import '../theme/app_colors.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import '../widgets/app_sheet.dart';

/// Asks for the first and last day to total. Null if closed without choosing.
Future<TotalsPeriod?> showPeriodSheet(
  BuildContext context, {
  required TotalsPeriod initial,
}) => showAppSheet<TotalsPeriod>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _PeriodSheet(initial: initial),
);

class _PeriodSheet extends StatefulWidget {
  const _PeriodSheet({required this.initial});

  final TotalsPeriod initial;

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late CalendarDate? _from = widget.initial.from;
  late CalendarDate? _to = widget.initial.to;
  bool _fromUnfinished = false;
  bool _toUnfinished = false;

  /// Problems are only pointed out once the pilot tries to use the dates.
  bool _tried = false;

  String? get _fromError => _fromUnfinished ? 'Not a valid date' : null;

  String? get _toError {
    if (_toUnfinished) return 'Not a valid date';
    if ((_from, _to) case (final from?, final to?) when to < from) {
      return 'This is before the first day';
    }
    return null;
  }

  void _show() {
    final today = utcToday();
    final future =
        (_from != null && _from! > today) || (_to != null && _to! > today);
    if (_fromError != null || _toError != null || future) {
      setState(() => _tried = true);
      return;
    }
    Navigator.of(context).pop(TotalsPeriod(from: _from, to: _to));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Choose dates', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              'Both days are included. Leave one blank for no limit on that '
              'side.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: context.inkTiers.muted,
              ),
            ),
            const SizedBox(height: 16),
            DateField(
              label: 'First day',
              value: _from,
              latest: utcToday(),
              error: _tried ? _fromError : null,
              onUnfinished: (unfinished) => _fromUnfinished = unfinished,
              onChanged: (date) => setState(() => _from = date),
            ),
            const SizedBox(height: 14),
            DateField(
              label: 'Last day',
              value: _to,
              latest: utcToday(),
              error: _tried ? _toError : null,
              onUnfinished: (unfinished) => _toUnfinished = unfinished,
              onChanged: (date) => setState(() => _to = date),
            ),
            const SizedBox(height: 20),
            NeuButton(
              label: 'Show totals',
              style: NeuButtonStyle.accent,
              onPressed: _show,
            ),
          ],
        ),
      ),
    );
  }
}
