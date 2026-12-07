import 'dart:math' as math;

import 'package:zaino/shared/widgets/platform_ui/platform_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/zaino_button_styles.dart';
import '../theme/zaino_input_styles.dart';
import '../theme/theme_extensions.dart';
import '../services/brand_service.dart';
import '../services/enhanced_accessibility_service.dart';
import '../../core/services/haptic_service.dart';

import 'package:zaino/l10n/app_localizations.dart';

part 'accessible_form_field.dart';

/// Unified component library following Zaino design patterns
/// This provides consistent, reusable UI components throughout the app

// =============================================================================
// FLOATING APP BAR COMPONENTS
// =============================================================================

/// A pill-shaped container for floating app bar elements.
/// Used for back buttons, titles, and action buttons in the floating app bar.
class FloatingAppBarPill extends StatelessWidget {
  final Widget child;
  final bool isCircular;

  const FloatingAppBarPill({
    super.key,
    required this.child,
    this.isCircular = false,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = isCircular
        ? BorderRadius.circular(100)
        : BorderRadius.circular(AppBorderRadius.pill);

    final surfaceChild = isCircular
        ? SizedBox(width: 44, height: 44, child: Center(child: child))
        : child;

    final theme = context.zainoTheme;
    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceContainerHighest,
        borderRadius: borderRadius,
        border: Border.all(color: theme.cardBorder, width: BorderWidth.thin),
      ),
      child: surfaceChild,
    );
  }
}

/// A floating app bar with gradient background and pill-shaped elements.
/// Provides a consistent app bar style across the app.
///
/// Supports:
/// - Simple title with optional leading/actions
/// - Custom title widget for complex layouts
/// - Bottom widget for search bars or other content
/// - Flexible actions positioning
class FloatingAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// Leading widget (typically a back button or menu button)
  final Widget? leading;

  /// Title widget - can be a simple [FloatingAppBarTitle] or custom widget
  final Widget title;

  /// Action widgets displayed on the right side
  final List<Widget>? actions;

  /// Bottom widget displayed below the main row (e.g., search bar)
  final Widget? bottom;

  /// Height of the bottom widget (used for preferredSize calculation)
  final double bottomHeight;

  /// Whether to show a trailing spacer when there's a leading widget but no actions
  /// Set to false if you want the title to use all available space
  final bool balanceLeading;

  const FloatingAppBar({
    super.key,
    this.leading,
    required this.title,
    this.actions,
    this.bottom,
    this.bottomHeight = 0,
    this.balanceLeading = true,
  });

  @override
  Size get preferredSize => Size.fromHeight(kTextTabBarHeight + bottomHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overlayStyle = theme.appBarTheme.systemOverlayStyle;

    Widget bar = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.4, 1.0],
          colors: [
            theme.scaffoldBackgroundColor,
            theme.scaffoldBackgroundColor.withValues(alpha: 0.85),
            theme.scaffoldBackgroundColor.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: kTextTabBarHeight,
              child: Row(
                children: [
                  // Leading
                  if (leading != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        left: Spacing.inputPadding,
                      ),
                      child: Center(child: leading),
                    )
                  else
                    const SizedBox(width: Spacing.inputPadding),
                  // Title centered
                  Expanded(child: Center(child: title)),
                  // Actions or trailing spacer
                  if (actions != null && actions!.isNotEmpty)
                    Row(mainAxisSize: MainAxisSize.min, children: actions!)
                  else if (leading != null && balanceLeading)
                    const SizedBox(width: 44 + Spacing.inputPadding)
                  else
                    const SizedBox(width: Spacing.inputPadding),
                ],
              ),
            ),
            ?bottom,
          ],
        ),
      ),
    );

    if (overlayStyle != null) {
      bar = AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: bar,
      );
    }

    return bar;
  }
}

/// Helper to build a standard floating app bar title pill with text.
class FloatingAppBarTitle extends StatelessWidget {
  final String text;
  final IconData? icon;

  const FloatingAppBarTitle({super.key, required this.text, this.icon});

  @override
  Widget build(BuildContext context) {
    final zainoTheme = context.zainoTheme;

    return FloatingAppBarPill(
      child: SizedBox(
        height: TouchTarget.minimum,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  color: zainoTheme.textPrimary.withValues(alpha: 0.7),
                  size: IconSize.md,
                ),
                const SizedBox(width: Spacing.sm),
              ],
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.headlineSmallStyle.copyWith(
                  color: zainoTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Helper to build a standard floating app bar back button.
class FloatingAppBarBackButton extends StatelessWidget {
  final VoidCallback? onTap;
  final IconData? icon;

  const FloatingAppBarBackButton({super.key, this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    final zainoTheme = context.zainoTheme;
    final isIOS = Theme.of(context).platform == TargetPlatform.iOS;

    return FloatingAppBarButton(
      onTap: onTap ?? () => Navigator.of(context).maybePop(),
      isCircular: true,
      child: Icon(
        icon ?? (isIOS ? Icons.arrow_back_ios_new : Icons.arrow_back),
        color: zainoTheme.textPrimary,
        size: IconSize.appBar,
      ),
    );
  }
}

/// Focusable/tappable wrapper for floating app bar pills.
class FloatingAppBarButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool isCircular;
  final String? semanticLabel;

  const FloatingAppBarButton({
    super.key,
    required this.child,
    this.onTap,
    this.isCircular = false,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final pill = FloatingAppBarPill(isCircular: isCircular, child: child);
    if (onTap == null) {
      return pill;
    }

    return Semantics(
      button: true,
      enabled: true,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onTap!();
                return null;
              },
            ),
          },
          child: FocusableActionDetector(
            mouseCursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: pill,
            ),
          ),
        ),
      ),
    );
  }
}

/// Helper to build a floating app bar icon button (circular pill with icon).
class FloatingAppBarIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color? iconColor;
  final String? semanticLabel;

  const FloatingAppBarIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.iconColor,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final zainoTheme = context.zainoTheme;

    return FloatingAppBarButton(
      onTap: onTap,
      isCircular: true,
      semanticLabel: semanticLabel,
      child: Icon(
        icon,
        color: iconColor ?? zainoTheme.textPrimary,
        size: IconSize.appBar,
      ),
    );
  }
}

/// Helper to build a floating app bar action with padding.
class FloatingAppBarAction extends StatelessWidget {
  final Widget child;

  const FloatingAppBarAction({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: Spacing.inputPadding),
      child: Center(child: child),
    );
  }
}

class ZainoGlassSearchField extends StatelessWidget {
  const ZainoGlassSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    required this.query,
    required this.onClear,
    this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String> onChanged;
  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textColor = context.zainoTheme.textPrimary;
    final hintColor = context.zainoTheme.iconSecondary;

    final Widget searchField;

    if (PlatformInfo.isIOS) {
      // Keep the cursor on the iOS system tint instead of inheriting a
      // low-contrast custom theme color.
      searchField = CupertinoTheme(
        data: const CupertinoThemeData(
          primaryColor: CupertinoColors.activeBlue,
        ),
        child: CupertinoSearchTextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          placeholder: hintText,
          style: AppTypography.standard.copyWith(color: textColor),
          placeholderStyle: AppTypography.standard.copyWith(
            color: hintColor.withValues(alpha: 0.5),
          ),
          prefixIcon: Icon(CupertinoIcons.search, color: hintColor, size: 16),
          // Equal left/right insets so icon and clear button are balanced.
          prefixInsets: const EdgeInsetsDirectional.fromSTEB(14, 0, 9, 0),
          suffixInsets: const EdgeInsetsDirectional.fromSTEB(0, 0, 10, 0),
          suffixIcon: const Icon(CupertinoIcons.xmark_circle_fill),
          suffixMode: OverlayVisibilityMode.editing,
          itemColor: hintColor,
          // Small bottom offset nudges text up to align with the prefix icon.
          padding: const EdgeInsetsDirectional.fromSTEB(0, 0, 5, 2),
          decoration: const BoxDecoration(color: Colors.transparent),
        ),
      );
    } else {
      final placeholderColor = context.zainoTheme.inputPlaceholder;
      final clearIcon = Icon(Icons.clear, color: hintColor, size: 18);
      searchField = TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: AppTypography.standard.copyWith(color: textColor),
        decoration: InputDecoration(
          isDense: true,
          hintText: hintText,
          hintStyle: AppTypography.inputHintStyle.copyWith(
            color: placeholderColor,
          ),
          prefixIcon: Icon(Icons.search, color: hintColor, size: 18),
          prefixIconConstraints: const BoxConstraints(
            minWidth: TouchTarget.minimum,
            minHeight: TouchTarget.minimum,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(onPressed: onClear, icon: clearIcon)
              : null,
          suffixIconConstraints: const BoxConstraints(
            minWidth: TouchTarget.minimum,
            minHeight: TouchTarget.minimum,
          ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Spacing.sm,
            vertical: Spacing.sm,
          ),
        ),
      );
    }

    return SizedBox(
      height: TouchTarget.minimum,
      child: FloatingAppBarPill(child: searchField),
    );
  }
}

// =============================================================================
// EXISTING COMPONENTS
// =============================================================================

class ZainoButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isDestructive;
  final bool isSecondary;
  final IconData? icon;
  final double? width;
  final bool isFullWidth;
  final bool isCompact;
  final bool useNative;

  const ZainoButton({
    super.key,
    required this.text,
    this.onPressed,
    this.isLoading = false,
    this.isDestructive = false,
    this.isSecondary = false,
    this.icon,
    this.width,
    this.isFullWidth = false,
    this.isCompact = false,
    this.useNative = true,
  });

  @override
  Widget build(BuildContext context) {
    final styles = context.zainoButtonStyles;
    final variant = isDestructive
        ? styles.destructive()
        : isSecondary
        ? styles.secondary()
        : styles.primary();
    final isEnabled = !isLoading && onPressed != null;
    final backgroundColor = variant.background;
    final textColor = variant.foreground;
    final displayedBackgroundColor = isEnabled
        ? backgroundColor
        : context.zainoTheme.buttonDisabled;
    final displayedTextColor = isEnabled
        ? textColor
        : context.zainoTheme.buttonDisabledText;
    final height = isCompact ? TouchTarget.minimum : TouchTarget.comfortable;
    final horizontalPadding = isCompact ? Spacing.md : Spacing.buttonPadding;
    final textStyle = AppTypography.standard.copyWith(
      fontWeight: FontWeight.w600,
      color: textColor,
    );
    final minWidth = width ?? _contentMinWidth(context, textStyle);

    // Build semantic label
    String semanticLabel = text;
    if (isLoading) {
      final l10n = AppLocalizations.of(context);
      semanticLabel = '${l10n?.loadingContent ?? 'Loading'}: $text';
    } else if (isDestructive) {
      semanticLabel = 'Warning: $text';
    }

    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: isEnabled,
      child: GestureDetector(
        // Trigger haptic feedback on tap down for immediate tactile response
        onTapDown: (onPressed != null && !isLoading)
            ? (_) {
                ZainoHaptics.trigger(
                  isDestructive ? HapticType.warning : HapticType.light,
                );
              }
            : null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final effectiveMinWidth =
                isFullWidth && constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : minWidth;

            final button = SizedBox(
              width: isFullWidth ? double.infinity : width,
              height: height,
              child: icon == null
                  ? AdaptiveButton(
                      onPressed: isEnabled ? onPressed : null,
                      label: isLoading ? '$text…' : text,
                      enabled: isEnabled,
                      color: displayedBackgroundColor,
                      textColor: displayedTextColor,
                      labelStyle: textStyle.copyWith(color: displayedTextColor),
                      style: variant.adaptiveStyle,
                      size: isCompact
                          ? AdaptiveButtonSize.small
                          : AdaptiveButtonSize.medium,
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                        vertical: Spacing.sm,
                      ),
                      borderRadius: BorderRadius.circular(height / 2),
                      minSize: Size(effectiveMinWidth, height),
                      useNative: useNative,
                    )
                  : AdaptiveButton.child(
                      onPressed: onPressed,
                      enabled: !isLoading && onPressed != null,
                      color: backgroundColor,
                      style: variant.adaptiveStyle,
                      size: isCompact
                          ? AdaptiveButtonSize.small
                          : AdaptiveButtonSize.medium,
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                        vertical: Spacing.sm,
                      ),
                      borderRadius: BorderRadius.circular(height / 2),
                      minSize: Size(effectiveMinWidth, height),
                      useNative: useNative,
                      child: isLoading
                          ? Semantics(
                              label:
                                  AppLocalizations.of(context)
                                      ?.loadingContent ??
                                  'Loading',
                              excludeSemantics: true,
                              child: SizedBox(
                                width: IconSize.small,
                                height: IconSize.small,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    textColor,
                                  ),
                                ),
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (icon != null) ...[
                                  Icon(
                                    icon,
                                    size: IconSize.small,
                                    color: textColor,
                                  ),
                                  SizedBox(width: Spacing.iconSpacing),
                                ],
                                Flexible(
                                  child:
                                      EnhancedAccessibilityService.createAccessibleText(
                                        text,
                                        style: textStyle,
                                        maxLines: 1,
                                      ),
                                ),
                              ],
                            ),
                    ),
            );
            return ExcludeSemantics(child: button);
          },
        ),
      ),
    );
  }

  double _contentMinWidth(BuildContext context, TextStyle textStyle) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final iconWidth = icon == null ? 0 : IconSize.small + Spacing.iconSpacing;
    final horizontalPadding = isCompact ? Spacing.md : Spacing.buttonPadding;
    return math.max(
      TouchTarget.minimum,
      painter.width + iconWidth + (horizontalPadding * 2),
    );
  }
}

/// Variants that map to [ZainoInputStyles] presets.
enum _InputVariant { standard, borderless, underline, compact }

/// A themed text input that delegates decoration to
/// [ZainoInputStyles].
///
/// Use the default constructor for standard form fields, or the
/// named constructors [ZainoInput.borderless],
/// [ZainoInput.underline], and [ZainoInput.compact] for
/// alternative styles.
class ZainoInput extends StatelessWidget {
  /// Label displayed above the input field.
  final String? label;

  /// Hint text shown inside the input when empty.
  final String? hint;

  /// Controller for the underlying text field.
  final TextEditingController? controller;

  /// Called when the text value changes.
  final ValueChanged<String>? onChanged;

  /// Called when the input is tapped.
  final VoidCallback? onTap;

  /// Whether the text is obscured (for passwords).
  final bool obscureText;

  /// Whether the input is interactive.
  final bool enabled;

  /// Whether the input should allow focus and selection but not editing.
  final bool readOnly;

  /// Error message shown below the input.
  final String? errorText;

  /// Maximum number of lines for the input.
  final int? maxLines;

  /// Minimum number of lines for multi-line inputs.
  final int? minLines;

  /// Widget displayed after the input text.
  final Widget? suffixIcon;

  /// Widget displayed before the input text.
  final Widget? prefixIcon;

  /// Keyboard type for the input.
  final TextInputType? keyboardType;

  /// Whether the input should autofocus on mount.
  final bool autofocus;

  /// Accessibility label for screen readers.
  final String? semanticLabel;

  /// Called when the user submits the input.
  final ValueChanged<String>? onSubmitted;

  /// Keyboard action requested for the input.
  final TextInputAction? textInputAction;

  /// Whether to display a required asterisk next to the label.
  final bool isRequired;

  /// Optional custom text style for the input content.
  final TextStyle? style;

  final _InputVariant _variant;

  /// Standard form input with outlined border and fill.
  const ZainoInput({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.onChanged,
    this.onTap,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.errorText,
    this.maxLines = 1,
    this.minLines,
    this.suffixIcon,
    this.prefixIcon,
    this.keyboardType,
    this.autofocus = false,
    this.semanticLabel,
    this.onSubmitted,
    this.textInputAction,
    this.isRequired = false,
    this.style,
  }) : _variant = _InputVariant.standard;

  /// Borderless input for chat, note editor, and inline edits.
  const ZainoInput.borderless({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.onChanged,
    this.onTap,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.errorText,
    this.maxLines = 1,
    this.minLines,
    this.suffixIcon,
    this.prefixIcon,
    this.keyboardType,
    this.autofocus = false,
    this.semanticLabel,
    this.onSubmitted,
    this.textInputAction,
    this.isRequired = false,
    this.style,
  }) : _variant = _InputVariant.borderless;

  /// Underline input for dialog text fields.
  const ZainoInput.underline({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.onChanged,
    this.onTap,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.errorText,
    this.maxLines = 1,
    this.minLines,
    this.suffixIcon,
    this.prefixIcon,
    this.keyboardType,
    this.autofocus = false,
    this.semanticLabel,
    this.onSubmitted,
    this.textInputAction,
    this.isRequired = false,
    this.style,
  }) : _variant = _InputVariant.underline;

  /// Compact input with tighter padding for search bars.
  const ZainoInput.compact({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.onChanged,
    this.onTap,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.errorText,
    this.maxLines = 1,
    this.minLines,
    this.suffixIcon,
    this.prefixIcon,
    this.keyboardType,
    this.autofocus = false,
    this.semanticLabel,
    this.onSubmitted,
    this.textInputAction,
    this.isRequired = false,
    this.style,
  }) : _variant = _InputVariant.compact;

  InputDecoration _resolveDecoration(ZainoInputStyles inputStyles) {
    final base = switch (_variant) {
      _InputVariant.standard => inputStyles.standard(
        hint: hint,
        error: errorText,
      ),
      _InputVariant.borderless => inputStyles.borderless(hint: hint),
      _InputVariant.underline => inputStyles.underline(hint: hint),
      _InputVariant.compact => inputStyles.compact(
        hint: hint,
        error: errorText,
      ),
    };

    return base.copyWith(
      suffixIcon: suffixIcon,
      prefixIcon: prefixIcon,
      errorText: switch (_variant) {
        _InputVariant.borderless || _InputVariant.underline => errorText,
        _ => null,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final inputStyles = context.zainoInputStyles;
    final decoration = _resolveDecoration(inputStyles);
    final textStyle =
        style ??
        AppTypography.standard.copyWith(
          color: context.zainoTheme.textPrimary,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Row(
            children: [
              Text(
                label!,
                style: AppTypography.standard.copyWith(
                  fontWeight: FontWeight.w500,
                  color: context.zainoTheme.textPrimary,
                ),
              ),
              if (isRequired) ...[
                SizedBox(width: Spacing.textSpacing),
                Text(
                  '*',
                  style: AppTypography.standard.copyWith(
                    color: context.zainoTheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: Spacing.sm),
        ],
        Semantics(
          label:
              semanticLabel ??
              label ??
              (AppLocalizations.of(context)?.inputField ?? 'Input field'),
          textField: true,
          child: AdaptiveTextField(
            controller: controller,
            onChanged: onChanged,
            onTap: onTap,
            onSubmitted: onSubmitted,
            obscureText: obscureText,
            enabled: enabled,
            readOnly: readOnly,
            maxLines: maxLines,
            minLines: minLines,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            autofocus: autofocus,
            style: textStyle,
            placeholder: hint,
            suffixIcon: suffixIcon,
            prefixIcon: prefixIcon,
            decoration: decoration,
          ),
        ),
      ],
    );
  }
}

class ZainoCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final bool isSelected;
  final bool isElevated;
  final bool isCompact;
  final Color? backgroundColor;
  final Color? borderColor;

  const ZainoCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.isSelected = false,
    this.isElevated = false,
    this.isCompact = false,
    this.backgroundColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding:
            padding ??
            EdgeInsets.all(isCompact ? Spacing.md : Spacing.cardPadding),
        decoration: BoxDecoration(
          color: isSelected
              ? context.zainoTheme.buttonPrimary.withValues(
                  alpha: Alpha.highlight,
                )
              : backgroundColor ?? context.zainoTheme.cardBackground,
          borderRadius: BorderRadius.circular(AppBorderRadius.card),
          border: Border.all(
            color: isSelected
                ? context.zainoTheme.buttonPrimary.withValues(
                    alpha: Alpha.standard,
                  )
                : borderColor ?? context.zainoTheme.cardBorder,
            width: BorderWidth.standard,
          ),
          boxShadow: isElevated ? ZainoShadows.card(context) : null,
        ),
        child: child,
      ),
    );
  }
}

class ZainoIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool isActive;
  final Color? backgroundColor;
  final Color? iconColor;
  final bool isCompact;
  final bool isCircular;

  const ZainoIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.isActive = false,
    this.backgroundColor,
    this.iconColor,
    this.isCompact = false,
    this.isCircular = true,
  });

  @override
  Widget build(BuildContext context) {
    final styles = context.zainoButtonStyles;
    final variant = isActive ? styles.primary() : styles.ghost();
    final effectiveIconColor =
        iconColor ??
        (isActive ? variant.background : context.zainoTheme.iconSecondary);
    final effectiveBackgroundColor =
        backgroundColor ??
        (isActive
            ? variant.background.withValues(alpha: Alpha.highlight)
            : Colors.transparent);

    String semanticLabel = tooltip ?? 'Button';
    if (isActive) {
      semanticLabel = '$semanticLabel, active';
    }

    final double size = isCompact
        ? TouchTarget.minimum
        : TouchTarget.comfortable;
    final borderRadius = BorderRadius.circular(
      isCircular ? AppBorderRadius.circular : AppBorderRadius.standard,
    );

    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: onPressed != null,
      child: SizedBox.square(
        dimension: size,
        child: AdaptiveTooltip(
          message: tooltip ?? '',
          child: AdaptiveButton.child(
            onPressed: onPressed != null
                ? () {
                    ZainoHaptics.selectionClick();
                    onPressed!();
                  }
                : null,
            enabled: onPressed != null,
            color: effectiveBackgroundColor,
            style: variant.adaptiveStyle,
            borderRadius: borderRadius,
            minSize: Size(size, size),
            padding: EdgeInsets.zero,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                border: isActive
                    ? Border.all(
                        color: context.zainoTheme.buttonPrimary.withValues(
                          alpha: Alpha.standard,
                        ),
                        width: BorderWidth.standard,
                      )
                    : null,
              ),
              child: SizedBox(
                width: size,
                height: size,
                child: Center(
                  child: Icon(
                    icon,
                    size: isCompact ? IconSize.small : IconSize.medium,
                    color: effectiveIconColor,
                    semanticLabel: tooltip,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text button for dialog actions, replacing raw [TextButton].
///
/// Wraps [AdaptiveButton] with [ZainoButtonStyles.ghost] for the
/// default style or uses primary/destructive colors for emphasis.
class ZainoTextButton extends StatelessWidget {
  /// The button label text.
  final String text;

  /// Called when the button is tapped.
  final VoidCallback? onPressed;

  /// Whether to use destructive (error) coloring.
  final bool isDestructive;

  /// Whether to use primary coloring for emphasis.
  final bool isPrimary;

  /// Creates a text button styled for dialog actions.
  const ZainoTextButton({
    super.key,
    required this.text,
    this.onPressed,
    this.isDestructive = false,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    final styles = context.zainoButtonStyles;
    final Color textColor;
    if (isDestructive) {
      textColor = styles.destructive().background;
    } else if (isPrimary) {
      textColor = styles.primary().background;
    } else {
      textColor = styles.ghost().foreground;
    }

    return AdaptiveButton(
      onPressed: onPressed != null
          ? () {
              ZainoHaptics.trigger(
                isDestructive ? HapticType.warning : HapticType.light,
              );
              onPressed!();
            }
          : null,
      enabled: onPressed != null,
      label: text,
      style: AdaptiveButtonStyle.plain,
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.md,
        vertical: Spacing.sm,
      ),
      textColor: textColor,
      labelStyle: AppTypography.standard.copyWith(
        color: textColor,
        fontWeight: isPrimary || isDestructive
            ? FontWeight.w600
            : FontWeight.normal,
      ),
    );
  }
}

class ZainoLoadingIndicator extends StatelessWidget {
  final String? message;
  final double size;
  final bool isCompact;

  const ZainoLoadingIndicator({
    super.key,
    this.message,
    this.size = 24,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: context.usesCupertinoChrome
              ? CupertinoActivityIndicator(radius: size / 2)
              : CircularProgressIndicator(
                  strokeWidth: isCompact ? 2 : 3,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    context.zainoTheme.buttonPrimary,
                  ),
                ),
        ),
        if (message != null) ...[
          SizedBox(height: isCompact ? Spacing.sm : Spacing.md),
          Text(
            message!,
            style: AppTypography.standard.copyWith(
              color: context.zainoTheme.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

class ZainoEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final bool isCompact;

  const ZainoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(isCompact ? Spacing.md : Spacing.lg),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: isCompact ? IconSize.xxl : IconSize.xxl + Spacing.md,
                height: isCompact ? IconSize.xxl : IconSize.xxl + Spacing.md,
                decoration: BoxDecoration(
                  color: context.zainoTheme.surfaceBackground,
                  borderRadius: BorderRadius.circular(AppBorderRadius.circular),
                ),
                child: Icon(
                  icon,
                  size: isCompact ? IconSize.xl : TouchTarget.minimum,
                  color: context.zainoTheme.iconSecondary,
                ),
              ),
              SizedBox(height: isCompact ? Spacing.sm : Spacing.md),
              Text(
                title,
                style: AppTypography.headlineSmallStyle.copyWith(
                  color: context.zainoTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              if (message.isNotEmpty) ...[
                const SizedBox(height: Spacing.sm),
                Text(
                  message,
                  style: AppTypography.standard.copyWith(
                    color: context.zainoTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: isCompact ? 2 : null,
                  overflow: isCompact ? TextOverflow.ellipsis : null,
                ),
              ],
              if (action != null) ...[
                SizedBox(height: isCompact ? Spacing.md : Spacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ZainoAvatar extends StatelessWidget {
  final double size;
  final IconData? icon;
  final String? text;
  final bool isCompact;

  const ZainoAvatar({
    super.key,
    this.size = 32,
    this.icon,
    this.text,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    return BrandService.createBrandAvatar(
      size: isCompact ? size * 0.8 : size,
      fallbackText: text,
      context: context,
    );
  }
}

class ZainoBadge extends StatelessWidget {
  final String text;
  final Color? backgroundColor;
  final Color? textColor;
  final bool isCompact;
  // Optional text behavior controls for truncation/wrapping
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  const ZainoBadge({
    super.key,
    required this.text,
    this.backgroundColor,
    this.textColor,
    this.isCompact = false,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? Spacing.sm : Spacing.md,
        vertical: isCompact ? Spacing.xs : Spacing.sm,
      ),
      decoration: BoxDecoration(
        color:
            backgroundColor ??
            context.zainoTheme.buttonPrimary.withValues(
              alpha: Alpha.badgeBackground,
            ),
        borderRadius: BorderRadius.circular(AppBorderRadius.badge),
      ),
      child: Text(
        text,
        style: AppTypography.small.copyWith(
          color: textColor ?? context.zainoTheme.buttonPrimary,
          fontWeight: FontWeight.w600,
        ),
        maxLines: maxLines,
        overflow: overflow,
        softWrap: softWrap,
      ),
    );
  }
}

class ZainoChip extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool isSelected;
  final IconData? icon;
  final bool isCompact;

  const ZainoChip({
    super.key,
    required this.label,
    this.onTap,
    this.isSelected = false,
    this.icon,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? Spacing.sm : Spacing.md,
        vertical: isCompact ? Spacing.xs : Spacing.sm,
      ),
      decoration: BoxDecoration(
        color: isSelected
            ? context.zainoTheme.buttonPrimary.withValues(
                alpha: Alpha.highlight,
              )
            : context.zainoTheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppBorderRadius.chip),
        border: Border.all(
          color: isSelected
              ? context.zainoTheme.buttonPrimary.withValues(
                  alpha: Alpha.standard,
                )
              : context.zainoTheme.cardBorder,
          width: BorderWidth.standard,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: isCompact ? IconSize.xs : IconSize.small,
              color: isSelected
                  ? context.zainoTheme.buttonPrimary
                  : context.zainoTheme.iconSecondary,
            ),
            SizedBox(width: Spacing.iconSpacing),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.small.copyWith(
                color: isSelected
                    ? context.zainoTheme.buttonPrimary
                    : context.zainoTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    // The pill keeps its height; the area that takes the tap grows to the
    // minimum touch target around it. The passthrough fit hands the chip the
    // same width constraints as before, so a chip filling an Expanded still
    // fills it and one in a Wrap still hugs its label.
    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.passthrough,
          children: [
            const SizedBox(height: TouchTarget.minimum),
            chip,
          ],
        ),
      ),
    );
  }
}

class ZainoDivider extends StatelessWidget {
  final bool isCompact;
  final Color? color;

  const ZainoDivider({super.key, this.isCompact = false, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: BorderWidth.standard,
      color: color ?? context.zainoTheme.dividerColor,
      margin: EdgeInsets.symmetric(
        vertical: isCompact ? Spacing.sm : Spacing.md,
      ),
    );
  }
}

class ZainoSpacer extends StatelessWidget {
  final double height;
  final bool isCompact;

  const ZainoSpacer({super.key, this.height = 16, this.isCompact = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: isCompact ? height * 0.5 : height);
  }
}

/// Enhanced section header with better typography
class ZainoSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? action;
  final bool isCompact;

  const ZainoSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? Spacing.md : Spacing.pagePadding,
        vertical: isCompact ? Spacing.sm : Spacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.headlineSmallStyle.copyWith(
                    color: context.zainoTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null) ...[
                  SizedBox(height: Spacing.textSpacing),
                  Text(
                    subtitle!,
                    style: AppTypography.standard.copyWith(
                      color: context.zainoTheme.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[SizedBox(width: Spacing.md), action!],
        ],
      ),
    );
  }
}

/// Enhanced list item with better consistency
class ZainoListItem extends StatelessWidget {
  final Widget leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool isSelected;
  final bool isCompact;

  const ZainoListItem({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.isSelected = false,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(
          isCompact ? Spacing.sm : Spacing.listItemPadding,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? context.zainoTheme.buttonPrimary.withValues(
                  alpha: Alpha.highlight,
                )
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppBorderRadius.standard),
        ),
        child: Row(
          children: [
            leading,
            SizedBox(width: isCompact ? Spacing.sm : Spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  if (subtitle != null) ...[
                    SizedBox(height: Spacing.textSpacing),
                    subtitle!,
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: isCompact ? Spacing.sm : Spacing.md),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
