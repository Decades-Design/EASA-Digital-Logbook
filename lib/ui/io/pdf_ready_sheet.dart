import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../feedback/last_error.dart';
import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import 'pdf_output.dart';
import '../widgets/app_sheet.dart';

/// Offers to save, share or print a finished PDF, as many times as the pilot
/// likes. Returns whether any of them was done.
///
/// [seal] commits the flights in the PDF to the record (CLAUDE.md rule 4), and
/// is null for a preview. It runs once, on the first of the three. Saving seals
/// after the file is written, so that cancelling the save dialog changes
/// nothing. Sharing and printing seal first: Android never says whether a
/// shared file was sent, and a logbook must not go out with its flights still
/// open to unrecorded changes.
Future<bool> showPdfReadySheet(
  BuildContext context, {
  required String fileName,
  required Uint8List bytes,
  Future<void> Function()? seal,
}) async {
  var used = false;
  await showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    // Dragging it shut would skip the PopScope that holds it open while it is
    // sealing.
    enableDrag: false,
    builder: (_) => _PdfReadySheet(
      fileName: fileName,
      bytes: bytes,
      seal: seal,
      onUsed: () => used = true,
    ),
  );
  return used;
}

class _PdfReadySheet extends ConsumerStatefulWidget {
  const _PdfReadySheet({
    required this.fileName,
    required this.bytes,
    required this.seal,
    required this.onUsed,
  });

  final String fileName;
  final Uint8List bytes;
  final Future<void> Function()? seal;
  final VoidCallback onUsed;

  @override
  ConsumerState<_PdfReadySheet> createState() => _PdfReadySheetState();
}

class _PdfReadySheetState extends ConsumerState<_PdfReadySheet> {
  bool _busy = false;
  bool _sealed = false;
  bool _failed = false;
  String? _message;
  final _shareButton = GlobalKey();

  Future<void> _share(String fileName, Uint8List bytes) {
    final button = _shareButton.currentContext?.findRenderObject();
    return ref
        .read(pdfOutputProvider)
        .share(
          fileName,
          bytes,
          from: button is RenderBox
              ? button.localToGlobal(Offset.zero) & button.size
              : null,
        );
  }

  Future<void> _seal() async {
    final seal = widget.seal;
    if (seal == null || _sealed) return;
    await seal();
    _sealed = true;
  }

  void _show(String message, {bool failed = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _failed = failed;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(() async {
    try {
      if (!await ref
          .read(pdfOutputProvider)
          .save(widget.fileName, widget.bytes)) {
        return;
      }
    } catch (error, stack) {
      reportFailure('saving the PDF', error, stack);
      return _show('The PDF could not be saved.', failed: true);
    }
    try {
      await _seal();
    } catch (error, stack) {
      reportFailure('sealing', error, stack);
      return _show(
        'Your flights could not be sealed, so the PDF you just saved is not '
        'a finished export. Delete it and try again.',
        failed: true,
      );
    }
    widget.onUsed();
    _show('Saved.');
  });

  /// [open] is not waited for: printing completes only when the printer does.
  Future<void> _send(
    Future<void> Function(String, Uint8List) open, {
    required String failure,
  }) => _run(() async {
    try {
      await _seal();
    } catch (error, stack) {
      reportFailure('sealing', error, stack);
      return _show(
        'Your flights could not be sealed, so nothing was sent.',
        failed: true,
      );
    }
    widget.onUsed();
    unawaited(
      open(widget.fileName, widget.bytes).catchError((
        Object error,
        StackTrace stack,
      ) {
        reportFailure('opening the PDF', error, stack);
        _show(failure, failed: true);
      }),
    );
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: context.inkTiers.muted,
    );
    final output = ref.read(pdfOutputProvider);
    final message = _message;
    VoidCallback? unlessBusy(VoidCallback action) => _busy ? null : action;

    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.seal == null
                    ? 'Your preview is ready'
                    : 'Your logbook PDF is ready',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(switch (widget.seal) {
                null => 'It is marked as a draft, and nothing is sealed.',
                _ when _sealed =>
                  'The flights in it are sealed. You can still '
                      '${kIsWeb ? 'save' : 'save, share'} or print this same '
                      'PDF.',
                _ when kIsWeb =>
                  'Saving or printing it seals the flights in it, even if you '
                      'then cancel the download or close the print window. '
                      'Closing this now seals nothing.',
                _ =>
                  'Saving, sharing or printing it seals the flights in it, '
                      'even if you then close the share or print window. '
                      'Closing this now seals nothing.',
              }, style: muted),
              const SizedBox(height: 8),
              Text(widget.fileName, style: theme.textTheme.bodySmall),
              if (message != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: _failed
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              NeuButton(label: 'Save to a file', onPressed: unlessBusy(_save)),
              const SizedBox(height: 12),
              // A browser would only download it, as saving does.
              if (!kIsWeb) ...[
                NeuButton(
                  key: _shareButton,
                  label: 'Share',
                  onPressed: unlessBusy(
                    () => _send(
                      _share,
                      failure: 'The share window could not be opened.',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              NeuButton(
                label: 'Print',
                onPressed: unlessBusy(
                  () => _send(
                    output.print,
                    failure: 'The PDF could not be printed.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              NeuButton(
                label: _sealed ? 'Done' : 'Close',
                style: _sealed ? NeuButtonStyle.accent : NeuButtonStyle.soft,
                onPressed: unlessBusy(() => Navigator.of(context).pop()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
