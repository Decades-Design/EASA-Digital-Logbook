import 'package:flutter/material.dart';

import 'neu.dart';

/// A raised pill that opens a menu, for a choice whose options grow: which
/// licence Totals is read under, which aircraft Currency is asked about. A
/// small fixed set uses `NeuSegmented` instead.
///
/// Always renders [label] as its own trigger text, so a selection is a
/// visible, chosen state rather than a silent default — CLAUDE.md's
/// Multi-jurisdiction UX section requires exactly this for a jurisdiction:
/// "never a global toggle that silently changes what the numbers mean."
///
/// Built on [showMenu] directly rather than [PopupMenuButton]: the latter's
/// `showButtonMenu` treats *any* `null` return from the overlay as "dismissed
/// without a selection" and calls `onCanceled` instead of `onSelected` --
/// indistinguishable from a genuine selection when `T` is itself nullable
/// (where `null` is a choice of its own). Selecting by index
/// instead of by value sidesteps that ambiguity entirely, for any `T`.
class NeuDropdown<T> extends StatelessWidget {
  const NeuDropdown({
    super.key,
    required this.value,
    required this.label,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final String label;

  /// Menu items in display order, value to label.
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = options.entries.toList(growable: false);

    return Semantics(
      button: true,
      child: NeuCard(
        radius: 16,
        depth: NeuDepth.small,
        padding: const EdgeInsets.fromLTRB(14, 9, 9, 9),
        onTap: () => _openMenu(context, entries),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 3),
            Icon(Icons.expand_more, size: 18, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }

  Future<void> _openMenu(
    BuildContext context,
    List<MapEntry<T, String>> entries,
  ) async {
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(
          Offset(0, button.size.height + 4),
          ancestor: overlay,
        ),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    // Selecting by index rather than by `entries[i].key` directly -- see the
    // class dartdoc -- so a legitimate `null` value is never confused with
    // the overlay's own "dismissed without choosing" result.
    final index = await showMenu<int>(
      context: context,
      position: position,
      items: [
        for (var i = 0; i < entries.length; i++)
          PopupMenuItem<int>(
            value: i,
            child: Text(
              entries[i].value,
              style: entries[i].key == value
                  ? const TextStyle(fontWeight: FontWeight.w700)
                  : null,
            ),
          ),
      ],
    );
    if (index != null) onChanged(entries[index].key);
  }
}
