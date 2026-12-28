import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../widgets/neu.dart';
import '../../site/site_page_body.dart';

/// Close, title and the quick save of the entry form.
class EntryTopBar extends StatelessWidget {
  const EntryTopBar({
    super.key,
    required this.title,
    this.onSaveDraft,
    this.saveLabel = 'Save',
  });

  final String title;

  /// `null` hides the quick save button entirely — editing a committed
  /// entry (#59) needs the diff/reason flow the footer's own primary
  /// button drives, not a shortcut that skips it.
  final VoidCallback? onSaveDraft;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    if (context.isSitePage) {
      return PushedScreenBar(
        title: title,
        actions: [
          NeuButton(
            label: 'Cancel',
            compact: true,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          if (onSaveDraft != null)
            NeuButton(
              label: saveLabel,
              style: NeuButtonStyle.accent,
              compact: true,
              onPressed: onSaveDraft,
            ),
        ],
      );
    }
    return ColoredBox(
      color: context.surfaces.header,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          child: Row(
            children: [
              NeuIconButton(
                icon: Icons.close,
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.titleLarge?.copyWith(fontSize: 19),
                  ),
                ),
              ),
              if (onSaveDraft != null)
                NeuButton(
                  label: saveLabel,
                  compact: true,
                  onPressed: onSaveDraft,
                )
              else
                // As wide as the close button, so the title stays centred.
                const SizedBox(width: 42),
            ],
          ),
        ),
      ),
    );
  }
}
