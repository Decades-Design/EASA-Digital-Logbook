import 'dart:math';

import 'package:flutter/material.dart';

import '../../export/pilot_signature.dart';
import '../theme/app_colors.dart';
import '../widgets/neu.dart';

/// Asks the pilot to certify an export by drawing their signature. Null when
/// they back out.
class SignatureDialog extends StatefulWidget {
  const SignatureDialog({super.key, required this.covers});

  /// What is being certified, such as "Flights from 01-01-2026 to …".
  final String covers;

  @override
  State<SignatureDialog> createState() => _SignatureDialogState();
}

class _SignatureDialogState extends State<SignatureDialog> {
  List<List<Point<double>>> _strokes = [];

  /// The finger that is drawing, so that a resting palm adds nothing.
  int? _pointer;

  void _add(Offset position, Size size, {bool newStroke = false}) {
    final point = Point(
      position.dx.clamp(0.0, size.width),
      position.dy.clamp(0.0, size.height),
    );
    setState(() {
      _strokes = newStroke
          ? [
              ..._strokes,
              [point],
            ]
          : [
              ..._strokes.take(_strokes.length - 1),
              [..._strokes.last, point],
            ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Sign this export'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            // The sheet's own certification wording (AMC1 FCL.050).
            Text(
              '“I certify that the entries in this log are true.”',
              style: theme.textTheme.bodyLarge,
            ),
            Text(
              '${widget.covers}. Your signature goes on every certification '
              'line in this export.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: context.inkTiers.muted,
              ),
            ),
            SizedBox(
              height: 150,
              child: NeuWell(
                edge: true,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    return Listener(
                      key: const ValueKey('signature-pad'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (event) {
                        if (_pointer != null) return;
                        _pointer = event.pointer;
                        _add(event.localPosition, size, newStroke: true);
                      },
                      onPointerMove: (event) {
                        if (event.pointer != _pointer) return;
                        _add(event.localPosition, size);
                      },
                      onPointerUp: (event) {
                        if (event.pointer == _pointer) _pointer = null;
                      },
                      onPointerCancel: (event) {
                        if (event.pointer == _pointer) _pointer = null;
                      },
                      child: Semantics(
                        label: 'Draw your signature here',
                        child: CustomPaint(
                          size: size,
                          painter: _StrokesPainter(
                            _strokes,
                            theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _strokes.isEmpty
              ? null
              : () => setState(() {
                  _strokes = [];
                  _pointer = null;
                }),
          child: const Text('Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _strokes.isEmpty
              ? null
              : () => Navigator.of(context).pop(PilotSignature(_strokes)),
          child: const Text('Sign'),
        ),
      ],
    );
  }
}

/// [signature] as it will sit on the certification line.
class SignatureView extends StatelessWidget {
  const SignatureView(this.signature, {super.key});

  final PilotSignature signature;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Your signature',
    child: LayoutBuilder(
      builder: (context, constraints) => CustomPaint(
        size: constraints.biggest,
        painter: _StrokesPainter(
          signature.fittedTo(constraints.maxWidth, constraints.maxHeight),
          Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ),
  );
}

class _StrokesPainter extends CustomPainter {
  const _StrokesPainter(this.strokes, this.color);

  final List<List<Point<double>>> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in strokes) {
      final path = Path()..moveTo(stroke.first.x, stroke.first.y);
      // Back to the first point too, so that a single tap leaves a dot.
      for (final point in stroke) {
        path.lineTo(point.x, point.y);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_StrokesPainter old) =>
      old.strokes != strokes || old.color != color;
}
