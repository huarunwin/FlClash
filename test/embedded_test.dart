import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/embedded.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' show BannerLevel;
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mitm_fakes.dart';
import 'helpers/test_app.dart';
import 'helpers/test_profiles.dart';

void main() {
  setUp(() => embeddedHost = EmbeddedHost(onExit: () {}));
  tearDown(() => embeddedHost = null);

  test('module version comes from the pinned package', () {
    expect(
      embeddedVersion('name: fl_clash\nversion: 1.2.3-beta+7'),
      '1.2.3-beta',
    );
    expect(
      () => embeddedVersion('name: host\nversion: 9.9.9'),
      throwsFormatException,
    );
  });

  test(
    'following the host preserves custom colors, mode and preference',
    () async {
      SharedPreferences.setMockInitialValues({});
      final host = embeddedHost!;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final saved = container.read(themeSettingProvider);
      const blue = Color(0xff0071e3);
      const black = Color(0xff111111);
      const white = Color(0xffffffff);
      host.updatePalette((
        brightness: Brightness.dark,
        primary: blue,
        onPrimary: white,
        primaryContainer: blue,
        onPrimaryContainer: white,
        surface: black,
        onSurface: white,
        onSurfaceVariant: white,
        surfaceBright: black,
        surfaceContainerLowest: black,
        surfaceContainerLow: black,
        surfaceContainer: black,
        surfaceContainerHigh: black,
        surfaceContainerHighest: black,
      ));
      final scheme = genColorSchemeProvider(Brightness.dark);
      container.listen(scheme, (_, _) {});
      expect(container.read(scheme).primary, blue);
      expect(container.read(scheme).surface, black);
      expect(container.read(currentBrightnessProvider), Brightness.dark);
      final palette = host.palette!;
      expect(await host.followTheme(false), isTrue);
      expect(container.read(scheme).primary, isNot(blue));
      final restored = EmbeddedHost(onExit: () {});
      restored.updatePalette(palette);
      restored.restoreTheme(await SharedPreferences.getInstance());
      expect(restored.palette, isNull);
      expect(await host.followTheme(true), isTrue);
      expect(container.read(scheme).primary, blue);
      expect(container.read(themeSettingProvider), saved);
    },
  );

  testWidgets('embedded tabs follow the host and reuse native tools', (
    tester,
  ) async {
    final current = ValueNotifier(PageLabel.dashboard);
    addTearDown(current.dispose);
    List<PageLabel>? available;
    final items = navigation.getItems(hasProxies: true, capturing: true);
    final container = ProviderContainer(
      overrides: [
        noMitmCertificate,
        profilesProvider.overrideWith(TestProfiles.new),
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              for (final item in items)
                if (item.label == PageLabel.tools)
                  item
                else
                  item.copyWith(builder: (_) => Text(item.label.name)),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(420, 840);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder(
          valueListenable: current,
          builder: (_, page, child) => EmbeddedNavigation(
            visible: true,
            frame: (body) => body,
            tabs: EmbeddedTabs(
              selected: page,
              wide: false,
              onItems: (items) => available = items,
              onSelected: (label) => current.value = label,
              settingsBuilder: (_, tools) => SingleChildScrollView(
                child: Column(children: [const Text('Host settings'), tools]),
              ),
            ),
            child: child!,
          ),
          child: const TestApp(child: HomePage()),
        ),
      ),
    );
    await tester.pump();
    expect(available, [
      PageLabel.dashboard,
      PageLabel.requests,
      PageLabel.proxies,
      PageLabel.profiles,
      PageLabel.tools,
    ]);
    current.value = PageLabel.requests;
    await tester.pump();
    expect(find.text('requests'), findsOneWidget);
    expect(container.read(currentPageLabelProvider), PageLabel.requests);
    container.read(currentPageLabelProvider.notifier).toProfiles();
    await tester.pump();
    await tester.pump();
    expect(find.text('profiles'), findsOneWidget);
    current.value = PageLabel.tools;
    await tester.pump();
    expect(find.text('Host settings'), findsOneWidget);
    expect(find.text('Backup and restore'), findsOneWidget);
    expect(find.text(PageLabel.profiles.label), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(available, isNull);
  });

  testWidgets('dashboard shortcuts follow the embedded navigation mode', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    const size = Size(320, 720);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).value = size;
    Future<void> showDashboard({required bool proxyFirst}) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: EmbeddedNavigation(
            visible: true,
            frame: (page) => page,
            tabs: proxyFirst
                ? EmbeddedTabs(
                    selected: PageLabel.dashboard,
                    wide: false,
                    onItems: (_) {},
                    onSelected: (_) {},
                    settingsBuilder: (_, tools) => tools,
                  )
                : null,
            child: const TestApp(
              child: DashboardView(platform: SupportPlatform.Android),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showDashboard(proxyFirst: false);
    expect(find.byTooltip('Edit'), findsOneWidget);
    for (final label in [PageLabel.profiles, PageLabel.tools]) {
      await tester.tap(find.byTooltip(label.label));
      await tester.pump();
      expect(container.read(currentPageLabelProvider), label);
    }
    await showDashboard(proxyFirst: true);
    expect(find.byTooltip(PageLabel.profiles.label), findsNothing);
    expect(find.byTooltip(PageLabel.tools.label), findsNothing);
    expect(find.byTooltip('Edit'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Done'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('errors wait for the visible module and retain their action', (
    tester,
  ) async {
    await tester.pumpWidget(const TestApp(child: SizedBox.shrink()));
    final host = embeddedHost!..visible = false;
    var taps = 0;
    dialogs.showBanner('failed', level: BannerLevel.error, onTap: () => taps++);
    host.showPendingBanners();
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('failed'), findsNothing);
    host.visible = true;
    host.showPendingBanners();
    await tester.pumpAndSettle();
    await tester.tap(find.text('failed'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    host.showPendingBanners();
    await tester.pumpAndSettle();
    expect(find.text('failed'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('startup recovery can exit without clearing module data', (
    tester,
  ) async {
    var exits = 0;
    final session = EmbeddedFlClash(
      onExit: () => exits++,
      onConnected: (_) {},
      caBundleAsset: 'unused',
      versionAsset: 'unused',
      clearDataTip: 'Clear proxy data',
      clearPreferencesTip: 'Reset preferences',
    );
    await tester.pumpWidget(
      session.failurePage(StateError('failed'), StackTrace.current),
    );
    await tester.pump();
    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    expect(find.text('Clear proxy data'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(exits, 0);
    await tester.tap(find.text('Exit'));
    await tester.pump();
    expect(exits, 1);
  });
}
