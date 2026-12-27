import 'package:flutter/material.dart';

/// Keeps the app to a readable width in the middle of a wide browser window.
/// Every screen is laid out for a phone and would stretch across it.
class DesktopColumn extends StatelessWidget {
  const DesktopColumn({required this.child, super.key});

  static const maxWidth = 760.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth) return child;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: SizedBox(
          width: maxWidth,
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height)),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}
