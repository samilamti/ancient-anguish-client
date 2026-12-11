import 'package:ancient_anguish_client/models/social_panel_state.dart';
import 'package:ancient_anguish_client/providers/kata_provider.dart';
import 'package:ancient_anguish_client/providers/local_features_provider.dart';
import 'package:ancient_anguish_client/providers/settings_provider.dart';
import 'package:ancient_anguish_client/providers/social_panel_provider.dart';
import 'package:ancient_anguish_client/ui/widgets/kata/kata_window.dart';
import 'package:ancient_anguish_client/ui/widgets/social/social_windows_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester tester,
      {bool local = true, Size size = const Size(1200, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      localFeaturesAvailableProvider.overrideWith((ref) async => local),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: Stack(children: [
          Positioned.fill(child: SocialWindowsOverlay()),
          Positioned.fill(child: KataWindowOverlay()),
        ])),
      ),
    ));
    await tester.pump();
    // Start with the Social Windows closed, so only the Katas show.
    container.read(socialPanelProvider.notifier).hideAllForDemo();
    await tester.pump();
    return container;
  }

  testWidgets('shows the three sections and saves what is typed',
      (tester) async {
    final list = find
        .descendant(
            of: find.byType(KataPanelBody), matching: find.byType(Scrollable))
        .first;
    final c = await pump(tester);
    expect(find.text('Katas'), findsNothing);
    c.read(kataWindowProvider.notifier).open();
    await tester.pump();
    expect(find.text('Katas'), findsOneWidget);
    expect(find.byKey(const ValueKey('kata-start-5')), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('kata-battle-10')), 100,
        scrollable: list);
    expect(find.byKey(const ValueKey('kata-battle-10')), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('kata-start-1')), -100,
        scrollable: list);

    await tester.enterText(
        find.byKey(const ValueKey('kata-battle-2')), 'kick');
    expect(c.read(settingsProvider).kataSlots[1], 'kick');
    await tester.enterText(
        find.byKey(const ValueKey('kata-start-1')), 'wield axe');
    expect(c.read(settingsProvider).kataStartSlots[0], 'wield axe');
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('kata-end-1')), 100,
        scrollable: list);
    await tester.enterText(find.byKey(const ValueKey('kata-end-1')), 'look');
    expect(c.read(settingsProvider).kataEndSlots[0], 'look');
  });

  testWidgets('switch arms the Kata once a slot is filled', (tester) async {
    final c = await pump(tester);
    c.read(kataWindowProvider.notifier).open();
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('kata-battle-1')), 'kick');
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(c.read(kataProvider).armed, isTrue);
    expect(find.text('Waiting for a fight'), findsOneWidget);
  });

  testWidgets('docks into the Social Windows pane and pops back out',
      (tester) async {
    final c = await pump(tester);
    c.read(kataWindowProvider.notifier).open();
    await tester.pump();
    await tester.tap(find.byTooltip('Dock into Social Windows'));
    await tester.pumpAndSettle();

    expect(c.read(settingsProvider).kataDocked, isTrue);
    final panel = c.read(socialPanelProvider);
    expect(panel.tabMode, PanelTabMode.tabbed);
    expect(panel.activeTab, SocialWindowsState.kataTab);
    expect(find.text('🥋 Katas'), findsOneWidget);
    // One copy only: the tab, not the floating window as well.
    expect(find.byKey(const ValueKey('kata-battle-1')), findsOneWidget);
    expect(find.text('Pop out'), findsOneWidget);

    await tester.tap(find.text('Pop out'));
    await tester.pumpAndSettle();
    expect(c.read(settingsProvider).kataDocked, isFalse);
    expect(find.text('🥋 Katas'), findsNothing);
    expect(find.byKey(const ValueKey('kata-battle-1')), findsOneWidget);
    expect(find.text('Pop out'), findsNothing);
  });

  testWidgets('docked Katas still float on a phone-width screen',
      (tester) async {
    final c = await pump(tester, size: const Size(400, 900));
    c.read(settingsProvider.notifier).setKataDocked(true);
    c.read(kataWindowProvider.notifier).open();
    await tester.pump();
    expect(find.byTooltip('Dock into Social Windows'), findsNothing);
    expect(find.byKey(const ValueKey('kata-battle-1')), findsOneWidget);
  });

  testWidgets('never shows without the local features marker', (tester) async {
    final c = await pump(tester, local: false);
    c.read(kataWindowProvider.notifier).open();
    await tester.pump();
    expect(find.text('Katas'), findsNothing);
  });
}
