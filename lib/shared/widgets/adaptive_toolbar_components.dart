import 'dart:io' show Platform;

import 'package:zaino/shared/widgets/platform_ui/platform_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/theme_extensions.dart';
import '../utils/adaptive_glass.dart';
import 'zaino_components.dart';
import 'zaino_loading.dart';
import 'middle_ellipsis_text.dart';
import 'themed_sheets.dart';

const double kZainoAdaptiveToolbarLeadingGap = Spacing.sm;
const double kZainoAdaptiveToolbarMaxPillWidth = 220;
const double kZainoAdaptiveToolbarMaxModelSelectorWidth = 320;
const double kZainoModelSelectorChevronExtent = 13;
const double kZainoNativeSingleActionSymbolExtent = 18;
const double kZainoMaximumSystemControlScale = 1.5;

const double _kZainoNativeButtonHorizontalInsets = 32;
const double _kZainoNativeModelChevronPadding = 6;
const double _kZainoNativeModelChevronReservedWidth =
    kZainoModelSelectorChevronExtent + _kZainoNativeModelChevronPadding;
// Flutter and UIKit do not produce perfectly identical SF Pro advances. Keep
// a small optical guard instead of letting UIButton wrap at the measured edge.
const double _kZainoNativeModelTitleWrapGuard = 8;
const int kZainoNativeModelLabelMaxCodeUnits = 256;
const int _kZainoNativeModelLabelPrefixCodeUnits = 160;
const TextStyle _kZainoNativeModelTitleStyle = TextStyle(
  fontSize: 17,
  fontWeight: FontWeight.w400,
);

/// Converts Dynamic Type into bounded control geometry.
///
/// Text remains free to use the full system scale. Chrome grows more slowly,
/// matching the way sidebar rows expand around their scaled text without ever
/// shrinking below the normal 44-point touch target.
double resolveZainoSystemControlScale(TextScaler textScaler) {
  final scaledBodySize = textScaler.scale(AppTypography.bodyLarge);
  final scale = scaledBodySize / AppTypography.bodyLarge;
  if (!scale.isFinite) return 1;
  return scale.clamp(1, kZainoMaximumSystemControlScale).toDouble();
}

double zainoSystemControlScaleOf(BuildContext context) {
  return resolveZainoSystemControlScale(MediaQuery.textScalerOf(context));
}

double zainoScaledControlExtent(
  BuildContext context, {
  double baseExtent = TouchTarget.minimum,
}) {
  return baseExtent * zainoSystemControlScaleOf(context);
}

double zainoScaledIconExtent(BuildContext _, double baseExtent) {
  // Touch targets may grow for Dynamic Type, but glyphs retain the platform's
  // standard visual size. Scaling both made app-bar, tab, and composer icons
  // compete with their labels at accessibility sizes.
  return baseExtent;
}

double zainoAdaptiveToolbarHeightOf(BuildContext context) {
  return kTextTabBarHeight * zainoSystemControlScaleOf(context);
}

/// Icon glyph that follows the platform Bold Text accessibility setting.
///
/// Flutter applies [MediaQueryData.boldText] to [Text] and [EditableText]
/// automatically, but fixed icon fonts do not gain the heavier strokes that
/// native SF Symbols do. A small, hard-edged outline closes that gap without
/// changing the glyph's measured size or touch target.
class ZainoSystemAdaptiveIcon extends StatelessWidget {
  const ZainoSystemAdaptiveIcon(
    this.icon, {
    super.key,
    required this.size,
    required this.color,
  });

  final IconData icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const offset = 0.45;
    final shadows = MediaQuery.boldTextOf(context)
        ? <Shadow>[
            Shadow(color: color, offset: const Offset(-offset, 0)),
            Shadow(color: color, offset: const Offset(offset, 0)),
            Shadow(color: color, offset: const Offset(0, -offset)),
            Shadow(color: color, offset: const Offset(0, offset)),
          ]
        : null;

    return Icon(icon, size: size, color: color, shadows: shadows);
  }
}

/// Restores the route's system text scaler inside framework chrome that clamps
/// or disables scaling, including Cupertino navigation bars.
class ZainoSystemTextScaling extends StatelessWidget {
  const ZainoSystemTextScaling({
    super.key,
    required this.textScaler,
    required this.child,
  });

  final TextScaler textScaler;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: child,
    );
  }
}

/// Transparent Cupertino toolbar that expands with Dynamic Type.
///
/// [CupertinoPageScaffold] deliberately disables text scaling for navigation
/// bars. This shell restores the route scaler and advertises the matching
/// preferred height so scaled controls are neither clipped nor overlaid on the
/// page body.
class ZainoAdaptiveCupertinoNavigationBar extends StatelessWidget
    implements ObstructingPreferredSizeWidget {
  const ZainoAdaptiveCupertinoNavigationBar({
    super.key,
    required this.textScaler,
    required this.leading,
    this.middle,
    this.trailing,
    this.centerMiddle = true,
    this.systemOverlayStyle,
  });

  final TextScaler textScaler;
  final Widget leading;
  final Widget? middle;
  final Widget? trailing;
  final bool centerMiddle;
  final SystemUiOverlayStyle? systemOverlayStyle;

  double get _controlScale => resolveZainoSystemControlScale(textScaler);

  @override
  Size get preferredSize => Size.fromHeight(kTextTabBarHeight * _controlScale);

  @override
  bool shouldFullyObstruct(BuildContext context) => false;

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    Widget bar = SizedBox(
      height: topPadding + preferredSize.height,
      child: Padding(
        padding: EdgeInsets.only(
          top: topPadding,
          left: Spacing.inputPadding,
          right: Spacing.inputPadding,
        ),
        child: ZainoSystemTextScaling(
          textScaler: textScaler,
          child: NavigationToolbar(
            centerMiddle: centerMiddle,
            middleSpacing: Spacing.sm,
            leading: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: leading,
            ),
            middle: middle == null
                ? null
                : Align(widthFactor: 1, child: middle),
            trailing: trailing == null
                ? null
                : Align(
                    alignment: AlignmentDirectional.centerEnd,
                    widthFactor: 1,
                    child: trailing,
                  ),
          ),
        ),
      ),
    );

    if (systemOverlayStyle != null) {
      bar = AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemOverlayStyle!,
        child: bar,
      );
    }
    return bar;
  }
}

Widget _hideNativeToolbarChromeWhileSheetCovered({
  required Size size,
  required Widget child,
}) {
  return ThemedSheets.hideNativeChromeWhileCovered(
    replacement: SizedBox.fromSize(size: size),
    child: child,
  );
}

/// Builds the shared app bar used by chat-style routes.
///
/// [NavigationToolbar] applies the same collision-aware title placement to the
/// Cupertino shell that Material's [AppBar] uses. Most page identities stay
/// centered, while wide interactive titles such as model selectors can opt
/// into the platform's leading title position.
AdaptiveAppBar buildZainoCenteredAdaptiveAppBar({
  required BuildContext context,
  required Color tintColor,
  required Widget leading,
  required Widget title,
  required List<Widget> actions,
  Widget? cupertinoTrailing,
  bool centerTitle = true,
}) {
  final textScaler = MediaQuery.textScalerOf(context);
  final controlExtent = zainoScaledControlExtent(context);
  final toolbarHeight = zainoAdaptiveToolbarHeightOf(context);
  final overlayStyle = Theme.of(context).appBarTheme.systemOverlayStyle;

  Widget scaled(Widget child) =>
      ZainoSystemTextScaling(textScaler: textScaler, child: child);

  return AdaptiveAppBar(
    useNativeToolbar: false,
    tintColor: tintColor,
    cupertinoNavigationBar: ZainoAdaptiveCupertinoNavigationBar(
      textScaler: textScaler,
      leading: leading,
      middle: title,
      centerMiddle: centerTitle,
      trailing:
          cupertinoTrailing ??
          (actions.isEmpty
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: actions)),
      systemOverlayStyle: overlayStyle,
    ),
    appBar: AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: Elevation.none,
      scrolledUnderElevation: Elevation.none,
      toolbarHeight: toolbarHeight,
      systemOverlayStyle: overlayStyle,
      centerTitle: centerTitle,
      titleSpacing: Spacing.sm,
      leadingWidth: controlExtent + Spacing.inputPadding,
      leading: Padding(
        padding: const EdgeInsetsDirectional.only(start: Spacing.inputPadding),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: scaled(leading),
        ),
      ),
      title: scaled(title),
      actions: [for (final action in actions) scaled(action)],
    ),
  );
}

List<Widget> buildZainoAdaptiveToolbarActionWidgets(List<Widget> actions) {
  final widgets = <Widget>[];
  for (var i = 0; i < actions.length; i++) {
    if (i > 0) {
      widgets.add(const SizedBox(width: Spacing.sm));
    }
    widgets.add(
      i == actions.length - 1
          ? Platform.isIOS
                ? actions[i]
                : Padding(
                    padding: const EdgeInsets.only(right: Spacing.inputPadding),
                    child: actions[i],
                  )
          : actions[i],
    );
  }

  return widgets;
}

TextStyle zainoAdaptiveToolbarPillTextStyle(BuildContext context) {
  return AppTypography.standard.copyWith(
    color: context.zainoTheme.textPrimary,
    fontWeight: FontWeight.w600,
  );
}

TextStyle zainoAdaptiveToolbarLeadingTitleTextStyle(BuildContext context) {
  return (PlatformInfo.isIOS
          ? CupertinoTheme.of(context).textTheme.textStyle
          : Theme.of(context).textTheme.titleMedium ?? AppTypography.standard)
      .copyWith(
        color: context.zainoTheme.textPrimary,
        fontWeight: FontWeight.w400,
      );
}

Widget buildZainoAdaptiveToolbarPillSurface({
  required double width,
  required Widget child,
  VoidCallback? onPressed,
  String? semanticLabel,
  double height = TouchTarget.minimum,
}) {
  final sizedChild = SizedBox(width: width, height: height, child: child);

  if (zainoUsesOpaqueGlassFallback()) {
    if (onPressed == null) {
      return SizedBox(
        width: width,
        child: FloatingAppBarPill(child: child),
      );
    }

    return FloatingAppBarButton(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      child: sizedChild,
    );
  }

  final borderRadius = BorderRadius.circular(height / 2);
  Widget content = sizedChild;
  if (onPressed != null) {
    content = CupertinoButton(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      minimumSize: Size(width, height),
      borderRadius: borderRadius,
      child: sizedChild,
    );
    if (semanticLabel != null) {
      content = Semantics(
        label: semanticLabel,
        button: true,
        child: ExcludeSemantics(child: content),
      );
    }
  }

  return _hideNativeToolbarChromeWhileSheetCovered(
    size: Size(width, height),
    child: SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AdaptiveGlassBackdrop(
            borderRadius: borderRadius,
            autoHideOnModal: false,
          ),
          content,
        ],
      ),
    ),
  );
}

/// Resolves a stable pill width inside a constrained toolbar slot.
///
/// The result never exceeds the available space. When the preferred padding
/// would make the pill too small, the helper still keeps a small minimum gap so
/// the title does not visually collide with neighboring controls.
double resolveZainoAdaptiveToolbarPillWidth({
  required double availableWidth,
  required double maxWidth,
  double preferredPadding = 0,
  double minimumPadding = Spacing.sm,
}) {
  final preferredReservedPadding = preferredPadding > minimumPadding
      ? preferredPadding
      : minimumPadding;
  final effectivePadding = availableWidth > minimumPadding
      ? preferredReservedPadding
            .clamp(minimumPadding, availableWidth)
            .toDouble()
      : 0.0;
  final effectiveWidth = availableWidth - effectivePadding;

  return effectiveWidth.clamp(0.0, maxWidth).toDouble();
}

/// Estimates a safe leading-pill width for native adaptive toolbars.
///
/// Native toolbars do not automatically rebalance the leading area against
/// trailing actions, so callers provide the trailing action count and let this
/// helper reserve the remaining space before sizing the pill.
double resolveZainoAdaptiveLeadingPillWidth(
  BuildContext context, {
  required int trailingActionCount,
  required double maxWidth,
  double leadingGap = kZainoAdaptiveToolbarLeadingGap,
  double trailingActionSpacing = Spacing.sm,
}) {
  final controlExtent = zainoScaledControlExtent(context);
  final trailingSpacing = trailingActionCount > 1
      ? (trailingActionCount - 1) * trailingActionSpacing
      : 0.0;
  final trailingWidth = trailingActionCount > 0
      ? (trailingActionCount * controlExtent) +
            trailingSpacing +
            Spacing.inputPadding
      : Spacing.inputPadding;
  final availableWidth =
      MediaQuery.sizeOf(context).width -
      controlExtent -
      leadingGap -
      trailingWidth -
      (Spacing.inputPadding * 2);

  return resolveZainoAdaptiveToolbarPillWidth(
    availableWidth: availableWidth,
    maxWidth: maxWidth,
  );
}

/// Measures a text pill and clamps it to the safe toolbar width budget.
double resolveZainoAdaptiveTextPillWidth({
  required BuildContext context,
  required String label,
  required TextStyle textStyle,
  required double maxWidth,
  double minWidth = 0,
  double horizontalPadding = 0,
  double leadingWidth = 0,
  double trailingWidth = 0,
}) {
  final safeMaxWidth = maxWidth.clamp(0.0, double.infinity).toDouble();
  if (safeMaxWidth == 0) {
    return 0;
  }
  final safeMinWidth = minWidth.clamp(0.0, safeMaxWidth).toDouble();
  final textPainter = TextPainter(
    text: TextSpan(text: label, style: textStyle),
    maxLines: 1,
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
  )..layout(minWidth: 0, maxWidth: double.infinity);

  final measuredWidth =
      textPainter.width + horizontalPadding + leadingWidth + trailingWidth;

  return measuredWidth.clamp(safeMinWidth, safeMaxWidth).toDouble();
}

Object zainoAdaptivePopupMenuIcon({
  required String iosSymbol,
  required IconData materialIcon,
}) {
  return Platform.isIOS ? iosSymbol : materialIcon;
}

/// Resolves the native SF Symbol used by Zaino's common toolbar actions.
///
/// Callers may still provide [iosSymbol] explicitly for icons that do not have
/// a stable cross-platform mapping.
final Map<IconData, String> _kZainoToolbarSfSymbolByIcon = {
  CupertinoIcons.line_horizontal_3: 'line.3.horizontal',
  Icons.menu: 'line.3.horizontal',
  CupertinoIcons.chevron_back: 'chevron.left',
  CupertinoIcons.back: 'chevron.left',
  Icons.arrow_back: 'chevron.left',
  CupertinoIcons.create: 'square.and.pencil',
  Icons.add_comment: 'square.and.pencil',
  CupertinoIcons.add: 'plus',
  Icons.add: 'plus',
  CupertinoIcons.eye: 'eye',
  Icons.visibility_outlined: 'eye',
  CupertinoIcons.eye_slash: 'eye.slash',
  Icons.visibility_off: 'eye.slash',
  CupertinoIcons.arrow_down_doc: 'arrow.down.doc',
  Icons.save_alt: 'arrow.down.doc',
  Icons.people_outline: 'person.2',
  Icons.circle: 'circle',
};

String? zainoToolbarSfSymbolForIcon(IconData icon, {String? iosSymbol}) =>
    iosSymbol ?? _kZainoToolbarSfSymbolByIcon[icon];

/// Adaptive floating app-bar icon button for route-level toolbar actions.
class ZainoAdaptiveAppBarIconButton extends StatelessWidget {
  /// Creates an adaptive toolbar icon button.
  const ZainoAdaptiveAppBarIconButton({
    super.key,
    required this.icon,
    this.iosSymbol,
    this.onPressed,
    this.iconColor,
    this.semanticLabel,
  });

  /// Icon shown inside the control.
  final IconData icon;

  /// Native SF Symbol rendered on iOS 26+.
  final String? iosSymbol;

  /// Invoked when the control is tapped.
  final VoidCallback? onPressed;

  /// Optional icon tint.
  final Color? iconColor;

  /// Accessibility label. Without it, VoiceOver reads the native glass
  /// button's generated SF Symbol description (e.g. "drag").
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final label = semanticLabel;
    final button = _buildButton(context);
    if (label == null) return button;
    return Semantics(
      label: label,
      button: true,
      enabled: onPressed != null,
      excludeSemantics: true,
      onTap: onPressed,
      child: button,
    );
  }

  Widget _buildButton(BuildContext context) {
    final effectiveIconColor = iconColor ?? context.zainoTheme.textPrimary;
    final controlExtent = zainoScaledControlExtent(context);
    final iconExtent = zainoScaledIconExtent(context, IconSize.appBar);
    final nativeSymbol = zainoToolbarSfSymbolForIcon(
      icon,
      iosSymbol: iosSymbol,
    );
    if (zainoUsesOpaqueGlassFallback()) {
      return SizedBox.square(
        dimension: controlExtent,
        child: FloatingAppBarButton(
          onTap: onPressed,
          isCircular: true,
          child: ZainoSystemAdaptiveIcon(
            icon,
            size: iconExtent,
            color: effectiveIconColor,
          ),
        ),
      );
    }

    return _hideNativeToolbarChromeWhileSheetCovered(
      size: Size.square(controlExtent),
      child: zainoSupportsNativeGlass() && nativeSymbol != null
          ? AdaptiveButton.sfSymbol(
              onPressed: onPressed,
              sfSymbol: SFSymbol(
                nativeSymbol,
                size: kZainoNativeSingleActionSymbolExtent,
                color: effectiveIconColor,
              ),
              style: AdaptiveButtonStyle.glass,
              size: AdaptiveButtonSize.large,
              padding: EdgeInsets.zero,
              minSize: Size.square(controlExtent),
              useSmoothRectangleBorder: false,
            )
          : AdaptiveButton.child(
              onPressed: onPressed,
              style: AdaptiveButtonStyle.glass,
              size: AdaptiveButtonSize.large,
              padding: EdgeInsets.zero,
              minSize: Size.square(controlExtent),
              useSmoothRectangleBorder: false,
              child: ZainoSystemAdaptiveIcon(
                icon,
                size: iconExtent,
                color: effectiveIconColor,
              ),
            ),
    );
  }
}

/// One native iOS toolbar menu item shown from a grouped trailing action.
class ZainoNativeToolbarMenuItem {
  const ZainoNativeToolbarMenuItem({
    required this.label,
    required this.onSelected,
    this.iosSymbol,
    this.isDestructive = false,
    this.isChecked = false,
    this.enabled = true,
  });

  final String label;
  final String? iosSymbol;
  final VoidCallback onSelected;
  final bool isDestructive;
  final bool isChecked;
  final bool enabled;
}

/// One action in an iOS 26 toolbar group.
class ZainoNativeToolbarAction {
  const ZainoNativeToolbarAction({
    required this.iosSymbol,
    required this.accessibilityLabel,
    this.onPressed,
    this.menuItems = const <ZainoNativeToolbarMenuItem>[],
    this.tintColor,
    this.enabled = true,
  }) : assert(onPressed != null || menuItems.length > 0 || !enabled);

  final String iosSymbol;
  final String accessibilityLabel;
  final VoidCallback? onPressed;
  final List<ZainoNativeToolbarMenuItem> menuItems;
  final Color? tintColor;
  final bool enabled;
}

/// A cupertino_native_better toolbar surface for adjacent shared actions.
class ZainoNativeToolbarActionGroup extends StatelessWidget {
  const ZainoNativeToolbarActionGroup({super.key, required this.actions})
    : assert(actions.length >= 1 && actions.length <= 3);

  final List<ZainoNativeToolbarAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty || actions.length > 3) {
      throw StateError(
        'ZainoNativeToolbarActionGroup requires between 1 and 3 actions.',
      );
    }
    final controlExtent = zainoScaledControlExtent(context);
    final width = actions.length == 1
        ? controlExtent
        : (controlExtent * actions.length) +
              (Spacing.sm * (actions.length - 1));
    final size = Size(width, controlExtent);

    // Each action is its own circular glass control. The package's merged
    // CNGlassButtonGroup forces a wide glass-blend spacing on horizontal
    // groups, which draws adjacent buttons as one pinched "dumbbell" pill on
    // real iOS 26 devices (#686), and it cannot express checked or disabled
    // menu rows. Separate controls match the leading toolbar buttons.
    final controls = actions.length == 1
        ? _buildAction(actions.single, controlExtent)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < actions.length; index++) ...[
                if (index > 0) const SizedBox(width: Spacing.sm),
                _buildAction(actions[index], controlExtent),
              ],
            ],
          );

    return _hideNativeToolbarChromeWhileSheetCovered(
      size: size,
      child: SizedBox.fromSize(size: size, child: controls),
    );
  }

  /// Colors the symbol itself so trailing actions render the exact theme
  /// color, like the leading button and the sidebar's glass group. A bare
  /// control tint lets Liquid Glass lift the foreground to a brighter shade.
  /// Pre-colored symbols skip UIKit's disabled dimming, so apply it here.
  static Color? _symbolColor(ZainoNativeToolbarAction action) {
    final color = action.tintColor;
    if (color == null || action.enabled) return color;
    return color.withValues(alpha: color.a * 0.35);
  }

  Widget _buildAction(ZainoNativeToolbarAction action, double extent) {
    if (action.menuItems.isEmpty) {
      return Semantics(
        label: action.accessibilityLabel,
        button: true,
        enabled: action.enabled,
        onTap: action.enabled ? action.onPressed : null,
        child: CNButton.icon(
          icon: CNSymbol(
            action.iosSymbol,
            size: kZainoNativeSingleActionSymbolExtent,
            color: _symbolColor(action),
          ),
          onPressed: action.onPressed,
          enabled: action.enabled,
          tint: action.tintColor,
          config: CNButtonConfig(
            width: extent,
            minHeight: extent,
            padding: EdgeInsets.zero,
            borderRadius: extent / 2,
            style: CNButtonStyle.glass,
          ),
        ),
      );
    }

    return Semantics(
      label: action.accessibilityLabel,
      button: true,
      enabled: action.enabled,
      child: AdaptivePopupMenuButton.icon<int>(
        icon: action.iosSymbol,
        iconSize: kZainoNativeSingleActionSymbolExtent,
        iconColor: _symbolColor(action),
        tint: action.tintColor,
        size: extent,
        enabled: action.enabled,
        buttonStyle: PopupButtonStyle.glass,
        items: [
          for (var index = 0; index < action.menuItems.length; index++)
            AdaptivePopupMenuItem<int>(
              label: action.menuItems[index].label,
              icon: action.menuItems[index].iosSymbol,
              enabled: action.menuItems[index].enabled,
              isDestructive: action.menuItems[index].isDestructive,
              checked: action.menuItems[index].isChecked,
              value: index,
            ),
        ],
        onSelected: (index, entry) {
          if (!action.enabled) return;
          final selected = entry.value;
          if (selected != null &&
              selected >= 0 &&
              selected < action.menuItems.length) {
            action.menuItems[selected].onSelected();
          }
        },
      ),
    );
  }
}

double resolveZainoNativeModelTitleFontSize(TextScaler textScaler) {
  final scaledSize = textScaler.scale(_kZainoNativeModelTitleStyle.fontSize!);
  if (!scaledSize.isFinite || scaledSize <= 0) {
    return _kZainoNativeModelTitleStyle.fontSize!;
  }
  return scaledSize;
}

bool _isLeadingSurrogate(int codeUnit) =>
    codeUnit >= 0xd800 && codeUnit <= 0xdbff;

bool _isTrailingSurrogate(int codeUnit) =>
    codeUnit >= 0xdc00 && codeUnit <= 0xdfff;

/// Bounds backend-controlled model names before regex, layout, grapheme, or
/// platform-channel work while preserving enough of both ends to distinguish
/// namespaced model identifiers.
String boundZainoNativeModelLabel(String value) {
  if (value.length <= kZainoNativeModelLabelMaxCodeUnits) return value;

  var prefixEnd = _kZainoNativeModelLabelPrefixCodeUnits;
  if (_isLeadingSurrogate(value.codeUnitAt(prefixEnd - 1)) &&
      _isTrailingSurrogate(value.codeUnitAt(prefixEnd))) {
    prefixEnd -= 1;
  }

  final suffixBudget = kZainoNativeModelLabelMaxCodeUnits - prefixEnd - 1;
  var suffixStart = value.length - suffixBudget;
  if (_isTrailingSurrogate(value.codeUnitAt(suffixStart)) &&
      _isLeadingSurrogate(value.codeUnitAt(suffixStart - 1))) {
    suffixStart += 1;
  }

  return '${value.substring(0, prefixEnd)}…${value.substring(suffixStart)}';
}

double _measureZainoNativeModelTitle(
  String value,
  TextDirection textDirection,
  double titleFontSize,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: value,
      style: _kZainoNativeModelTitleStyle.copyWith(fontSize: titleFontSize),
    ),
    maxLines: 1,
    textScaler: TextScaler.noScaling,
    textDirection: textDirection,
  )..layout(minWidth: 0, maxWidth: double.infinity);
  final width = painter.width;
  painter.dispose();
  return width;
}

String _middleEllipsizeZainoNativeModelTitle({
  required String value,
  required double maxWidth,
  required TextDirection textDirection,
  required double titleFontSize,
}) {
  if (value.isEmpty || maxWidth <= 0) return '';
  if (_measureZainoNativeModelTitle(value, textDirection, titleFontSize) <=
      maxWidth) {
    return value;
  }

  const ellipsis = '…';
  if (_measureZainoNativeModelTitle(ellipsis, textDirection, titleFontSize) >
      maxWidth) {
    return '';
  }

  final graphemes = value.characters;
  var low = 0;
  var high = graphemes.length;
  var best = ellipsis;
  while (low <= high) {
    final visibleCount = (low + high) >> 1;
    final leadingCount = (visibleCount + 1) >> 1;
    final trailingCount = visibleCount - leadingCount;
    final leading = graphemes.take(leadingCount).toString();
    final trailing = trailingCount == 0
        ? ''
        : graphemes.takeLast(trailingCount).toString();
    final candidate = '$leading$ellipsis$trailing';
    if (_measureZainoNativeModelTitle(
          candidate,
          textDirection,
          titleFontSize,
        ) <=
        maxWidth) {
      best = candidate;
      low = visibleCount + 1;
    } else {
      high = visibleCount - 1;
    }
  }
  return best;
}

String _normalizedZainoNativeModelLabel(String label) =>
    boundZainoNativeModelLabel(label).replaceAll(RegExp(r'\s+'), ' ').trim();

String? zainoNativeModelSelectorSymbol({required bool showChevron}) =>
    showChevron ? 'chevron.down' : null;

VoidCallback? zainoNativeModelSelectorActivation({
  required bool isLoading,
  required bool showChevron,
  required VoidCallback onPressed,
}) => !isLoading && showChevron ? onPressed : null;

/// Width required by the package's native large label button, capped to the
/// toolbar space Zaino can safely allocate.
double resolveZainoNativeModelSelectorWidth({
  required String label,
  required bool isLoading,
  required bool showChevron,
  required double maxWidth,
  required TextDirection textDirection,
  double minWidth = 112,
  double titleFontSize = 17,
}) {
  final safeMaxWidth = maxWidth.clamp(0.0, double.infinity).toDouble();
  if (safeMaxWidth == 0) return 0;
  if (isLoading) return safeMaxWidth.clamp(0.0, 104.0).toDouble();

  final safeMinWidth = minWidth.clamp(0.0, safeMaxWidth).toDouble();
  final normalizedLabel = _normalizedZainoNativeModelLabel(label);
  final desiredWidth =
      _measureZainoNativeModelTitle(
        normalizedLabel,
        textDirection,
        titleFontSize,
      ) +
      (showChevron ? _kZainoNativeModelChevronReservedWidth : 0) +
      _kZainoNativeButtonHorizontalInsets +
      _kZainoNativeModelTitleWrapGuard;
  return desiredWidth.clamp(safeMinWidth, safeMaxWidth).toDouble();
}

/// Produces a single-line native button title while retaining both ends of a
/// long model name and reserving the trailing disclosure chevron.
String resolveZainoNativeModelSelectorLabel({
  required String label,
  required bool isLoading,
  required bool showChevron,
  required double availableWidth,
  required TextDirection textDirection,
  double titleFontSize = 17,
}) {
  if (isLoading) return '…';

  final normalizedLabel = _normalizedZainoNativeModelLabel(label);
  final contentWidth =
      availableWidth -
      _kZainoNativeButtonHorizontalInsets -
      (showChevron ? _kZainoNativeModelChevronReservedWidth : 0);
  final guardedContentWidth =
      (contentWidth - _kZainoNativeModelTitleWrapGuard)
          .clamp(0.0, double.infinity)
          .toDouble();
  if (_measureZainoNativeModelTitle(
        normalizedLabel,
        textDirection,
        titleFontSize,
      ) <=
      guardedContentWidth) {
    return normalizedLabel;
  }
  return _middleEllipsizeZainoNativeModelTitle(
    value: normalizedLabel,
    maxWidth: guardedContentWidth,
    textDirection: textDirection,
    titleFontSize: titleFontSize,
  );
}

/// Creates a stable key for native model-selector appearance changes.
ValueKey<Object> zainoNativeModelSelectorViewKey(
  Color foregroundColor, {
  double titleFontSize = 17,
}) => ValueKey<Object>((foregroundColor.toARGB32(), titleFontSize));

class _ZainoNativeModelSelectorButton extends StatelessWidget {
  const _ZainoNativeModelSelectorButton({
    super.key,
    required this.label,
    required this.symbolName,
    required this.foregroundColor,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final String? symbolName;
  final Color foregroundColor;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return CNButton(
      label: label,
      icon: symbolName == null
          ? null
          : CNSymbol(
              symbolName!,
              size: kZainoModelSelectorChevronExtent,
              color: foregroundColor,
            ),
      onPressed: enabled ? onPressed : null,
      enabled: enabled,
      config: CNButtonConfig(
        minHeight: zainoScaledControlExtent(context),
        shrinkWrap: false,
        style: CNButtonStyle.glass,
        imagePlacement: CNImagePlacement.trailing,
        imagePadding: _kZainoNativeModelChevronPadding,
        maxLines: 1,
        labelColor: foregroundColor,
        // UIKit's default body style supplies the standard iOS button
        // metrics, optical sizing, and weight.
      ),
    );
  }
}

/// Adaptive model-selector control used by floating route toolbars.
class ZainoAdaptiveAppBarModelSelector extends StatelessWidget {
  /// Creates an adaptive toolbar model selector.
  const ZainoAdaptiveAppBarModelSelector({
    super.key,
    required this.label,
    required this.maxWidth,
    required this.onPressed,
    this.isLoading = false,
    this.textStyle,
    this.showChevron = true,
  });

  /// Text shown inside the selector.
  final String label;

  /// Maximum width available for the selector.
  ///
  /// Short labels shrink to fit their content while longer labels ellipsize
  /// inside this cap so toolbar layout still respects neighboring actions.
  final double maxWidth;

  /// Invoked when the selector is tapped.
  final VoidCallback onPressed;

  /// Whether to render a loading placeholder instead of the current label.
  final bool isLoading;

  /// Optional text style override for the selector label.
  final TextStyle? textStyle;

  /// Whether to show the dropdown chevron and allow tapping to change models.
  /// Hidden for single-agent backends (e.g. the Hermes agent) where there is
  /// nothing to pick.
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final effectiveTextStyle =
        textStyle ?? zainoAdaptiveToolbarLeadingTitleTextStyle(context);
    final safeMaxWidth = maxWidth.clamp(0.0, double.infinity).toDouble();
    if (safeMaxWidth == 0) {
      return const SizedBox.shrink();
    }
    final controlExtent = zainoScaledControlExtent(context);
    final chevronSize = PlatformInfo.isIOS
        ? kZainoModelSelectorChevronExtent
        : IconSize.small;
    final usesNativeGlass = zainoSupportsNativeGlass();
    final textDirection = Directionality.of(context);
    final nativeTitleFontSize = resolveZainoNativeModelTitleFontSize(
      MediaQuery.textScalerOf(context),
    );
    final boundedLabel = boundZainoNativeModelLabel(label);
    // Equal side insets so the label and chevron sit centered in the pill.
    const horizontalInset = 13.0;
    final targetWidth = isLoading
        ? safeMaxWidth.clamp(0.0, 104.0).toDouble()
        : usesNativeGlass
        ? resolveZainoNativeModelSelectorWidth(
            label: boundedLabel,
            isLoading: false,
            showChevron: showChevron,
            maxWidth: safeMaxWidth,
            textDirection: textDirection,
            titleFontSize: nativeTitleFontSize,
          )
        : resolveZainoAdaptiveTextPillWidth(
            context: context,
            label: boundedLabel,
            textStyle: effectiveTextStyle,
            maxWidth: safeMaxWidth,
            minWidth: 96,
            horizontalPadding: horizontalInset * 2,
            // Only reserve chevron space when a chevron is actually rendered.
            trailingWidth: showChevron ? chevronSize + Spacing.xs : 0,
          );
    Widget buildFallbackChild() => SizedBox(
      width: targetWidth,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: controlExtent),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: horizontalInset),
          child: Center(
            widthFactor: 1,
            child: isLoading
                ? ZainoLoading.skeleton(
                    width: 80,
                    height: 14,
                    borderRadius: BorderRadius.circular(AppBorderRadius.sm),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: MiddleEllipsisText(
                          boundedLabel,
                          style: effectiveTextStyle,
                          textAlign: TextAlign.center,
                          semanticsLabel: label,
                          textHeightBehavior: const TextHeightBehavior(
                            applyHeightToFirstAscent: false,
                            applyHeightToLastDescent: false,
                          ),
                        ),
                      ),
                      if (showChevron) ...[
                        const SizedBox(width: Spacing.xs),
                        ZainoSystemAdaptiveIcon(
                          PlatformInfo.isIOS
                              ? CupertinoIcons.chevron_down
                              : Icons.keyboard_arrow_down,
                          color: context.zainoTheme.iconSecondary,
                          size: chevronSize,
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );

    if (zainoUsesOpaqueGlassFallback()) {
      return FloatingAppBarButton(
        onTap: zainoNativeModelSelectorActivation(
          isLoading: isLoading,
          showChevron: showChevron,
          onPressed: onPressed,
        ),
        semanticLabel: label,
        child: buildFallbackChild(),
      );
    }

    return _hideNativeToolbarChromeWhileSheetCovered(
      size: Size(targetWidth, controlExtent),
      child: usesNativeGlass
          ? Semantics(
              label: label,
              button: true,
              enabled: !isLoading && showChevron,
              onTap: zainoNativeModelSelectorActivation(
                isLoading: isLoading,
                showChevron: showChevron,
                onPressed: onPressed,
              ),
              excludeSemantics: true,
              child: SizedBox(
                width: targetWidth,
                height: controlExtent,
                child: _ZainoNativeModelSelectorButton(
                  key: zainoNativeModelSelectorViewKey(
                    context.zainoTheme.textPrimary,
                    titleFontSize: nativeTitleFontSize,
                  ),
                  label: resolveZainoNativeModelSelectorLabel(
                    label: boundedLabel,
                    isLoading: isLoading,
                    showChevron: showChevron,
                    availableWidth: targetWidth,
                    textDirection: textDirection,
                    titleFontSize: nativeTitleFontSize,
                  ),
                  symbolName: zainoNativeModelSelectorSymbol(
                    showChevron: showChevron,
                  ),
                  foregroundColor: context.zainoTheme.textPrimary,
                  enabled: !isLoading && showChevron,
                  onPressed: onPressed,
                ),
              ),
            )
          : AdaptiveButton.child(
              onPressed: zainoNativeModelSelectorActivation(
                isLoading: isLoading,
                showChevron: showChevron,
                onPressed: onPressed,
              ),
              style: AdaptiveButtonStyle.glass,
              size: AdaptiveButtonSize.large,
              padding: EdgeInsets.zero,
              minSize: Size(targetWidth, controlExtent),
              useSmoothRectangleBorder: false,
              child: buildFallbackChild(),
            ),
    );
  }
}

class ZainoAdaptiveToolbarOverflowButton<T> extends StatelessWidget {
  const ZainoAdaptiveToolbarOverflowButton({
    super.key,
    required this.tintColor,
    required this.items,
    required this.onSelected,
    this.iosIcon = 'ellipsis',
    this.materialIcon = Icons.more_vert_rounded,
  });

  final Color tintColor;
  final List<AdaptivePopupMenuEntry> items;
  final ValueChanged<T> onSelected;
  final String iosIcon;
  final IconData materialIcon;

  void _handleSelected(int index, AdaptivePopupMenuItem<T> entry) {
    final value = entry.value;
    if (value != null) {
      onSelected(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controlExtent = zainoScaledControlExtent(context);
    final iconExtent = zainoScaledIconExtent(context, IconSize.appBar);
    final nativeMenuAction = zainoSupportsNativeGlass()
        ? buildZainoNativeToolbarMenuAction<T>(
            iosSymbol: iosIcon,
            accessibilityLabel: MaterialLocalizations.of(context)
                .moreButtonTooltip,
            tintColor: tintColor,
            items: items,
            onSelected: onSelected,
          )
        : null;
    if (nativeMenuAction != null) {
      return ZainoNativeToolbarActionGroup(actions: [nativeMenuAction]);
    }
    if (zainoUsesOpaqueGlassFallback()) {
      return AdaptivePopupMenuButton.widget<T>(
        items: items,
        onSelected: _handleSelected,
        child: SizedBox.square(
          dimension: controlExtent,
          child: FloatingAppBarButton(
            isCircular: true,
            child: ZainoSystemAdaptiveIcon(
              Platform.isIOS ? CupertinoIcons.ellipsis : materialIcon,
              size: iconExtent,
              color: tintColor,
            ),
          ),
        ),
      );
    }

    return _hideNativeToolbarChromeWhileSheetCovered(
      size: Size.square(controlExtent),
      child: AdaptivePopupMenuButton.icon<T>(
        icon: Platform.isIOS ? iosIcon : materialIcon,
        iconColor: tintColor,
        tint: tintColor,
        size: controlExtent,
        buttonStyle: PopupButtonStyle.glass,
        items: items,
        onSelected: _handleSelected,
      ),
    );
  }
}

/// Converts simple adaptive popup entries into one native toolbar menu action.
///
/// Entries with subtitles, images, dividers, non-SF-Symbol icons, or null
/// values keep the package popup fallback because UIKit cannot reproduce those
/// trigger/menu contracts through this compact adapter.
ZainoNativeToolbarAction? buildZainoNativeToolbarMenuAction<T>({
  required String iosSymbol,
  required String accessibilityLabel,
  required Color tintColor,
  required List<AdaptivePopupMenuEntry> items,
  required ValueChanged<T> onSelected,
}) {
  final nativeItems = <ZainoNativeToolbarMenuItem>[];
  for (final entry in items) {
    if (entry is! AdaptivePopupMenuItem<T> ||
        entry.value == null ||
        entry.subtitle?.isNotEmpty == true ||
        entry.imageBytes != null ||
        (entry.icon != null && entry.icon is! String)) {
      return null;
    }
    final value = entry.value as T;
    nativeItems.add(
      ZainoNativeToolbarMenuItem(
        label: entry.label,
        iosSymbol: entry.icon as String?,
        isDestructive: entry.isDestructive,
        isChecked: entry.checked,
        enabled: entry.enabled,
        onSelected: () => onSelected(value),
      ),
    );
  }
  if (nativeItems.isEmpty) return null;

  return ZainoNativeToolbarAction(
    iosSymbol: iosSymbol,
    accessibilityLabel: accessibilityLabel,
    menuItems: nativeItems,
    tintColor: tintColor,
  );
}
