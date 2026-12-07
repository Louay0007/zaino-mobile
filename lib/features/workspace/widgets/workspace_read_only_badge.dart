import 'package:zaino/shared/widgets/platform_ui/platform_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:zaino/l10n/app_localizations.dart';
import 'package:zaino/shared/theme/theme_extensions.dart';
import 'package:zaino/shared/widgets/zaino_components.dart';

/// Compact badge that marks a workspace resource as read-only.
///
/// Rendered by editors and access sheets whenever the active session lacks
/// write permission for the resource. Carries a semantics label so the state
/// is announced to assistive technology.
class WorkspaceReadOnlyBadge extends StatelessWidget {
  const WorkspaceReadOnlyBadge({super.key, this.compact = false});

  /// When true, drops the text label and renders only the lock glyph. Used in
  /// tight toolbars where a full pill would crowd other actions.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final label = l10n.workspaceReadOnlyBadge;

    return AdaptiveTooltip(
      message: l10n.workspaceReadOnlyExplanation,
      child: Semantics(
        label: '$label. ${l10n.workspaceReadOnlyExplanation}',
        readOnly: true,
        container: true,
        child: compact
            ? Container(
                key: const Key('workspace-read-only-badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.xs,
                  vertical: Spacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: theme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppBorderRadius.badge),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Icon(
                  Icons.lock_outline,
                  size: IconSize.small,
                  color: theme.iconSecondary,
                ),
              )
            : ZainoBadge(
                key: const Key('workspace-read-only-badge'),
                text: label,
                isCompact: true,
                backgroundColor: theme.surfaceContainerHighest,
                textColor: theme.textSecondary,
              ),
      ),
    );
  }
}
