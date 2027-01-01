import 'package:flutter/material.dart';

import '../../io/export_formats.dart';
import '../jurisdiction_display.dart';
import '../widgets/neu.dart';
import 'print_logbook_screen.dart';
import 'export_screen.dart';
import '../widgets/adaptive.dart';
import '../widgets/app_sheet.dart';

/// Asks which logbook to export, and so which authority it is for. CLAUDE.md:
/// "Export asks which jurisdiction explicitly. Never infer it."
Future<void> showExportChoice(BuildContext context) async {
  final screen = await showAppSheet<Widget>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Export for which authority?',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            _Option(
              title: jurisdictionLabels['eu.easa.part-fcl']!,
              subtitle: 'Printed logbook (AMC1 FCL.050), as a PDF',
              screen: const PrintEasaLogbookScreen(),
            ),
            const SizedBox(height: 14),
            _Option(
              title: jurisdictionLabels['us.faa.part61']!,
              subtitle: 'Printed logbook, as a PDF',
              screen: const PrintFaaLogbookScreen(),
            ),
            const SizedBox(height: 14),
            _Option(
              title: jurisdictionLabels['us.faa.part61']!,
              subtitle: '$faaCsvExportFormatLabel file (CSV)',
              screen: const ExportScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  if (screen == null || !context.mounted) return;
  await Navigator.of(context).push<void>(AppPageRoute(builder: (_) => screen));
}

class _Option extends StatelessWidget {
  const _Option({
    required this.title,
    required this.subtitle,
    required this.screen,
  });

  final String title;
  final String subtitle;
  final Widget screen;

  @override
  Widget build(BuildContext context) => NeuCard(
    radius: 18,
    onTap: () => Navigator.of(context).pop(screen),
    child: NeuRowContent(title: title, subtitle: subtitle, chevron: true),
  );
}
