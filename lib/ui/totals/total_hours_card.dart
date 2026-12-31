import 'dart:math';

import 'package:flutter/material.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/totals/total_over_time.dart';
import '../../domain/totals/totals_period.dart';
import '../../domain/totals/totals_summary.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';

/// Total time of flight as it grew over the period, as a graph or as the
/// figures it is drawn from (#87).
class TotalHoursCard extends StatefulWidget {
  const TotalHoursCard({super.key, required this.growth, required this.onOpen});

  final TotalOverTime growth;

  /// Opens the flights of some of its days.
  final ValueChanged<TotalsPeriod> onOpen;

  @override
  State<TotalHoursCard> createState() => _TotalHoursCardState();
}

class _TotalHoursCardState extends State<TotalHoursCard> {
  bool _asTable = false;

  /// The day pointed at, or null for the last one.
  CalendarDate? _picked;

  @override
  void didUpdateWidget(TotalHoursCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final picked = _picked;
    if (picked != null &&
        (picked < widget.growth.opening.date || picked > widget.growth.last)) {
      _picked = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final growth = widget.growth;
    final muted = context.inkTiers.muted;
    final date = _picked ?? growth.last;
    return NeuCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total hours',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (!_asTable)
                    Text.rich(
                      TextSpan(
                        text: growth.on(date).text,
                        style: AppMonoText.value(
                          Theme.of(context).colorScheme.onSurface,
                          size: 13,
                          weight: FontWeight.w600,
                        ),
                        children: [
                          TextSpan(
                            text: ' on ${context.dateFormat.format(date)}',
                            style: AppMonoText.value(muted, size: 12),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              NeuSegmented<bool>(
                value: _asTable,
                options: const {false: 'Graph', true: 'Table'},
                onChanged: (value) => setState(() => _asTable = value),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_asTable)
            _Table(growth: growth, onOpen: widget.onOpen)
          else
            _Graph(
              growth: growth,
              picked: _picked,
              onPick: (date) => setState(() => _picked = date),
            ),
        ],
      ),
    );
  }
}

class _Table extends StatelessWidget {
  const _Table({required this.growth, required this.onOpen});

  final TotalOverTime growth;
  final ValueChanged<TotalsPeriod> onOpen;

  @override
  Widget build(BuildContext context) {
    final muted = context.inkTiers.muted;
    final ink = Theme.of(context).colorScheme.onSurface;
    final format = context.dateFormat;

    Widget cells(
      List<String> texts, {
      required TextStyle style,
      TextStyle? totalStyle,
      bool chevron = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          for (final (i, text) in texts.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              flex: i == 0 ? 5 : 4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: i == 0
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: Text(
                  text,
                  style: i == texts.length - 1 ? totalStyle ?? style : style,
                ),
              ),
            ),
          ],
          SizedBox(
            width: 20,
            child: chevron
                ? Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: context.inkTiers.faint,
                  )
                : null,
          ),
        ],
      ),
    );

    final value = AppMonoText.value(muted, size: 13);
    final total = AppMonoText.value(ink, size: 13, weight: FontWeight.w600);
    final rule = Divider(height: 1, color: context.surfaces.hairline);
    final opening = growth.opening;
    return Column(
      children: [
        // Every row says for itself what its figures are.
        ExcludeSemantics(
          child: cells(const [
            'UP TO',
            'FLOWN',
            'TOTAL',
          ], style: AppMonoText.tag(muted)),
        ),
        if (opening.total.inMinutes > 0) ...[
          rule,
          Semantics(
            container: true,
            label:
                'Up to ${format.format(opening.date)}: '
                '${opening.total.text} carried over',
            excludeSemantics: true,
            child: cells(
              [format.format(opening.date), 'carried over', opening.total.text],
              style: value,
              totalStyle: total,
            ),
          ),
        ],
        for (final row in growth.rows) ...[
          rule,
          Semantics(
            container: true,
            label:
                'Up to ${format.format(row.period.to!)}: '
                '${row.flown.text} flown, ${row.total.text} in total',
            button: row.flown.inMinutes > 0,
            onTap: row.flown.inMinutes == 0 ? null : () => onOpen(row.period),
            excludeSemantics: true,
            child: InkWell(
              onTap: row.flown.inMinutes == 0 ? null : () => onOpen(row.period),
              child: cells(
                [format.format(row.period.to!), row.flown.text, row.total.text],
                style: value,
                totalStyle: total,
                chevron: row.flown.inMinutes > 0,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Graph extends StatelessWidget {
  const _Graph({
    required this.growth,
    required this.picked,
    required this.onPick,
  });

  final TotalOverTime growth;
  final CalendarDate? picked;
  final ValueChanged<CalendarDate?> onPick;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = _GraphPainter(
      growth: growth,
      picked: picked,
      line: Theme.of(context).colorScheme.primary,
      grid: context.surfaces.hairline,
      crosshair: context.inkTiers.muted,
      surface: Theme.of(context).colorScheme.surface,
      label: AppMonoText.value(context.inkTiers.muted, size: 11.5),
      scaler: scaler,
    );
    final format = context.dateFormat;
    void pick(Offset at, Size size) => onPick(painter.dateAt(at.dx, size));
    return Semantics(
      container: true,
      image: true,
      label:
          'Graph of total hours, from ${growth.opening.total.text} on '
          '${format.format(growth.opening.date)} to ${growth.total.text} on '
          '${format.format(growth.last)}. Choose Table for the figures.',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, 190 + scaler.scale(18));
          return MouseRegion(
            onHover: (event) => pick(event.localPosition, size),
            onExit: (_) => onPick(null),
            // A sideways drag still turns the page, so finding a day by
            // sliding takes a long press first.
            child: GestureDetector(
              excludeFromSemantics: true,
              onTapUp: (details) => pick(details.localPosition, size),
              onLongPressStart: (details) => pick(details.localPosition, size),
              onLongPressMoveUpdate: (details) =>
                  pick(details.localPosition, size),
              child: CustomPaint(size: size, painter: painter),
            ),
          );
        },
      ),
    );
  }
}

/// Drawn as steps, because the total only grows on days that were flown: a
/// slope across a winter off would show hours that were never logged.
class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.growth,
    required this.picked,
    required this.line,
    required this.grid,
    required this.crosshair,
    required this.surface,
    required this.label,
    required this.scaler,
  }) : _days = growth.last.differenceInDays(growth.opening.date) {
    final opening = growth.opening.total.inMinutes / 60;
    final end = growth.total.inMinutes / 60;
    // From zero, unless the hours carried over would leave no room to see the
    // rest grow. The area under the line is then left unfilled, since its
    // height would mean nothing.
    _fromZero = opening <= end / 2;
    final range = _fromZero ? end : end - opening;
    _step = _roundStep(range / 6);
    _bottom = _fromZero ? 0 : (opening / _step).floor() * _step;
    _top = max((end / _step).ceil() * _step, _bottom + _step);
  }

  final TotalOverTime growth;
  final CalendarDate? picked;
  final Color line;
  final Color grid;
  final Color crosshair;
  final Color surface;
  final TextStyle label;
  final TextScaler scaler;

  final int _days;
  late final bool _fromZero;
  late final int _step;
  late final int _bottom;
  late final int _top;

  /// The first of 1, 2, 5, 10, 20, 50... that is at least [hours].
  static int _roundStep(double hours) {
    for (var ten = 1; ; ten *= 10) {
      for (final step in [ten, 2 * ten, 5 * ten]) {
        if (step >= hours) return step;
      }
    }
  }

  TextPainter _text(String text) => TextPainter(
    text: TextSpan(text: text, style: label),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  /// Room for half a label above the top line and half the end dot beside it.
  Rect _plot(Size size) {
    final widest = _text('$_top');
    return Rect.fromLTRB(
      widest.width + 8,
      max(widest.height / 2, 6),
      size.width - 6,
      size.height - widest.height - 8,
    );
  }

  double _x(CalendarDate date, Rect plot) =>
      plot.left +
      date.differenceInDays(growth.opening.date) / _days * plot.width;

  double _y(int minutes, Rect plot) =>
      plot.bottom - (minutes / 60 - _bottom) / (_top - _bottom) * plot.height;

  CalendarDate dateAt(double x, Size size) {
    final plot = _plot(size);
    final days = ((x - plot.left) / plot.width * _days).round();
    return growth.opening.date.addDays(days.clamp(0, _days));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = _plot(size);
    final hairline = Paint()
      ..color = grid
      ..strokeWidth = 1;
    // At a large text size there is not room to name every line.
    final gap = plot.height * _step / (_top - _bottom);
    final every = (_text('0').height / gap).ceil();
    for (var hours = _bottom; hours <= _top; hours += _step) {
      final y = _y(hours * 60, plot);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), hairline);
      if ((hours - _bottom) ~/ _step % every != 0) continue;
      final text = _text('$hours');
      text.paint(
        canvas,
        Offset(plot.left - 8 - text.width, y - text.height / 2),
      );
    }
    _paintDates(canvas, plot, hairline);

    final path = Path()
      ..moveTo(plot.left, _y(growth.opening.total.inMinutes, plot));
    var y = _y(growth.opening.total.inMinutes, plot);
    for (final point in growth.points) {
      final x = _x(point.date, plot);
      path.lineTo(x, y);
      y = _y(point.total.inMinutes, plot);
      path.lineTo(x, y);
    }
    path.lineTo(plot.right, y);
    if (_fromZero) {
      canvas.drawPath(
        Path.from(path)
          ..lineTo(plot.right, plot.bottom)
          ..lineTo(plot.left, plot.bottom)
          ..close(),
        Paint()..color = line.withValues(alpha: 0.1),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final date = picked ?? growth.last;
    final x = _x(date, plot);
    if (picked != null) {
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = crosshair
          ..strokeWidth = 1,
      );
    }
    final dot = Offset(x, _y(growth.on(date).inMinutes, plot));
    canvas.drawCircle(dot, 6, Paint()..color = surface);
    canvas.drawCircle(dot, 4, Paint()..color = line);
  }

  /// As many dates as fit, at the starts of days, months or years.
  void _paintDates(Canvas canvas, Rect plot, Paint hairline) {
    for (final ticks in _dateScales()) {
      final placed = <(double, TextPainter)>[];
      var fits = true;
      for (final (date, name) in ticks) {
        final text = _text(name);
        // Kept inside the card at both ends.
        final double left = (_x(date, plot) - text.width / 2).clamp(
          0,
          max(0, plot.right + 6 - text.width),
        );
        if (placed.isNotEmpty) {
          final (before, previous) = placed.last;
          fits = left >= before + previous.width + 12;
        }
        if (!fits) break;
        placed.add((left, text));
      }
      if (!fits) continue;
      for (final (date, _) in ticks) {
        final x = _x(date, plot);
        canvas.drawLine(
          Offset(x, plot.bottom),
          Offset(x, plot.bottom + 4),
          hairline,
        );
      }
      for (final (left, text) in placed) {
        text.paint(canvas, Offset(left, plot.bottom + 8));
      }
      return;
    }
  }

  /// Ways to mark the dates, from the closest together to the furthest apart.
  Iterable<List<(CalendarDate, String)>> _dateScales() sync* {
    final first = growth.opening.date;
    final last = growth.last;
    if (_days <= 92) {
      for (final step in [1, 2, 7, 14, 28]) {
        yield [
          for (var back = _days ~/ step * step; back >= 0; back -= step)
            if (last.addDays(-back) case final date)
              (date, '${date.day} ${monthAbbreviations[date.month - 1]}'),
        ];
      }
    }
    if (_days > 45 && _days <= 366 * 3) {
      for (final step in [1, 2, 3, 6]) {
        yield [
          for (
            var date = CalendarDate(first.year, 1, 1);
            date <= last;
            date = date.addMonths(step)
          )
            if (date >= first)
              (
                date,
                date.month == 1
                    ? '${date.year}'
                    : monthAbbreviations[date.month - 1],
              ),
        ];
      }
    }
    for (final step in [1, 2, 5, 10, 20]) {
      yield [
        for (var year = first.year; year <= last.year; year++)
          if (year % step == 0 && CalendarDate(year, 1, 1) >= first)
            (CalendarDate(year, 1, 1), '$year'),
      ];
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.growth != growth ||
      old.picked != picked ||
      old.line != line ||
      old.label != label ||
      old.scaler != scaler;
}
