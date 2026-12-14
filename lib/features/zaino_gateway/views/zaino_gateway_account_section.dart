import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/navigation/routes.dart';

import '../../../shared/utils/external_link_launcher.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/theme/theme_extensions.dart';
import '../../../shared/widgets/utility_components.dart';

/// The account surface: who is signed in, what the plan is, how much of each
/// tier is left, and the one destructive action.
///
/// WHY THIS IS A SECTION AND NOT A DASHBOARD: the composer already shows a
/// per-alias meter, and duplicating it here would create two places that can
/// disagree about the same number. This page answers the questions you ask
/// once a week — "which plan am I on", "when does it reset", "sign out" —
/// while the composer answers the one you ask every message.
class ZainoGatewayAccountSection extends ConsumerWidget {
  const ZainoGatewayAccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final account = ref.watch(zainoGatewayAccountProvider);
    final usage = ref.watch(zainoGatewayUsageProvider);

    return account.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (value) {
        if (value == null) return const SizedBox.shrink();
        final history = ref.watch(zainoUsageHistoryProvider).value;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InsetGroupedList(
              title: l10n.zainoGatewaySectionTitle,
              children: [
                _AccountRow(account: value),
                ..._quotaRows(context, ref, l10n, usage.value),
                _InfoRow(
                  label: l10n.scheduledTasksTitle,
                  value: '',
                  onTap: () =>
                      context.pushNamed(RouteNames.zainoScheduledTasks),
                ),
                _InfoRow(
                  label: l10n.zainoApiKeys,
                  value: '',
                  onTap: () => _openPortalPage(context, ref, '/dashboard/keys'),
                ),
                _SignOutRow(onTap: () => _confirmSignOut(context, ref)),
                _DeleteAccountRow(
                  onTap: () => _confirmDeleteAccount(context, ref),
                ),
              ],
            ),
            if (history != null && history.any((d) => d.total > 0)) ...[
              const SizedBox(height: Spacing.lg),
              _UsageHistoryList(days: history),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _quotaRows(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    ZainoGatewayUsage? usage,
  ) {
    if (usage == null || usage.models.isEmpty) {
      return <Widget>[
        _InfoRow(
          label: l10n.zainoUsageUnavailable,
          value: '',
          onTap: () => ref.read(zainoGatewayUsageProvider.notifier).refresh(),
        ),
      ];
    }
    return <Widget>[
      for (final alias in usage.models)
        _QuotaRow(
          alias: alias,
          usage: usage,
          // Aliases outside the three this build has copy for still render:
          // the gateway may add a tier before the app ships, and hiding it
          // would look like a missing plan rather than a new one.
          label: zainoAliasMeta(alias).label,
        ),
    ];
  }

  Future<void> _openPortalPage(
    BuildContext context,
    WidgetRef ref,
    String path,
  ) async {
    final base = ref.read(zainoGatewayEndpointProvider).portalBaseUrl;
    await launchExternalLink('$base$path', scope: 'gateway-account');
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.zainoSignOutConfirmTitle),
        content: Text(l10n.zainoSignOutConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.zainoSignOut,
              style: TextStyle(color: theme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(zainoGatewayAccountProvider.notifier).signOut();
    if (context.mounted) context.go(Routes.zainoSignIn);
  }

  /// Two-step, irreversible, and honest about what it destroys.
  ///
  /// WHY A SECOND DIALOG AND NOT JUST A RED BUTTON: this is the only action in
  /// the app that cannot be undone and that also ends billing-adjacent state.
  /// The first dialog explains the consequences and offers the web fallback;
  /// the second is the actual commit, so a mis-tap on a settings row cannot
  /// delete an account. Store reviewers look for exactly this: a discoverable
  /// path, a clear warning, and a confirmation.
  Future<void> _confirmDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;

    final acknowledged = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.zainoDeleteAccountConfirmTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.zainoDeleteAccountConfirmBody),
            const SizedBox(height: Spacing.md),
            Text(
              l10n.zainoDeleteAccountSubscriptionWarning,
              style: AppTypography.bodySmallStyle.copyWith(
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: Spacing.md),
            // The web path is required by Google Play and is also the honest
            // answer for someone who cannot finish here (offline, revoked key).
            Text(
              l10n.zainoDeleteAccountWebHint(kZainoAccountDeletionUrl),
              style: AppTypography.captionStyle.copyWith(
                color: theme.textTertiary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.zainoDeleteAccountConfirmAction,
              style: TextStyle(color: theme.error),
            ),
          ),
        ],
      ),
    );
    if (acknowledged != true || !context.mounted) return;

    // The commit step. Kept as a second dialog so the destructive button is
    // never the one under the finger that opened the row.
    final committed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.zainoDeleteAccountConfirmTitle),
        content: Text(l10n.zainoDeleteAccountConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.zainoDeleteAccountConfirmAction,
              style: TextStyle(color: theme.error),
            ),
          ),
        ],
      ),
    );
    if (committed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = context;
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.zainoDeleteAccountInProgress)),
    );
    try {
      await ref.read(zainoGatewayAccountProvider.notifier).deleteAccount();
      messenger.hideCurrentSnackBar();
      if (navigator.mounted) navigator.go(Routes.zainoSignIn);
    } catch (_) {
      // The session is intentionally left intact on failure so the person can
      // retry; the message points at the web fallback for the case where the
      // key itself is the problem.
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.zainoDeleteAccountFailed)),
      );
    }
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account});

  final ZainoGatewayAccount account;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final identity =
        account.name ??
        account.email ??
        account.organizationName ??
        account.maskedKey;
    final plan = account.planCode;
    return _InfoRow(
      label: l10n.zainoSignedInAs(identity),
      // The masked key is the only part of a credential that may be shown: it
      // confirms WHICH key this device holds without being usable.
      value: plan == null
          ? account.maskedKey
          : '${plan.toUpperCase()} · ${account.maskedKey}',
      valueColor: theme.textSecondary,
    );
  }
}

class _QuotaRow extends StatelessWidget {
  const _QuotaRow({
    required this.alias,
    required this.usage,
    required this.label,
  });

  final String alias;
  final ZainoGatewayUsage usage;
  final String label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final exhausted = usage.isExhausted(alias);
    final fraction = usage.fractionUsedFor(alias);
    final limit = usage.limitFor(alias);
    final used = usage.usedFor(alias);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.md,
        vertical: Spacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.bodyMediumStyle.copyWith(
                    color: theme.textPrimary,
                  ),
                ),
              ),
              Text(
                limit == null || limit <= 0
                    ? '∞'
                    : '${_compact(used)} / ${_compact(limit)}',
                style: AppTypography.captionStyle.copyWith(
                  color: exhausted ? theme.error : theme.textSecondary,
                ),
              ),
            ],
          ),
          if (fraction != null) ...[
            const SizedBox(height: Spacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppBorderRadius.sm),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 4,
                backgroundColor: theme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(
                  exhausted ? theme.error : theme.buttonPrimary,
                ),
              ),
            ),
          ],
          if (exhausted) ...[
            const SizedBox(height: Spacing.xs),
            Text(
              l10n.zainoQuotaWallBody,
              style: AppTypography.captionStyle.copyWith(color: theme.error),
            ),
          ],
        ],
      ),
    );
  }

  static String compact(int value) => _compact(value);

  /// 100,000,000 is the daily budget, so a raw number is unreadable at a
  /// glance and a percentage hides how close "99%" is to the wall.
  static String _compact(int value) {
    if (value >= 1000000) {
      final millions = value / 1000000;
      return '${millions.toStringAsFixed(millions >= 100 ? 0 : 1)}M';
    }
    if (value >= 1000) {
      final thousands = value / 1000;
      return '${thousands.toStringAsFixed(thousands >= 100 ? 0 : 1)}k';
    }
    return '$value';
  }
}

/// Last-14-days token usage, newest first — the chart the web dashboard
/// shows, as plain rows at phone size.
class _UsageHistoryList extends StatelessWidget {
  const _UsageHistoryList({required this.days});

  final List<ZainoUsageDay> days;

  @override
  Widget build(BuildContext context) {
    final theme = context.zainoTheme;
    final recent = <ZainoUsageDay>[
      for (final day in days.reversed)
        if (day.total > 0) day,
    ].take(7).toList(growable: false);
    if (recent.isEmpty) return const SizedBox.shrink();
    final maxTotal = recent.map((d) => d.total).reduce((a, b) => a > b ? a : b);
    final format = DateFormat.MMMd();
    return InsetGroupedList(
      title: AppLocalizations.of(context)!.zainoUsageHistoryTitle,
      children: [
        for (final day in recent)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.md,
              vertical: Spacing.sm,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text(
                    format.format(DateTime.parse(day.day)),
                    style: AppTypography.captionStyle.copyWith(
                      color: theme.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppBorderRadius.sm),
                    child: LinearProgressIndicator(
                      value: maxTotal <= 0 ? 0 : day.total / maxTotal,
                      minHeight: 6,
                      backgroundColor: theme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        theme.buttonPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.sm),
                Text(
                  _QuotaRow.compact(day.total),
                  style: AppTypography.captionStyle.copyWith(
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.zainoTheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.md,
        vertical: Spacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyMediumStyle.copyWith(
                color: theme.textPrimary,
              ),
            ),
          ),
          if (value.isNotEmpty)
            Text(
              value,
              style: AppTypography.captionStyle.copyWith(
                color: valueColor ?? theme.textSecondary,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

class _SignOutRow extends StatelessWidget {
  const _SignOutRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.md,
          vertical: Spacing.md,
        ),
        child: Text(
          l10n.zainoSignOut,
          style: AppTypography.bodyMediumStyle.copyWith(color: theme.error),
        ),
      ),
    );
  }
}

/// The account-deletion row.
///
/// Deliberately a separate row from sign-out rather than a menu item behind
/// it: App Store Guideline 5.1.1(v) and Google Play's User Data policy both
/// require deletion to be *discoverable*, and a reviewer who cannot find it
/// in one pass rejects the build. It sits last, in the same destructive
/// colour as sign-out, so it reads as the heavier of the two.
class _DeleteAccountRow extends StatelessWidget {
  const _DeleteAccountRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    return InkWell(
      key: const Key('zaino-delete-account-row'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.md,
          vertical: Spacing.md,
        ),
        child: Text(
          l10n.zainoDeleteAccount,
          style: AppTypography.bodyMediumStyle.copyWith(color: theme.error),
        ),
      ),
    );
  }
}
