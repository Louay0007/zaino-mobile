import 'package:checks/checks.dart';
import 'package:zaino_core/models/model.dart';
import 'package:zaino/l10n/app_localizations.dart';
import 'package:zaino/l10n/zaino_localizations.dart';
import 'package:zaino/shared/theme/app_theme.dart';
import 'package:zaino/shared/theme/tweakcn_themes.dart';
import 'package:zaino/shared/theme/theme_extensions.dart';
import 'package:zaino/shared/widgets/zaino_components.dart';
import 'package:zaino/shared/widgets/horizontal_overflow_fade.dart';
import 'package:zaino/shared/widgets/model_list_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _reasoningModel = Model(
  id: 'reasoning-model',
  name: 'Reasoning model',
  supportedParameters: ['reasoning'],
);

Future<ZainoThemeExtension> _pumpTile(
  WidgetTester tester, {
  required bool isSelected,
}) async {
  late ZainoThemeExtension theme;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(TweakcnThemes.zaino),
      localizationsDelegates: zainoLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            theme = context.zainoTheme;
            return ZainoCard(
              child: ModelListTile(
                model: _reasoningModel,
                isSelected: isSelected,
                onTap: () {},
              ),
            );
          },
        ),
      ),
    ),
  );
  return theme;
}

void main() {
  testWidgets('the metadata row keeps its trailing overflow cue', (
    tester,
  ) async {
    await _pumpTile(tester, isSelected: false);

    check(find.byType(HorizontalOverflowFade).evaluate()).length.equals(1);
  });

  testWidgets('a settled metadata row paints no fade', (tester) async {
    await _pumpTile(tester, isSelected: false);
    await tester.pump();

    // The cue is surface independent now, so the only thing that may paint it
    // is real trailing overflow. A row that fits must stay clean, whether the
    // cue would mask the row or paint a gradient over it.
    final fade = find.byType(HorizontalOverflowFade);
    check(
      find.descendant(of: fade, matching: find.byType(ShaderMask)).evaluate(),
    ).isEmpty();
    check(
      tester
          .widgetList<DecoratedBox>(
            find.descendant(of: fade, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .where((decoration) => decoration.gradient != null),
    ).isEmpty();
  });

  testWidgets('selection is a trailing checkmark, not a row fill', (
    tester,
  ) async {
    final theme = await _pumpTile(tester, isSelected: true);

    final tile = find.byType(ModelListTile);
    final containers = tester.widgetList<Container>(
      find.descendant(of: tile, matching: find.byType(Container)),
    );
    final rowBackgrounds = containers
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.color)
        .whereType<Color>();
    check(rowBackgrounds).not(
      (it) => it.contains(
        Color.alphaBlend(
          theme.buttonPrimary.withValues(alpha: 0.1),
          theme.cardBackground,
        ),
      ),
    );
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
  });

  testWidgets('gateway tiers show powered-by instead of tags', (tester) async {
    const gatewayModel = Model(
      id: 'direct-model',
      name: 'Fast',
      description: 'Quick answers, cheapest per token',
      isMultimodal: true,
      metadata: <String, dynamic>{
        'backend': 'direct',
        'profileId': 'zaino-gateway',
        'remoteModelId': 'fast',
        'tags': <String>['zaino', 'gateway'],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(TweakcnThemes.zaino),
        localizationsDelegates: zainoLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ModelListTile(
            model: gatewayModel,
            isSelected: true,
            onTap: () {},
            iconUrl: 'modellogo:zaino',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Quick answers, cheapest per token'), findsOneWidget);
    expect(find.text('Powered by Haiku 5.5'), findsOneWidget);
    // No source/capability chips on gateway rows.
    expect(find.text('GATEWAY'), findsNothing);
    expect(find.text('ZAINO'), findsNothing);
    expect(find.text('Multimodal'), findsNothing);
  });
}
