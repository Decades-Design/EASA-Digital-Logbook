import 'package:flutter/material.dart';

import '../../io/import_formats.dart';
import '../theme/app_colors.dart';
import 'csv_file_picker.dart';
import 'import_preview_screen.dart';

/// The step list for an export that comes as two files. Each file has its own
/// numbered step, can be chosen or replaced on its own, and is checked as soon
/// as it is picked. Two file dialogs opening back to back gave no clue which
/// file each one wanted.
///
/// Either step can be done first, since nothing is parsed into flights until
/// both files are in; the filled button marks the suggested next one.
class TwoFileImportScreen extends StatefulWidget {
  const TwoFileImportScreen({
    super.key,
    required this.format,
    this.pickCsv = pickCsvFile,
  });

  final TwoFileImportFormat format;

  /// Replaceable so tests can hand over a file without a platform dialog.
  final CsvFilePicker pickCsv;

  @override
  State<TwoFileImportScreen> createState() => _TwoFileImportScreenState();
}

class _ChosenFile {
  const _ChosenFile({required this.csv, required this.rowCount});

  final PickedCsv csv;
  final int rowCount;
}

class _TwoFileImportScreenState extends State<TwoFileImportScreen> {
  late final List<ImportFileStep> _steps = [
    widget.format.first,
    widget.format.second,
  ];
  final List<_ChosenFile?> _chosen = [null, null];
  final List<String?> _errors = [null, null];
  bool _busy = false;

  bool get _ready => _chosen.every((file) => file != null);

  Future<void> _choose(int index) async {
    setState(() => _busy = true);
    try {
      final csv = await widget.pickCsv(dialogTitle: _steps[index].dialogTitle);
      if (csv == null || !mounted) return; // cancelled: keep what was there.
      _ChosenFile? chosen;
      String? error;
      try {
        chosen = _ChosenFile(
          csv: csv,
          rowCount: _steps[index].countRows(csv.content),
        );
      } on FormatException catch (e) {
        error = _belongsToOtherStep(index, csv.content)
            ? 'This is the file for step ${2 - index}. '
                  'Choose the ${_steps[index].title.toLowerCase()} here.'
            : e.message;
      }
      setState(() {
        _chosen[index] = chosen;
        _errors[index] = error;
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _chosen[index] = null;
        _errors[index] = e.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _belongsToOtherStep(int index, String content) {
    try {
      _steps[1 - index].countRows(content);
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<void> _preview() async {
    final result = widget.format.parse(
      _chosen[0]!.csv.content,
      _chosen[1]!.csv.content,
    );
    final imported = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ImportPreviewScreen(
          parseResult: result,
          sourceLabel: widget.format.label,
        ),
      ),
    );
    // Once imported, these files are finished with; leaving them loaded would
    // invite importing them a second time.
    if (imported == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final nextStep = _chosen.indexOf(null);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Import from ${widget.format.label}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  Text(
                    widget.format.instructions,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  for (var i = 0; i < _steps.length; i++) ...[
                    _StepCard(
                      number: i + 1,
                      step: _steps[i],
                      chosen: _chosen[i],
                      error: _errors[i],
                      isNext: i == nextStep,
                      onChoose: _busy ? null : () => _choose(i),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _ready && !_busy ? _preview : null,
                  child: Text(
                    _ready ? 'Preview flights' : 'Choose both files to preview',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.number,
    required this.step,
    required this.chosen,
    required this.error,
    required this.isNext,
    required this.onChoose,
  });

  final int number;
  final ImportFileStep step;
  final _ChosenFile? chosen;
  final String? error;
  final bool isNext;
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final ink = context.inkTiers;
    final chosen = this.chosen;
    final error = this.error;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isNext ? colorScheme.primary : colorScheme.outlineVariant,
          width: isNext ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                chosen != null
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                size: 24,
                color: chosen != null || isNext
                    ? colorScheme.primary
                    : ink.faint,
                semanticLabel: chosen != null ? 'Done' : 'Not done',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Step $number: ${step.title}',
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            chosen == null
                ? step.description
                : '${chosen.csv.name}\n'
                      '${chosen.rowCount} ${step.rowNoun} found',
            style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: isNext
                ? FilledButton(
                    onPressed: onChoose,
                    child: Text(step.chooseLabel),
                  )
                : OutlinedButton(
                    onPressed: onChoose,
                    child: Text(
                      chosen == null ? step.chooseLabel : 'Replace file',
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
