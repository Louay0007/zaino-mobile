import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';
import 'package:zaino_core/navigation/routes.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/theme/theme_extensions.dart';
import '../../../shared/utils/external_link_launcher.dart';
import '../../../shared/widgets/utility_components.dart';

/// Sign in with a device code.
///
/// WHY A DEVICE FLOW RATHER THAN A PASSWORD FORM: the app never sees a
/// password, and the gateway key is minted inside an authenticated browser
/// session on the portal — the same flow the desktop app and `opencode` use.
/// A password form here would mean this app holds credentials it cannot use
/// for anything except asking for a key, which is a strictly worse deal for
/// the person signing in.
///
/// The screen is honest about state because the flow has real waiting in it:
/// issuing a code, showing it, waiting for approval, and a countdown before
/// the code dies. A spinner over all of that is how people end up opening a
/// second tab and wondering which one worked.
class ZainoGatewaySignInPage extends ConsumerStatefulWidget {
  const ZainoGatewaySignInPage({super.key, this.startOnMount = true});

  /// Whether mounting starts a device authorization.
  ///
  /// False is a rendering-only seam for widget tests: the flow opens a real
  /// network request with a connect timeout, and a test that asserts the copy
  /// on this screen should not have to stand up a gateway to do it.
  final bool startOnMount;

  @override
  ConsumerState<ZainoGatewaySignInPage> createState() =>
      _ZainoGatewaySignInPageState();
}

class _ZainoGatewaySignInPageState
    extends ConsumerState<ZainoGatewaySignInPage> {
  CancelToken? _cancelToken;
  ZainoDeviceAuthorization? _authorization;
  DateTime? _expiresAt;
  ZainoDeviceFlowError? _error;
  String? _errorMessage;
  bool _starting = false;
  bool _polling = false;
  Timer? _ticker;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    // Start on the first frame so a rebuild cannot kick off a second flow.
    if (widget.startOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting || _polling) return;
    // Cancelling an earlier attempt releases its poll timer synchronously, so
    // a retry cannot race the previous loop or leave one waiting.
    _cancelToken?.cancel();
    _ticker?.cancel();
    final cancelToken = CancelToken();
    setState(() {
      _starting = true;
      _polling = false;
      _authorization = null;
      _expiresAt = null;
      _error = null;
      _errorMessage = null;
      _cancelToken = cancelToken;
    });

    final client = ref.read(zainoGatewayClientProvider);
    try {
      final authorization = await client.requestDeviceAuthorization();
      if (!mounted) return;
      setState(() {
        _authorization = authorization;
        _expiresAt = authorization.expiresAtFrom(DateTime.now());
        _starting = false;
        _polling = true;
      });
      _startTicker();
      // Poll THE code on screen. `runDeviceFlow` would request a second
      // authorization of its own and poll that one instead — the person then
      // approves the visible code, the app waits forever on the invisible
      // one, and the portal mints a key nobody collects. The two codes are
      // distinct rows, so this is not a race: it is simply the wrong code.
      final result = await client.pollDeviceFlow(
        authorization,
        cancelToken: cancelToken,
      );
      if (!mounted) return;
      await _handleResult(result);
    } on ZainoGatewayException catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _polling = false;
        _errorMessage = error.message;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _polling = false;
        _errorMessage = error.message;
      });
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      final expiresAt = _expiresAt;
      if (!mounted || expiresAt == null) {
        timer.cancel();
        return;
      }
      final remaining = expiresAt.difference(DateTime.now());
      setState(() {
        _remaining = remaining.isNegative ? Duration.zero : remaining;
      });
      if (remaining.isNegative) {
        timer.cancel();
        _ticker = null;
        if (_polling) {
          setState(() {
            _polling = false;
            _error = ZainoDeviceFlowError.expiredToken;
          });
        }
      }
    });
  }

  Future<void> _handleResult(ZainoDeviceTokenResult result) async {
    switch (result) {
      case ZainoDeviceTokenGranted(
        :final apiKey,
        :final userEmail,
        :final organizationName,
      ):
        _ticker?.cancel();
        await ref
            .read(zainoGatewayAccountProvider.notifier)
            .adopt(
              ZainoGatewayAccount(
                apiKey: apiKey,
                email: userEmail,
                organizationName: organizationName,
                signedInAt: DateTime.now(),
                avatarImage: result.userAvatarImage,
                name: result.userName,
              ),
            );
        if (!mounted) return;
        // Refresh the wall before landing in chat so the composer renders
        // real numbers on its first frame rather than an empty meter that
        // fills in a second later.
        unawaited(ref.read(zainoGatewayUsageProvider.notifier).refresh());
        context.go(Routes.chat);
      case ZainoDeviceTokenFailed(:final error, :final message):
        _ticker?.cancel();
        if (!mounted) return;
        setState(() {
          _polling = false;
          _error = error;
          _errorMessage = message;
        });
      case ZainoDeviceTokenPending():
        // runDeviceFlow only returns terminal outcomes; treat anything else
        // as a restart rather than leaving a dead screen.
        if (!mounted) return;
        setState(() => _polling = false);
    }
  }

  Future<void> _openApproval() async {
    final authorization = _authorization;
    if (authorization == null) return;
    await launchExternalLink(
      authorization.verificationUrl,
      scope: 'zaino-sign-in',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final authorization = _authorization;

    // This screen is the app's entry point, so there is usually nothing behind
    // it. The scaffold draws a back arrow whenever one is described, and an
    // arrow that pops nothing at the one screen a new install can reach is a
    // promise the app cannot keep — it is offered only when this page was
    // really pushed on top of something.
    return UtilityPageScaffold.auth(
      title: l10n.zainoSignInTitle,
      backNavigation: Navigator.of(context).canPop()
          ? UtilityBackNavigation(
              label: l10n.back,
              buttonKey: const ValueKey<String>('zaino-gateway-sign-in-back'),
              onPressed: () {
                final navigator = Navigator.of(context);
                if (navigator.canPop()) navigator.pop();
              },
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.zainoSignInIntro,
            style: AppTypography.bodyMediumStyle.copyWith(
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: Spacing.xl),
          if (_starting)
            const _SignInProgress(label: 'Preparing a sign-in code…')
          else if (authorization != null)
            _DeviceCodeCard(
              userCode: authorization.userCode,
              remaining: _remaining,
              polling: _polling,
              onOpenApproval: _openApproval,
              onRetry: _start,
            )
          else if (_polling)
            const _SignInProgress(label: 'Waiting for approval…'),
          if (_error != null || _errorMessage != null) ...[
            const SizedBox(height: Spacing.lg),
            _SignInError(
              error: _error,
              message: _errorMessage,
              onRetry: _start,
            ),
          ],
          if (_authorization == null && !_starting && !_polling) ...[
            const SizedBox(height: Spacing.lg),
            Text(
              l10n.zainoSignInFootnote,
              style: AppTypography.captionStyle.copyWith(
                color: theme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SignInProgress extends StatelessWidget {
  const _SignInProgress({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = context.zainoTheme;
    return Row(
      children: [
        SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: theme.buttonPrimary,
          ),
        ),
        const SizedBox(width: Spacing.md),
        Expanded(
          child: Text(
            label,
            style: AppTypography.bodyMediumStyle.copyWith(
              color: theme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// The code, the countdown, and the one action that finishes the flow.
///
/// The code is rendered in a monospaced, letter-spaced style on purpose: it is
/// transferred BY EYE to another screen, and a proportional font makes
/// `I`/`l`/`1` guesswork. The portal's alphabet omits those already; the
/// styling must not undo that.
class _DeviceCodeCard extends StatelessWidget {
  const _DeviceCodeCard({
    required this.userCode,
    required this.remaining,
    required this.polling,
    required this.onOpenApproval,
    required this.onRetry,
  });

  final String userCode;
  final Duration remaining;
  final bool polling;
  final Future<void> Function() onOpenApproval;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;
    final expired = remaining == Duration.zero;

    return Container(
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: theme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppBorderRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.zainoSignInCodeLabel,
            style: AppTypography.captionStyle.copyWith(
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: Spacing.sm),
          SelectableText(
            userCode,
            style: AppTypography.titleLargeStyle.copyWith(
              color: theme.textPrimary,
              fontFamily: 'monospace',
              fontFamilyFallback: const <String>['Menlo', 'Courier'],
              letterSpacing: 6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Spacing.md),
          Text(
            expired
                ? l10n.zainoSignInCodeExpired
                : l10n.zainoSignInCodeExpiresIn(_formatRemaining(remaining)),
            style: AppTypography.captionStyle.copyWith(
              color: expired ? theme.error : theme.textSecondary,
            ),
          ),
          const SizedBox(height: Spacing.lg),
          if (expired)
            _PrimaryButton(label: l10n.zainoSignInStartOver, onPressed: onRetry)
          else
            _PrimaryButton(
              label: l10n.zainoSignInOpenPortal,
              onPressed: onOpenApproval,
            ),
          if (polling) ...[
            const SizedBox(height: Spacing.md),
            Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.buttonPrimary,
                  ),
                ),
                const SizedBox(width: Spacing.sm),
                Expanded(
                  child: Text(
                    l10n.zainoSignInWaiting,
                    style: AppTypography.captionStyle.copyWith(
                      color: theme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _formatRemaining(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class _SignInError extends StatelessWidget {
  const _SignInError({
    required this.error,
    required this.message,
    required this.onRetry,
  });

  final ZainoDeviceFlowError? error;
  final String? message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.zainoTheme;

    // Branch on the outcome, not on the string: the app has better copy for
    // three of these than the server can (it knows what to do next), and the
    // server's sentence is used only when it has something the app cannot say.
    final copy = switch (error) {
      ZainoDeviceFlowError.paymentRequired => l10n.zainoSignInNeedsPlan,
      ZainoDeviceFlowError.accessDenied => l10n.zainoSignInDenied,
      ZainoDeviceFlowError.expiredToken => l10n.zainoSignInExpired,
      _ => message ?? l10n.zainoSignInFailed,
    };

    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: theme.errorBackground,
        borderRadius: BorderRadius.circular(AppBorderRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy,
            style: AppTypography.bodySmallStyle.copyWith(color: theme.error),
          ),
          const SizedBox(height: Spacing.sm),
          _TextButton(label: l10n.zainoSignInTryAgain, onPressed: onRetry),
        ],
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onPressed});

  final String label;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = context.zainoTheme;
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: theme.buttonPrimary,
        borderRadius: BorderRadius.circular(AppBorderRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppBorderRadius.md),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.md),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMediumStyle.copyWith(
                color: theme.buttonPrimaryText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.onPressed});

  final String label;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = context.zainoTheme;
    return InkWell(
      onTap: onPressed,
      child: Text(
        label,
        style: AppTypography.bodySmallStyle.copyWith(
          color: theme.buttonPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
