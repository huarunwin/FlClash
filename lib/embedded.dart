import 'dart:io';

import 'package:fl_clash/application.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/tray.dart';
import 'package:fl_clash/core/lib.dart';
import 'package:fl_clash/core/service.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/app_data.dart';
import 'package:fl_clash/providers/http.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:native/native.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yaml/yaml.dart';

export 'bootstrap.dart' show EmbeddedDirectoryBusy;
export 'common/embedding.dart'
    show EmbeddedNavigation, EmbeddedPalette, EmbeddedRoot, EmbeddedTabs;
export 'enum/enum.dart' show PageLabel;

String embeddedVersion(String pubspec) {
  final manifest = loadYaml(pubspec);
  final version = manifest['version'];
  if (manifest['name'] != 'fl_clash' || version is! String || version.isEmpty) {
    throw const FormatException('Invalid FlClash version');
  }
  return version.split('+').first;
}

class EmbeddedFlClash {
  EmbeddedFlClash({
    required this.onExit,
    this.onWindowReady,
    required this.versionAsset,
    this.onConnected,
    required this.caBundleAsset,
    required this.clearDataTip,
    required this.clearPreferencesTip,
  });

  final String caBundleAsset;
  final String versionAsset;
  final String clearDataTip;
  final String clearPreferencesTip;

  final VoidCallback onExit;
  final ValueChanged<bool>? onWindowReady;

  static Future<void> exitDesktop() async {
    if (system.isDesktop && isEmbedded && globalState.isAttach) {
      await globalState.container
          .read(systemActionProvider.notifier)
          .handleExit();
    }
  }

  static bool canResume(SharedPreferences prefs) =>
      prefs.containsKey('$embeddedNamespace.$configKey');

  final ValueChanged<bool>? onConnected;
  static bool _nativeReady = false;
  ProviderContainer? _container;
  EmbeddedHost? _host;
  Future<void>? _closing;
  EmbeddedPalette? _palette;

  void updatePalette(EmbeddedPalette palette) {
    _palette = palette;
    _host?.updatePalette(palette);
  }

  Future<Widget> initialize(EmbeddedPalette palette) async {
    _palette = palette;
    await _closing;
    if ((!Platform.isAndroid && !system.isDesktop) || embeddedHost != null) {
      throw StateError('Expected one supported embedded session');
    }
    _closing = null;
    try {
      final container = await _open();
      return UncontrolledProviderScope(
        container: container,
        child: _ProxyNavigator(onFailure: failurePage),
      );
    } on EmbeddedDirectoryBusy {
      _exit();
      rethrow;
    } catch (error, stack) {
      return failurePage(error, stack);
    }
  }

  void _exit() {
    if (_closing != null) return;
    _closing = _release();
    onExit();
  }

  Future<void> _release() async {
    await WidgetsBinding.instance.endOfFrame;
    final host = _host;
    if (host == null || embeddedHost != host) return;
    for (final tag in FunctionTag.values) {
      debouncer.cancel(tag);
      throttler.cancel(tag);
    }
    final container = _container;
    _container = null;
    globalState.isAttach = false;
    globalState.appliedConfig = const AppliedUnknown();
    for (final close in <Future<void> Function()>[
      () async => request.detach(),
      if (container != null) () async => container.dispose(),
      if (container != null && coreLib != null)
        () async {
          await coreLib!.detach();
        },
      if (container != null && coreService != null)
        () async {
          await coreService!.detach();
        },
      if (system.isDesktop) () async => appTray?.shutdown(hideOnMacOS: true),
      resetEmbeddedDatabase,
      resetEmbeddedUsageDatabase,
      if (system.isDesktop) singleInstanceLock.release,
    ]) {
      try {
        await close();
      } catch (error) {
        commonPrint.log(
          'Module cleanup failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
    host.dispose();
    _host = embeddedHost = null;
  }

  Widget failurePage(Object error, StackTrace stack) {
    final preferencesOnly = error is EmbeddedPreferencesException;
    final navigator = GlobalKey<NavigatorState>();
    final errorApp = InitErrorApp(
      navigatorKey: navigator,
      error: error,
      stack: stack,
      clearDataTip: preferencesOnly ? clearPreferencesTip : clearDataTip,
      onClearData: () async {
        if (!isEmbedded) throw StateError('No embedded session');
        if (preferencesOnly) {
          await preferences.clearPreferences();
        } else {
          await clearAppData();
        }
      },
      onExit: () async => _exit(),
    );
    return _EmbeddedBack(navigator: navigator, child: errorApp);
  }

  Future<ProviderContainer> _open() async {
    late final EmbeddedHost host;
    host = EmbeddedHost(
      onWindowReady: onWindowReady,
      onExit: () {
        if (_host == host) _exit();
      },
    );
    _host = embeddedHost = host;
    appTray?.reset();
    if (!_nativeReady) {
      await RustLib.init();
      _nativeReady = true;
    }
    host.version = embeddedVersion(await rootBundle.loadString(versionAsset));
    host.restoreTheme(await SharedPreferences.getInstance());
    host.updatePalette(_palette!);
    final version = await system.init(() => app!.getDeviceInfo());
    final container = await bootstrap.init(
      version,
      onContainer: (value) => _container = value,
    );
    host.name = globalState.packageInfo.appName;
    host.clearDataTip = clearDataTip;
    final http = FlClashHttpOverrides(container);
    final context = await FlClashHttpOverrides.embeddedContext(caBundleAsset);
    host.createClient = () => http.createHttpClient(context);
    request.attach(
      proxyFor: (url) => FlClashHttpOverrides.findProxyFor(container, url),
      userAgent: () => globalState.ua,
    );
    if (onConnected case final callback?) {
      container.listen(
        runTimeProvider,
        (_, value) => callback(value != null),
        fireImmediately: true,
      );
    }
    return container;
  }
}

class _ProxyNavigator extends StatefulWidget {
  const _ProxyNavigator({required this.onFailure});

  final Widget Function(Object, StackTrace) onFailure;

  @override
  State<_ProxyNavigator> createState() => _ProxyNavigatorState();
}

class _ProxyNavigatorState extends State<_ProxyNavigator> {
  Widget? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = embeddedHost;
    if (host == null) return;
    final visible = EmbeddedNavigation.maybeOf(context)?.visible ?? true;
    if (host.visible == visible) return;
    host.visible = visible;
    if (visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && host == embeddedHost) host.showPendingBanners();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error case final error?) return error;
    return _EmbeddedBack(
      navigator: globalState.navigatorKey,
      child: Application(
        onInitFailure: (error, stack) {
          if (mounted) setState(() => _error = widget.onFailure(error, stack));
        },
      ),
    );
  }
}

class _EmbeddedBack extends StatelessWidget {
  const _EmbeddedBack({required this.navigator, required this.child});

  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active =
        EmbeddedNavigation.maybeOf(context)?.visible ??
        TickerMode.valuesOf(context).enabled;
    return NavigatorPopHandler<Object?>(
      enabled: active,
      onPopWithResult: (_) {
        if (active) navigator.currentState?.maybePop();
      },
      child: child,
    );
  }
}
