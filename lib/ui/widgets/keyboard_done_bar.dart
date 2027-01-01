import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'adaptive.dart';

/// A "Done" button above the iPhone's keyboard, for the fields whose keyboard
/// has no key that closes it: the number pads, and a field of several lines,
/// where Return starts a new one. Android has its Back button for this, and an
/// iPad's keyboard a key of its own.
///
/// It counts as part of the keyboard, so that screens make room for it too.
class KeyboardDoneBar extends StatelessWidget {
  const KeyboardDoneBar({super.key, required this.child});

  static const height = 44.0;

  final Widget child;

  static bool _needed(BuildContext context) {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>();
    if (field == null) return false;
    final type = field.keyboardType;
    return type.index == TextInputType.multiline.index ||
        // With a sign, iOS shows a keyboard that has a Return key.
        type.index == TextInputType.number.index && type.signed != true;
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return child;
    return ListenableBuilder(
      listenable: FocusManager.instance,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Nearly nothing when the pilot types on a keyboard of their own.
        final keyboard = media.viewInsets.bottom;
        final shown = keyboard > 100 && !context.isTablet && _needed(context);
        return Stack(
          fit: StackFit.expand,
          children: [
            MediaQuery(
              data: shown
                  ? media.copyWith(
                      viewInsets: media.viewInsets.copyWith(
                        bottom: keyboard + height,
                      ),
                    )
                  : media,
              child: child!,
            ),
            if (shown)
              Positioned(
                left: 0,
                right: 0,
                bottom: keyboard,
                height: height,
                child: const _Bar(),
              ),
          ],
        );
      },
      child: child,
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar();

  @override
  Widget build(BuildContext context) => Material(
    color: context.surfaces.nav,
    shape: Border(top: BorderSide(color: context.surfaces.hairline)),
    child: SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: const Text('Done'),
        ),
      ),
    ),
  );
}
