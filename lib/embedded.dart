import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/application.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/http.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:native/native.dart';
import 'package:shared_preferences/shared_preferences.dart';

class EmbeddedFlClash {
  EmbeddedFlClash({
    required this.onExit,
    required this.onDecline,
    required this.onConnected,
  });

  final VoidCallback onExit;
  final VoidCallback onDecline;

  static bool canResume(SharedPreferences prefs) {
    if (!Platform.isAndroid) return false;
    try {
      final raw = prefs.getString('$embeddedNamespace.$configKey');
      if (raw == null) return false;
      final accepted = jsonDecode(
        raw,
      )['appSettingProps']?['acceptedDisclaimerVersion'];
      return accepted is int && accepted >= disclaimerVersion;
    } catch (_) {
      return false;
    }
  }

  final ValueChanged<bool> onConnected;
  Future<ProviderContainer>? _session;

  Future<Widget> initialize() async {
    final container = await (_session ??= _open());
    return UncontrolledProviderScope(
      container: container,
      child: const _ProxyNavigator(),
    );
  }

  Future<ProviderContainer> _open() async {
    if (!Platform.isAndroid || embeddedHost != null) {
      throw StateError('Expected one embedded Android session');
    }
    final host = EmbeddedHost(onExit: onExit, onDecline: onDecline);
    embeddedHost = host;
    await RustLib.init();
    final version = await system.init(() => app!.getDeviceInfo());
    final container = await bootstrap.init(version);
    final http = FlClashHttpOverrides(container);
    host.createClient = () => http.createHttpClient(null);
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

class _ProxyNavigator extends StatelessWidget {
  const _ProxyNavigator();

  @override
  Widget build(BuildContext context) {
    final active = TickerMode.valuesOf(context).enabled;
    return NavigatorPopHandler<Object?>(
      enabled: active,
      onPopWithResult: (_) {
        if (active) globalState.navigatorKey.currentState?.maybePop();
      },
      child: const Application(),
    );
  }
}
