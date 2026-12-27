import 'dart:io';

import 'package:fl_clash/application.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/app_data.dart';
import 'package:fl_clash/providers/http.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:native/native.dart';
import 'package:shared_preferences/shared_preferences.dart';

class EmbeddedFlClash {
  EmbeddedFlClash({
    required this.onExit,
    required this.onConnected,
    required this.caBundleAsset,
    required this.clearDataTip,
    required this.clearPreferencesTip,
  });

  final String caBundleAsset;
  final String clearDataTip;
  final String clearPreferencesTip;

  final VoidCallback onExit;

  static bool canResume(SharedPreferences prefs) =>
      Platform.isAndroid && prefs.containsKey('$embeddedNamespace.$configKey');

  final ValueChanged<bool> onConnected;
  Future<ProviderContainer>? _session;

  Future<Widget> initialize() async {
    if (!Platform.isAndroid || (_session == null && embeddedHost != null)) {
      throw StateError('Expected one embedded Android session');
    }
    try {
      final container = await (_session ??= _open());
      return UncontrolledProviderScope(
        container: container,
        child: _ProxyNavigator(onFailure: failurePage),
      );
    } catch (error, stack) {
      return failurePage(error, stack);
    }
  }

  Widget failurePage(Object error, StackTrace stack) {
    final preferencesOnly = error is EmbeddedPreferencesException;
    return InitErrorApp(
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
      onExit: () async => onExit(),
    );
  }

  Future<ProviderContainer> _open() async {
    final host = EmbeddedHost(onExit: onExit);
    embeddedHost = host;
    await RustLib.init();
    final version = await system.init(() => app!.getDeviceInfo());
    final container = await bootstrap.init(version);
    final http = FlClashHttpOverrides(container);
    final context = await FlClashHttpOverrides.embeddedContext(caBundleAsset);
    host.createClient = () => http.createHttpClient(context);
    request.attach(
      proxyFor: (url) => FlClashHttpOverrides.findProxyFor(container, url),
      userAgent: () => globalState.ua,
    );
    container.listen(
      runTimeProvider,
      (_, value) => onConnected(value != null),
      fireImmediately: true,
    );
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
  Widget build(BuildContext context) {
    if (_error case final error?) return error;
    final active = TickerMode.valuesOf(context).enabled;
    return NavigatorPopHandler<Object?>(
      enabled: active,
      onPopWithResult: (_) {
        if (active) globalState.navigatorKey.currentState?.maybePop();
      },
      child: Application(
        onInitFailure: (error, stack) {
          if (mounted) setState(() => _error = widget.onFailure(error, stack));
        },
      ),
    );
  }
}
