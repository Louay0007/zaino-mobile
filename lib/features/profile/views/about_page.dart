import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/providers/host_ports.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/theme/theme_extensions.dart';
import '../../../shared/widgets/zaino_components.dart';
import '../../../shared/widgets/utility_components.dart';
import '../../../shared/services/app_package_info.dart';
import '../../../shared/utils/external_link_launcher.dart';

/// Where the published privacy policy lives.
///
/// Kept next to the deletion URL in `zaino_gateway_models.dart` so the app,
/// the store listing and the portal cannot drift apart: App Store Guideline
/// 5.1.1(i) requires the policy to be reachable from inside the app, and a
/// link to a page that moved is the same as no link.
const String kZainoPrivacyPolicyUrl = 'https://zaino-ai.com/privacy';

/// About: the display version and the company behind the app, nothing
/// else. There is no server to name in this build — the gateway is
/// Zaino's own, so the old server/release-notes/license rows are gone.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final packageInfoAsync = ref.watch(packageInfoProvider);

    return UtilityPageScaffold.settings(
      title: l10n.aboutApp,
      children: [
        packageInfoAsync.when(
          data: (_) => _buildAppCard(context, l10n),
          loading: () => _buildLoadingCard(context, title: l10n.appInformation),
          error: (_, _) => _buildMessageCard(
            context,
            title: l10n.appInformation,
            message: l10n.unableToLoadAppInfo,
          ),
        ),
        const SizedBox(height: Spacing.lg),
        _buildLegalCard(context, ref, l10n),
      ],
    );
  }

  Widget _buildLoadingCard(BuildContext context, {required String title}) {
    return InsetGroupedSection(
      title: title,
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: Spacing.lg),
        child: Center(child: ZainoLoadingIndicator()),
      ),
    );
  }

  Widget _buildAppCard(BuildContext context, AppLocalizations l10n) {
    final theme = context.zainoTheme;
    return InsetGroupedList(
      title: l10n.appInformation,
      children: [
        UtilityValueRow(label: l10n.appVersion, value: kZainoDisplayVersion),
        UtilityValueRow(label: l10n.companyNameLabel, value: kZainoCompanyName),
        UtilityRow(
          leading: Icon(
            Icons.email_outlined,
            size: IconSize.medium,
            color: theme.buttonPrimary,
          ),
          title: l10n.supportEmailLabel,
          subtitle: 'support@zaino-ai.com',
          showChevron: true,
          onTap: () => launchExternalLink(
            'mailto:support@zaino-ai.com',
            scope: 'about/support',
          ),
        ),
        UtilityRow(
          leading: Icon(
            Icons.description_outlined,
            size: IconSize.medium,
            color: theme.buttonPrimary,
          ),
          title: l10n.openSourceLicenses,
          showChevron: true,
          onTap: () =>
              showLicensePage(context: context, applicationName: 'Zaino AI'),
        ),
      ],
    );
  }

  /// The legal rows.
  ///
  /// App Store Guideline 5.1.1(i) requires the privacy policy to be reachable
  /// from inside the app, not only from the store listing. The deletion page
  /// is here for the same reason: a person who wants out should not have to
  /// remember a URL, and a reviewer checks that the path exists.
  Widget _buildLegalCard(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    final openUrl = ref.read(openExternalUrlProvider);
    return InsetGroupedList(
      title: l10n.legalSectionTitle,
      children: [
        UtilityRow(
          title: l10n.privacyPolicy,
          showChevron: true,
          onTap: () => openUrl.open(Uri.parse(kZainoPrivacyPolicyUrl)),
        ),
        UtilityRow(
          title: l10n.deleteAccountWebLink,
          showChevron: true,
          onTap: () => openUrl.open(Uri.parse(kZainoAccountDeletionUrl)),
        ),
      ],
    );
  }

  Widget _buildMessageCard(
    BuildContext context, {
    required String title,
    required String message,
  }) {
    return InsetGroupedSection(
      title: title,
      child: Text(
        message,
        style: AppTypography.bodyMediumStyle.copyWith(
          color: context.zainoTheme.textSecondary,
        ),
      ),
    );
  }
}
