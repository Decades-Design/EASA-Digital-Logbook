import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../preferences/app_preferences.dart';
import '../settings/backup_screen.dart';
import '../theme/app_colors.dart';
import 'site_shell.dart';

/// The foot of each section. Says where the logbook is kept, which is easy to
/// get wrong on something that looks like any other website.
class SiteFooter extends ConsumerWidget {
  const SiteFooter({super.key, this.margin = 16});

  /// At each side, for a page whose content has none of its own.
  final double margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted);
    Widget link(String label, String path) => InkWell(
      onTap: () => unawaited(SiteScope.maybeOf(context)?.go(Uri(path: path))),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Text(
          label,
          style: style?.copyWith(color: context.surfaces.link),
        ),
      ),
    );
    return Container(
      margin: EdgeInsets.fromLTRB(margin, 32, margin, 0),
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 28),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.surfaces.hairline)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 24,
        runSpacing: 8,
        children: [
          Text(
            'This logbook is kept in this browser only. '
            '${lastBackupLabel(context, ref.watch(backupTimesProvider).saved)}.',
            style: style,
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              link('Back up', '/settings/backup'),
              link('Privacy', '/settings/privacy'),
              link('Import', '/settings/import'),
              link('Print', '/settings/print'),
            ],
          ),
        ],
      ),
    );
  }
}
