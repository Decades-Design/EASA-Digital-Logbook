import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../theme/app_colors.dart';
import 'adaptive.dart';

/// A short choice or a list over the current screen: a sheet from the bottom of
/// a phone, a dialog in the middle of the website.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
  bool isScrollControlled = false,
  bool enableDrag = true,
}) {
  if (!context.isWebsite) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: showDragHandle,
      isScrollControlled: isScrollControlled,
      enableDrag: enableDrag,
      builder: builder,
    );
  }
  return showDialog<T>(
    context: context,
    builder: (context) => _SiteDialog(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, size: 20),
                color: context.inkTiers.muted,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          Flexible(child: Builder(builder: builder)),
        ],
      ),
    ),
  );
}

/// Opens [screen] to pick something for the screen in use, and returns it: a
/// screen of its own on a phone, a dialog on the website, where leaving the
/// page to answer one question of it would lose the reader's place.
Future<T?> openPicker<T>(BuildContext context, Widget screen) =>
    context.isWebsite
    ? showDialog<T>(
        context: context,
        builder: (_) =>
            _SiteDialog(child: SizedBox(height: 720, child: screen)),
      )
    : Navigator.of(context).push<T>(AppPageRoute(builder: (_) => screen));

class _SiteDialog extends StatelessWidget {
  const _SiteDialog({required this.child});

  static const _width = 560.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: _width),
      // So that what is inside lays itself out for the dialog, not the window.
      child: MediaQuery(
        data: media.copyWith(
          size: Size(
            media.size.width < _width ? media.size.width : _width,
            media.size.height,
          ),
        ),
        // Flutter closes a dialog with Escape unless a field in it has the
        // focus, and one that searches starts with it.
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).maybePop(),
          },
          child: child,
        ),
      ),
    );
  }
}
