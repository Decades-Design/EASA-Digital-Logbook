import 'dart:math';

import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';

import '../site/site_page_body.dart';

/// Marks everything below it as the website rather than the app: what a browser
/// gets, laid out by `ui/site/`. A phone or tablet has none above it, so each
/// `context.isWebsite` branch leaves those layouts as they are.
class Website extends InheritedWidget {
  const Website({super.key, required super.child});

  @override
  bool updateShouldNotify(Website oldWidget) => false;
}

/// How the app uses a screen larger than a phone's (#136). Everything here
/// leaves a phone alone, in either orientation.
extension AdaptiveLayout on BuildContext {
  /// A tablet, an unfolded phone or a wide browser window. Judged by the
  /// shorter side, because a phone on its side is as wide as a small tablet.
  /// An app sharing a tablet's screen with another is judged by its own part.
  bool get isTablet {
    final size = MediaQuery.sizeOf(this);
    // A browser window can be short and still have a desktop's width.
    return isWebsite ? size.width >= 840 : size.shortestSide >= 600;
  }

  bool get isWebsite => getInheritedWidgetOfExactType<Website>() != null;

  /// Room for two phone-width panes side by side: a tablet on its side.
  bool get hasTwoPanes => isTablet && MediaQuery.sizeOf(this).width >= 900;
}

/// The widest a single column of cards or fields gets.
const readableWidth = 760.0;

/// A page shown in place of the app, before it opens. No route opens it, which
/// would keep it to [readableWidth]. The website has a frame of its own.
class BeforeAppPage extends StatelessWidget {
  const BeforeAppPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: readableWidth),
        child: child,
      ),
    ),
  );
}

/// A screen that lays itself out for the full width of a tablet. Any other
/// screen opened with [AppPageRoute] stays in a column.
abstract interface class UsesFullWidth {}

/// The app's page route. On a tablet it keeps the screen to a readable column
/// in the middle, unless the screen is one that [UsesFullWidth].
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({required super.builder});

  bool get _onWebsite => navigator!.context.isWebsite;

  /// A web page is simply there. It does not slide in.
  @override
  Duration get transitionDuration =>
      _onWebsite ? Duration.zero : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _onWebsite ? Duration.zero : super.reverseTransitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _onWebsite
      ? child
      : super.buildTransitions(context, animation, secondaryAnimation, child);

  @override
  Widget buildContent(BuildContext context) {
    final screen = super.buildContent(context);
    if (_onWebsite) return SitePageBody(screen: screen, child: screen);
    return screen is UsesFullWidth ? screen : _ReadableColumn(child: screen);
  }
}

/// Builds the same tree at every width, so that turning a tablet never throws
/// away what has been typed.
class _ReadableColumn extends StatefulWidget {
  const _ReadableColumn({required this.child});

  final Widget child;

  @override
  State<_ReadableColumn> createState() => _ReadableColumnState();
}

class _ReadableColumnState extends State<_ReadableColumn> {
  Drag? _drag;

  /// Scrolls the column from the empty space beside it, which is where the
  /// thumbs are when a tablet is held in both hands.
  void _startDrag(DragStartDetails details) {
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller == null || controller.positions.length != 1) return;
    _drag = controller.position.drag(details, () => _drag = null);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = context.isTablet
        ? min(media.size.width, readableWidth)
        : media.size.width;
    final margin = (media.size.width - width) / 2;
    // The empty space already clears a notch or system bar at the side.
    EdgeInsets inset(EdgeInsets padding) => padding.copyWith(
      left: max(0, padding.left - margin),
      right: max(0, padding.right - margin),
    );
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onVerticalDragStart: _startDrag,
        onVerticalDragUpdate: (details) => _drag?.update(details),
        onVerticalDragEnd: (details) => _drag?.end(details),
        onVerticalDragCancel: () => _drag?.cancel(),
        child: Center(
          child: SizedBox(
            width: width,
            child: MediaQuery(
              data: media.copyWith(
                size: Size(width, media.size.height),
                padding: inset(media.padding),
                viewPadding: inset(media.viewPadding),
              ),
              child: ClipRect(child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cards one under another, or on a tablet in as many columns as fit, dealt out
/// left to right. The cards may have different heights, and one that opens
/// pushes down only its own column.
class CardColumns extends StatelessWidget {
  const CardColumns({
    super.key,
    required this.children,
    this.gap = 14,
    this.minWidth = 320,
  });

  final List<Widget> children;
  final double gap;

  /// The narrowest a column may be.
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final fitting = !context.isTablet
          ? 1
          : (constraints.maxWidth + gap) ~/ (minWidth + gap);
      final columns = max(1, min(fitting, children.length));
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var column = 0; column < columns; column++) ...[
            if (column > 0) SizedBox(width: gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = column; i < children.length; i += columns) ...[
                    if (i > column) SizedBox(height: gap),
                    children[i],
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}
