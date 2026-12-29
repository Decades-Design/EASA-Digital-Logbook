import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'brand.dart';
import '../site/site_page_body.dart';

/// The app's neumorphic building blocks. Everything sits on one flat surface:
/// a thing you can press or a group you can read is *raised* from it, a thing
/// you type into or a groove something slides in is *pressed* into it.
///
/// Shadows alone are too faint to mark a control for everyone, so a control
/// also carries an [AppSurfaces.edge] outline, a label or an icon.

/// Flutter's blur radius for a CSS one, so the redesign's numbers can be used
/// as written: CSS blurs with sigma = radius / 2, Flutter with
/// radius * 0.57735 + 0.5.
double _cssBlur(double radius) => (radius / 2 - 0.5) / 0.57735;

/// How far a raised shape stands off the page.
enum NeuDepth {
  small(3, 7),
  medium(5, 12),
  large(8, 18);

  const NeuDepth(this.offset, this.blur);

  final double offset;
  final double blur;
}

List<BoxShadow> neuShadows(
  AppSurfaces surfaces, [
  NeuDepth depth = NeuDepth.medium,
]) => [
  BoxShadow(
    color: surfaces.shadow,
    offset: Offset(depth.offset, depth.offset),
    blurRadius: _cssBlur(depth.blur),
  ),
  BoxShadow(
    color: surfaces.highlight,
    offset: Offset(-depth.offset, -depth.offset),
    blurRadius: _cssBlur(depth.blur),
  ),
];

/// A raised panel.
class NeuCard extends StatelessWidget {
  const NeuCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.radius = 22,
    this.depth = NeuDepth.medium,
    this.outline,
    this.color,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final NeuDepth depth;

  /// Draws a coloured rim, for a card that needs attention.
  final Color? outline;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    final outline = this.outline;
    final content = Padding(padding: padding, child: child);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(radius),
        border: outline == null ? null : Border.all(color: outline, width: 1.5),
        boxShadow: neuShadows(surfaces, depth),
      ),
      // Always here, tappable or not, so ink from a row inside the card is
      // drawn on the card and clipped to its corners.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: onTap == null && onLongPress == null
            ? content
            : InkWell(onTap: onTap, onLongPress: onLongPress, child: content),
      ),
    );
  }
}

/// A pressed-in area: text fields, search, the groove of a segmented control.
class NeuWell extends StatelessWidget {
  const NeuWell({
    super.key,
    this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 14,
    this.edge = false,
    this.edgeColor,
  });

  final Widget? child;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// Outlines the well, for one the pilot types or taps in.
  final bool edge;

  /// In place of the ordinary outline, for a field that has the focus.
  final Color? edgeColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _WellPainter(
        surfaces: context.surfaces,
        color: Theme.of(context).colorScheme.surface,
        radius: radius,
        edge: edge ? edgeColor ?? context.surfaces.edge : null,
        edgeWidth: edgeColor == null ? 1 : 2,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Flutter has no inset box shadow, so the well is drawn as the blurred shadow
/// of everything *outside* it, clipped to its own outline.
class _WellPainter extends CustomPainter {
  const _WellPainter({
    required this.surfaces,
    required this.color,
    required this.radius,
    required this.edge,
    required this.edgeWidth,
  });

  final AppSurfaces surfaces;
  final Color color;
  final double radius;
  final Color? edge;
  final double edgeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.save();
    canvas.clipRRect(shape);
    canvas.drawRRect(shape, Paint()..color = color);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(20))
      ..addRRect(shape);
    void shade(Color color, double offset) => canvas.drawPath(
      outside.shift(Offset(offset, offset)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );
    shade(surfaces.highlight, -3);
    shade(surfaces.shadow, 3);
    canvas.restore();
    if (edge case final edge?) {
      canvas.drawRRect(
        shape.deflate(edgeWidth / 2),
        Paint()
          ..color = edge
          ..strokeWidth = edgeWidth
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_WellPainter old) =>
      old.surfaces != surfaces ||
      old.color != color ||
      old.radius != radius ||
      old.edge != edge ||
      old.edgeWidth != edgeWidth;
}

enum NeuButtonStyle {
  /// Raised in the page colour: a secondary action.
  soft,

  /// The accent gradient: the one thing this screen is for.
  accent,

  /// Solid ink, for a second strong action beside a soft one.
  dark,
}

/// A labelled button. Disabled when [onPressed] is null.
class NeuButton extends StatelessWidget {
  const NeuButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.style = NeuButtonStyle.soft,
    this.compact = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final NeuButtonStyle style;

  /// A pill for a header, rather than a full-size button.
  final bool compact;

  /// Shows a spinner in place of the label. The caller also passes a null
  /// [onPressed].
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final enabled = onPressed != null;
    // Across the whole of a phone, but no wider than a button on a web page.
    final onPage = !compact && context.isSitePage;
    final radius = BorderRadius.circular(
      compact
          ? 20
          : onPage
          ? 14
          : 18,
    );
    final (Color? color, Gradient? gradient, Color ink) = switch (style) {
      _ when !enabled => (surfaces.track, null, context.inkTiers.muted),
      NeuButtonStyle.soft => (
        theme.colorScheme.surface,
        null,
        compact ? theme.colorScheme.primary : theme.colorScheme.onSurface,
      ),
      NeuButtonStyle.accent => (
        null,
        surfaces.accentGradient,
        surfaces.onAccent,
      ),
      NeuButtonStyle.dark => (
        theme.colorScheme.onSurface,
        null,
        theme.colorScheme.surface,
      ),
    };
    final button = Semantics(
      button: true,
      enabled: enabled,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          gradient: gradient,
          borderRadius: radius,
          boxShadow: !enabled
              ? null
              : style == NeuButtonStyle.accent && !compact
              ? [
                  BoxShadow(
                    color: surfaces.accentStart.withValues(alpha: 0.55),
                    offset: const Offset(0, 8),
                    blurRadius: 16,
                    spreadRadius: -8,
                  ),
                ]
              : neuShadows(surfaces, NeuDepth.small),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            borderRadius: radius,
            // The theme's own would not show on a button of the same colour.
            focusColor: style == NeuButtonStyle.soft
                ? null
                : ink.withValues(alpha: 0.35),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: compact
                    ? 40
                    : onPage
                    ? 46
                    : 54,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact
                      ? 15
                      : onPage
                      ? 28
                      : 16,
                  vertical: 8,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: busy
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: ink,
                          ),
                        )
                      : Text(
                          label,
                          textAlign: TextAlign.center,
                          style:
                              (compact
                                      ? theme.textTheme.titleSmall
                                      : theme.textTheme.titleMedium)
                                  ?.copyWith(
                                    color: ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return onPage
        ? Align(alignment: Alignment.centerLeft, heightFactor: 1, child: button)
        : button;
  }
}

/// A round raised icon button, such as close or back. [tooltip] is what a
/// screen reader says.
class NeuIconButton extends StatelessWidget {
  const NeuIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 42,
    this.outlined = false,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final bool outlined;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final surfaces = context.surfaces;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.surface,
            border: outlined ? Border.all(color: surfaces.edge) : null,
            boxShadow: onPressed == null
                ? null
                : neuShadows(surfaces, NeuDepth.small),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: size,
                child: Icon(
                  icon,
                  size: size * 0.48,
                  color: onPressed == null
                      ? context.inkTiers.faint
                      : color ?? scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A groove with one raised segment: a choice from a small fixed set.
class NeuSegmented<T> extends StatelessWidget {
  const NeuSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.expand = false,
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  /// Fills the width with equal segments instead of hugging the labels.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    Widget segment(MapEntry<T, String> entry) => NeuSegment(
      selected: entry.key == value,
      onTap: () => onChanged(entry.key),
      child: Text(
        entry.value,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontWeight: entry.key == value ? FontWeight.w700 : FontWeight.w600,
          color: entry.key == value ? null : context.inkTiers.muted,
        ),
      ),
    );

    return NeuWell(
      radius: 16,
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final entry in options.entries)
            expand ? Expanded(child: segment(entry)) : segment(entry),
        ],
      ),
    );
  }
}

/// One segment of a groove, for a caller that lays out its own.
class NeuSegment extends StatelessWidget {
  const NeuSegment({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return Semantics(
      button: true,
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? surfaces.selected : null,
          borderRadius: BorderRadius.circular(12),
          boxShadow: selected ? neuShadows(surfaces, NeuDepth.small) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// A small labelled chip. Raised by default; pass [color] for a flat tinted
/// one that carries a status.
class NeuTag extends StatelessWidget {
  const NeuTag(this.label, {super.key, this.color, this.ink});

  final String label;
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final color = this.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(5),
        boxShadow: color == null
            ? neuShadows(context.surfaces, NeuDepth.small)
            : null,
      ),
      child: Text(
        label,
        style: AppMonoText.tag(
          ink ?? context.inkTiers.muted,
        ).copyWith(letterSpacing: 0.6),
      ),
    );
  }
}

/// The small mono capitals above a group of cards.
class SectionCaps extends StatelessWidget {
  const SectionCaps(
    this.label, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 22, 20, 10),
  });

  final String label;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    // A wrap, so that at the largest text sizes [trailing] goes below.
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(
            label,
            style: AppMonoText.tag(
              context.inkTiers.muted,
            ).copyWith(letterSpacing: 1.4),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

/// The amber or plain note under a control that needs explaining.
class NeuNote extends StatelessWidget {
  const NeuNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: semantic.currencyWarningSurface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: semantic.currencyWarning),
      ),
    );
  }
}

/// A small warning card that opens the screen dealing with it. Can be closed
/// where [onDismiss] is given.
class NeuNotice extends StatelessWidget {
  const NeuNotice({
    super.key,
    required this.headline,
    required this.detail,
    required this.onTap,
    this.onDismiss,
    this.margin = EdgeInsets.zero,
  });

  final String headline;
  final String detail;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final ink = context.semanticColors.currencyWarning;
    return Padding(
      padding: margin,
      child: NeuCard(
        color: context.semanticColors.currencyWarningSurface,
        radius: 14,
        depth: NeuDepth.small,
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$headline ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: detail),
                    ],
                  ),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: ink),
                ),
              ),
            ),
            if (onDismiss == null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(Icons.chevron_right, size: 20, color: ink),
              )
            else
              IconButton(
                tooltip: 'Dismiss',
                icon: Icon(Icons.close, size: 18, color: ink),
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}

/// Back button, title and actions of a pushed screen.
class PushedScreenBar extends StatelessWidget {
  const PushedScreenBar({
    super.key,
    required this.title,
    this.actions = const [],
  });

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    child: Row(
      children: [
        if (!context.isSitePage) ...[
          NeuIconButton(
            icon: Icons.arrow_back,
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Text(
            title,
            style: context.isSitePage
                ? sitePageTitle(context)
                : Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        for (final action in actions) ...[const SizedBox(width: 8), action],
      ],
    ),
  );
}

/// The buttons at the foot of a pushed screen, side by side.
class PinnedActions extends StatelessWidget {
  const PinnedActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: context.isSitePage
          // At their own size, together at the end of the form.
          ? Align(
              alignment: Alignment.centerRight,
              heightFactor: 1,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final child in children) IntrinsicWidth(child: child),
                ],
              ),
            )
          : Row(
              children: [
                for (final (index, child) in children.indexed) ...[
                  if (index > 0) const SizedBox(width: 12),
                  Expanded(child: child),
                ],
              ],
            ),
    ),
  );
}

/// The title row of a tab. Its colour runs up behind the status bar.
class TabHeader extends StatelessWidget {
  const TabHeader({
    super.key,
    required this.title,
    this.wordmark = false,
    this.trailing,
    this.below,
  });

  final String title;

  /// The app's logo in place of [title], on the tab the app opens on. A web
  /// page keeps its title: the site's own header already has the logo.
  final bool wordmark;
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) => ColoredBox(
    // A phone's darker band joins its status bar. A web page has none.
    color: context.isSitePage
        ? Theme.of(context).scaffoldBackgroundColor
        : context.surfaces.header,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: context.isSitePage
            ? const EdgeInsets.fromLTRB(16, 28, 16, 18)
            : const EdgeInsets.fromLTRB(20, 12, 20, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A wrap, so that at the largest text sizes [trailing] goes below.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (wordmark && !context.isSitePage)
                  const BrandWordmark(height: 32)
                else
                  Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: context.isSitePage
                        ? sitePageTitle(context)
                        : Theme.of(
                            context,
                          ).textTheme.displaySmall?.copyWith(fontSize: 27),
                  ),
                ?trailing,
              ],
            ),
            ?below,
          ],
        ),
      ),
    ),
  );
}

/// How many of [columns] side by side still hold a word each at the phone's
/// text size: one fewer above 1.5 times the normal size, and a single one from
/// 2.5 times.
int columnsThatFit(BuildContext context, int columns) {
  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
  if (scale >= 2.5) return 1;
  return scale > 1.5 ? max(1, columns - 1) : columns;
}

/// Title over subtitle, with an optional chevron or control: the inside of
/// every card that is one line of a list.
class NeuRowContent extends StatelessWidget {
  const NeuRowContent({
    super.key,
    required this.title,
    this.subtitle,
    this.chevron = false,
    this.isAuthority = false,
    this.trailing,
  });

  final String title;

  /// Marks [title] as the name of an authority.
  final bool isAuthority;
  final String? subtitle;
  final bool chevron;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    // Beside [title], [trailing] would leave it a letter or two of width.
    final stacked = columnsThatFit(context, 2) == 1;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isAuthority)
                AuthorityName(title, style: theme.textTheme.titleMedium)
              else
                Text(title, style: theme.textTheme.titleMedium),
              if (subtitle case final subtitle?) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
                ),
              ],
              if (stacked && trailing != null) ...[
                const SizedBox(height: 6),
                trailing!,
              ],
            ],
          ),
        ),
        if (!stacked && trailing != null) ...[
          const SizedBox(width: 10),
          trailing!,
        ],
        if (chevron) Icon(Icons.chevron_right, size: 20, color: ink.muted),
      ],
    );
  }
}
