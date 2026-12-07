import 'package:zaino/features/channels/widgets/channel_message_content.dart';
import 'package:zaino/shared/theme/app_theme.dart';
import 'package:zaino/shared/theme/theme_extensions.dart';
import 'package:zaino/shared/theme/tweakcn_themes.dart';
import 'package:zaino/shared/widgets/markdown/renderer/zaino_markdown_widget.dart';
import 'package:zaino/shared/widgets/markdown/renderer/markdown_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildHarness(Widget child) {
    return ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(TweakcnThemes.t3Chat),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets('passes channel content through the markdown renderer', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildHarness(
        const ChannelMessageContent(
          content: 'Hello **world** <@U:user-id|Tuna> [link](https://a.test)',
          stateScopeId: 'channel:message-id',
        ),
      ),
    );

    final markdown = tester.widget<ZainoMarkdownWidget>(
      find.byType(ZainoMarkdownWidget),
    );

    expect(
      markdown.data,
      'Hello **world** <@U:user-id|Tuna> [link](https://a.test)',
    );
    expect(markdown.stateScopeId, 'channel:message-id');
    expect(markdown.onLinkTap, isNotNull);
    expect(find.byType(SelectionArea), findsNothing);
    expect(find.textContaining('@Tuna', findRichText: true), findsOneWidget);

    final style = ZainoMarkdownStyle.fromTheme(
      tester.element(find.byType(ZainoMarkdownWidget)),
    );
    expect(style.body.fontSize, AppTypography.chatMessageStyle.fontSize);
  });
}
