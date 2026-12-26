import 'package:flutter/material.dart';

import '../../io/import_adapter.dart';
import '../../io/import_formats.dart';
import '../theme/app_colors.dart';
import 'csv_file_picker.dart';
import 'generic_csv_mapping_screen.dart';
import 'import_preview_screen.dart';
import 'two_file_import_screen.dart';

/// Entry point for #73's transactional import flow, reached from Settings.
/// Picks a format, reads the file that format's [ImportAdapter] needs from
/// disk (or opens [TwoFileImportScreen] when it needs two), and hands the
/// resulting [ImportParseResult] to [ImportPreviewScreen] — nothing here writes to the database; parsing a
/// file is pure (`ImportAdapter.parse`'s own contract).
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  bool _busy = false;

  Future<void> _run(
    String sourceLabel,
    Future<ImportParseResult?> Function() build,
  ) async {
    setState(() => _busy = true);
    try {
      final result = await build();
      if (result == null) return; // pilot cancelled a file picker.
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ImportPreviewScreen(
            parseResult: result,
            sourceLabel: sourceLabel,
          ),
        ),
      );
    } on FormatException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _importSingleFile(SingleFileImportFormat format) =>
      _run(format.label, () async {
        final csv = await pickCsvFile(dialogTitle: format.dialogTitle);
        if (csv == null) return null;
        return format.parse(csv.content);
      });

  Future<void> _importTwoFiles(TwoFileImportFormat format) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => TwoFileImportScreen(format: format)),
      );

  Future<void> _startGenericCsv() async {
    setState(() => _busy = true);
    try {
      final csv = await pickCsvFile(dialogTitle: 'Select a CSV logbook export');
      if (csv == null) return;
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => GenericCsvMappingScreen(csv: csv.content),
        ),
      );
    } on FormatException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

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
                    child: Text('Import', style: theme.textTheme.titleMedium),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'Choose the format your logbook was exported in. You\'ll '
                'see every flight before anything is imported.',
                style: theme.textTheme.bodyMedium?.copyWith(color: ink.muted),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            _FormatRow(
              title: foreFlightImportFormat.label,
              subtitle: foreFlightImportFormat.subtitle,
              onTap: _busy
                  ? null
                  : () => _importSingleFile(foreFlightImportFormat),
            ),
            const Divider(height: 1),
            _FormatRow(
              title: garminImportFormat.label,
              subtitle: garminImportFormat.subtitle,
              onTap: _busy ? null : () => _importTwoFiles(garminImportFormat),
            ),
            const Divider(height: 1),
            _FormatRow(
              title: 'Generic CSV',
              subtitle:
                  'LogTen, Skylog, MCC Pilot Log, or your own spreadsheet',
              onTap: _busy ? null : _startGenericCsv,
            ),
            const Divider(height: 1),
          ],
        ),
      ),
    );
  }
}

class _FormatRow extends StatelessWidget {
  const _FormatRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: ink.faint),
          ],
        ),
      ),
    );
  }
}
