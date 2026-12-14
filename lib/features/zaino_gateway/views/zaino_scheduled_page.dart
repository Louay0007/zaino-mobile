import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/theme/theme_extensions.dart';
import '../../../shared/utils/ui_utils.dart';
import '../../../shared/widgets/themed_dialogs.dart';
import '../../../shared/widgets/zaino_components.dart';
import '../../profile/widgets/customization_tile.dart';
import '../../profile/widgets/settings_page_scaffold.dart';
import '../../../shared/widgets/utility_components.dart';

/// Portal scheduled prompts for a gateway account: the same rows the web
/// Settings shows, run by the portal's own scheduler against the plan
/// wallet. Local automations (Open WebUI) are a different feature and
/// stay behind their own gate.
class ZainoScheduledPage extends ConsumerStatefulWidget {
  const ZainoScheduledPage({super.key});

  @override
  ConsumerState<ZainoScheduledPage> createState() => _ZainoScheduledPageState();
}

class _ZainoScheduledPageState extends ConsumerState<ZainoScheduledPage> {
  List<ZainoPortalSchedule> _schedules = const <ZainoPortalSchedule>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final account = ref.read(zainoGatewayAccountProvider).value;
    if (account == null) {
      if (mounted) {
        setState(() {
          _schedules = const <ZainoPortalSchedule>[];
          _loading = false;
        });
      }
      return;
    }
    try {
      final schedules = await ref
          .read(zainoGatewayClientProvider)
          .listPortalSchedules(apiKey: account.apiKey);
      if (!mounted) return;
      setState(() {
        _schedules = schedules;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppLocalizations.of(context)!.errorMessage;
      });
    }
  }

  String? get _apiKey => ref.read(zainoGatewayAccountProvider).value?.apiKey;

  Future<void> _toggle(ZainoPortalSchedule schedule) async {
    final apiKey = _apiKey;
    if (apiKey == null) return;
    try {
      await ref
          .read(zainoGatewayClientProvider)
          .patchPortalSchedule(
            apiKey: apiKey,
            scheduleId: schedule.id,
            patch: <String, Object?>{'enabled': !schedule.enabled},
          );
      await _load();
    } catch (_) {
      if (mounted) {
        UiUtils.showMessage(
          context,
          AppLocalizations.of(context)!.errorMessage,
        );
      }
    }
  }

  Future<void> _runNow(ZainoPortalSchedule schedule) async {
    final apiKey = _apiKey;
    if (apiKey == null) return;
    try {
      await ref
          .read(zainoGatewayClientProvider)
          .runPortalSchedule(apiKey: apiKey, scheduleId: schedule.id);
      await _load();
    } catch (_) {
      if (mounted) {
        UiUtils.showMessage(
          context,
          AppLocalizations.of(context)!.errorMessage,
        );
      }
    }
  }

  Future<void> _delete(ZainoPortalSchedule schedule) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await ThemedDialogs.confirm(
      context,
      title: l10n.delete,
      message: schedule.title.isNotEmpty ? schedule.title : schedule.prompt,
      confirmText: l10n.delete,
      isDestructive: true,
    );
    if (!confirmed) return;
    final apiKey = _apiKey;
    if (apiKey == null) return;
    try {
      await ref
          .read(zainoGatewayClientProvider)
          .deletePortalSchedule(apiKey: apiKey, scheduleId: schedule.id);
      await _load();
    } catch (_) {
      if (mounted) UiUtils.showMessage(context, l10n.errorMessage);
    }
  }

  Future<void> _create() async {
    final l10n = AppLocalizations.of(context)!;
    final promptController = TextEditingController();
    var alias = 'smart';
    var everyMinutes = 1440;
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.zainoScheduleNew),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: promptController,
                autofocus: true,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: l10n.zainoSchedulePromptHint,
                ),
              ),
              const SizedBox(height: Spacing.md),
              Wrap(
                spacing: Spacing.xs,
                children: [
                  for (final option in kZainoTierAliases)
                    ChoiceChip(
                      label: Text(zainoAliasMeta(option).label),
                      selected: alias == option,
                      onSelected: (_) => setDialogState(() => alias = option),
                    ),
                ],
              ),
              const SizedBox(height: Spacing.sm),
              Wrap(
                spacing: Spacing.xs,
                children: [
                  for (final option in const <int>[15, 60, 360, 1440, 10080])
                    ChoiceChip(
                      label: Text(_intervalLabel(option)),
                      selected: everyMinutes == option,
                      onSelected: (_) =>
                          setDialogState(() => everyMinutes = option),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.zainoScheduleNew),
            ),
          ],
        ),
      ),
    );
    final prompt = promptController.text.trim();
    promptController.dispose();
    final apiKey = _apiKey;
    if (created != true || prompt.isEmpty || apiKey == null) return;
    try {
      await ref
          .read(zainoGatewayClientProvider)
          .createPortalSchedule(
            apiKey: apiKey,
            prompt: prompt,
            everyMinutes: everyMinutes,
            alias: alias,
          );
      await _load();
    } catch (_) {
      if (mounted) UiUtils.showMessage(context, l10n.errorMessage);
    }
  }

  String _intervalLabel(int minutes) {
    if (minutes < 60) return '${minutes}m';
    if (minutes < 1440) return '${minutes ~/ 60}h';
    if (minutes < 10080) return '${minutes ~/ 1440}d';
    return '${minutes ~/ 10080}w';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    return UtilityPageScaffold.settings(
      title: l10n.scheduledTasksTitle,
      children: [
        InsetGroupedList(
          children: [
            CustomizationTile(
              leading: SettingsIconBadge(
                icon: UiUtils.platformIcon(
                  ios: CupertinoIcons.add_circled,
                  android: Icons.add_circle_outline,
                ),
                color: theme.buttonPrimary,
              ),
              title: l10n.zainoScheduleNew,
              subtitle: l10n.zainoSchedulePromptHint,
              showChevron: false,
              onTap: _create,
            ),
          ],
        ),
        const SizedBox(height: Spacing.lg),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Spacing.lg),
            child: Center(child: ZainoLoadingIndicator()),
          )
        else if (_error != null)
          Text(
            _error!,
            style: AppTypography.bodyMediumStyle.copyWith(
              color: theme.textSecondary,
            ),
          )
        else if (_schedules.isEmpty)
          Text(
            l10n.noMemoriesSaved,
            style: AppTypography.bodyMediumStyle.copyWith(
              color: theme.textSecondary,
            ),
          )
        else
          InsetGroupedList(
            children: [
              for (var i = 0; i < _schedules.length; i++) ...[
                _scheduleTile(context, _schedules[i]),
                if (i != _schedules.length - 1)
                  const SizedBox(height: Spacing.xs),
              ],
            ],
          ),
      ],
    );
  }

  Widget _scheduleTile(BuildContext context, ZainoPortalSchedule schedule) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final next = schedule.nextRunAt;
    final subtitleParts = <String>[
      zainoAliasMeta(schedule.alias).label,
      _intervalLabel(schedule.everyMinutes),
      if (next != null) DateFormat.yMMMd().add_jm().format(next),
    ];
    return CustomizationTile(
      leading: SettingsIconBadge(
        icon: Icons.schedule_rounded,
        color: theme.buttonPrimary,
      ),
      title: schedule.title.isNotEmpty ? schedule.title : schedule.prompt,
      subtitle: subtitleParts.join(' · '),
      toggled: schedule.enabled,
      onTap: () => _toggle(schedule),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ZainoIconButton(
            tooltip: l10n.zainoScheduleRunNow,
            onPressed: () => _runNow(schedule),
            icon: UiUtils.platformIcon(
              ios: CupertinoIcons.play_fill,
              android: Icons.play_arrow_rounded,
            ),
            iconColor: theme.buttonPrimary,
          ),
          ZainoIconButton(
            tooltip: l10n.delete,
            onPressed: () => _delete(schedule),
            icon: UiUtils.platformIcon(
              ios: CupertinoIcons.delete_simple,
              android: Icons.delete_outline,
            ),
            iconColor: theme.error,
          ),
        ],
      ),
    );
  }
}
