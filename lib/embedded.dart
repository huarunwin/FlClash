import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/application.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/backup.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/database/migration.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/http.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:native/native.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as path;

part 'embedded_migration.dart';
part 'embedded_usage.dart';

class EmbeddedFlClash {
  EmbeddedFlClash({
    required this.onExit,
    required this.onDecline,
    required this.onConnected,
    required this.decodeLegacyArchive,
    required this.protectDav,
    required this.recoverDav,
  });

  final VoidCallback onExit;
  final VoidCallback onDecline;
  final Map<String, String> Function(Map<String, dynamic>) decodeLegacyArchive;
  final Future<String> Function(String) protectDav;
  final Future<String> Function(String) recoverDav;

  static bool canResume(SharedPreferences prefs) {
    if (!Platform.isAndroid) return false;
    try {
      final raw = prefs.getString('flclash.$configKey');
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
  late final Future<int> _ready = _prepare();

  Future<void> recoverPendingImport() async {
    await _ready;
    await _finishImport();
  }

  Future<Widget> initialize({
    Map<String, String>? legacy,
    String? legacyRoot,
  }) async {
    final version = await _ready;
    if (_session == null) {
      if (!await _finishImport() && legacy != null) {
        await _importProfiles(legacy, legacyRoot!);
      }
      _session = _open(version);
    }
    final container = await _session!;
    return UncontrolledProviderScope(
      container: container,
      child: const _ProxyNavigator(),
    );
  }

  Future<int> _prepare() async {
    if (!Platform.isAndroid || embeddedHost != null) {
      throw StateError('Expected one embedded Android session');
    }
    final host = EmbeddedHost(
      onExit: onExit,
      onDecline: onDecline,
      decodeLegacyArchive: decodeLegacyArchive,
      protectDav: protectDav,
      recoverDav: recoverDav,
    );
    embeddedHost = host;
    await RustLib.init();
    return system.init(() => app!.getDeviceInfo());
  }

  Future<ProviderContainer> _open(int version) async {
    final host = embeddedHost!;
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
