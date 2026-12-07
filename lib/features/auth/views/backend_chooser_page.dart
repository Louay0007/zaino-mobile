import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:zaino_core/navigation/routes.dart';

/// The backend chooser, retired.
///
/// Zaino AI is a client for one backend — the Zaino Gateway — so "choose how
/// to connect" is no longer a question the app asks. The class stays because
/// [RouteNames.backendChooser] is referenced by the router, native sheets and
/// tests; the route now forwards straight to the gateway sign-in, and so does
/// this widget if anything renders it directly.
///
/// Do not add rows here. A second backend is a different product decision, and
/// the place to make it is onboarding, not a dead page.
class BackendChooserPage extends ConsumerWidget {
  const BackendChooserPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) context.go(Routes.zainoSignIn);
    });
    // A blank frame between the redirect and the sign-in page's first build.
    // Colored rather than themed so it cannot flash a wrong-scheme surface.
    return const ColoredBox(
      color: Color(0x00000000),
      child: SizedBox.expand(),
    );
  }
}
