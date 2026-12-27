import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/embedded.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';
import 'helpers/test_profiles.dart';

void main() {
  setUp(() => embeddedHost = EmbeddedHost(onExit: () {}));
  tearDown(() => embeddedHost = null);

  testWidgets('embedded phone keeps all dashboard actions visible', (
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
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: DashboardView(platform: SupportPlatform.Android)),
      ),
    );
    await tester.pump();
    for (final label in [PageLabel.profiles, PageLabel.tools]) {
      await tester.tap(find.byTooltip(label.label));
      await tester.pump();
      expect(container.read(currentPageLabelProvider), label);
    }
    await tester.tap(find.byTooltip('Edit'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Done'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('startup recovery can exit without clearing module data', (
    tester,
  ) async {
    var exits = 0;
    final session = EmbeddedFlClash(
      onExit: () => exits++,
      onConnected: (_) {},
      caBundleAsset: 'unused',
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
