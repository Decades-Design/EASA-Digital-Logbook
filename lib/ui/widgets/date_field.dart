import 'package:flutter/material.dart';

import '../../domain/model/calendar_date.dart';
import 'date_format.dart';
import 'neu_field.dart';

/// A calendar date typed in the pilot's date format, or picked from a calendar.
///
/// While the text is not a whole date, [onChanged] gets null rather than the
/// last one that was, so an unfinished correction is never saved as the date
/// it was replacing.
class DateField extends StatefulWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.error,
    this.latest,
    this.onUnfinished,
  });

  final String label;
  final CalendarDate? value;
  final ValueChanged<CalendarDate?> onChanged;
  final String? error;

  /// Today, for something that has already happened: [localToday] for a date
  /// read off a document, [utcToday] for a flight. A later date is explained
  /// here but still handed to [onChanged], so whoever saves it checks too.
  final CalendarDate? latest;

  /// Told whether the box holds text that is not a date, for an optional date:
  /// [onChanged] gives null for that and for an empty box alike, and only the
  /// second may be saved.
  final ValueChanged<bool>? onUnfinished;

  @override
  State<DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<DateField>
    with AutomaticKeepAliveClientMixin {
  final _controller = TextEditingController();

  bool get _unfinished =>
      _controller.text.trim().isNotEmpty &&
      context.dateFormat.parse(_controller.text) == null;

  /// Scrolled out of a long form, the field would otherwise forget text that
  /// its parent never got as a date.
  @override
  bool get wantKeepAlive => _unfinished;

  void _changed(CalendarDate? date) {
    updateKeepAlive();
    widget.onUnfinished?.call(_unfinished);
    widget.onChanged(date);
  }

  /// Here rather than in `initState`, which cannot read the date format.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _showValue();
  }

  /// A form that fills itself in after opening, such as a repeated flight.
  @override
  void didUpdateWidget(DateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != context.dateFormat.parse(_controller.text)) {
      _showValue();
    }
  }

  /// Leaves the text alone when there is no value: it is being typed.
  void _showValue() {
    final value = widget.value;
    if (value != null) _controller.text = context.dateFormat.format(value);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final latest = widget.latest;
    final initial = widget.value ?? latest ?? localToday();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(1900),
      lastDate: latest == null
          ? DateTime(2100)
          : DateTime(latest.year, latest.month, latest.day),
      pastOnly: latest != null,
    );
    if (picked == null || !mounted) return;
    final date = CalendarDate(picked.year, picked.month, picked.day);
    _controller.text = context.dateFormat.format(date);
    _changed(date);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final format = context.dateFormat;
    final typed = format.parse(_controller.text);
    final latest = widget.latest;
    final error = typed == null && _controller.text.trim().length >= 10
        ? 'Not a valid date'
        : latest != null && typed != null && typed > latest
        ? futureDateMessage
        : widget.error;
    return NeuTextField(
      label: widget.label,
      controller: _controller,
      hint: format.pattern,
      mono: true,
      keyboardType: TextInputType.datetime,
      inputFormatters: [DateTextFormatter(format)],
      onChanged: (text) => _changed(format.parse(text)),
      trailing: NeuFieldAction(
        icon: Icons.calendar_today,
        tooltip: 'Pick a date',
        onPressed: _pick,
      ),
      below: error == null
          ? null
          : Text(
              error,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
    );
  }
}
