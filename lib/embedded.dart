import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/application.dart';
import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/backup.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/database/migration.dart';
import 'package:fl_clash/models/models.dart';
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

  Future<Widget> initialize({Map<String, String>? legacy}) async {
    final container = await (_session ??= _open(legacy));
    return UncontrolledProviderScope(
      container: container,
      child: const _ProxyNavigator(),
    );
  }

  Future<ProviderContainer> _open(Map<String, String>? legacy) async {
    if (!Platform.isAndroid || embeddedHost != null) {
      throw StateError('Expected one embedded Android session');
    }
    final host = EmbeddedHost(onExit: onExit, onDecline: onDecline);
    embeddedHost = host;
    await RustLib.init();
    final version = await system.init(() => app!.getDeviceInfo());
    if (!await _finishImport() && legacy != null) {
      await _importProfiles(legacy);
    }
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

// A crash between the Drift commit and the preference write must not cause
// a second import with new profile ids.
const _pendingImport = 'flclash.pendingImport';

Future<bool> _finishImport() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_pendingImport);
  if (raw == null) return false;
  final config = Config.strictFromJson(jsonDecode(raw));
  final existing = await database.profilesDao.query().get();
  if (existing.isEmpty) {
    await prefs.remove(_pendingImport);
    return false;
  }
  if (!existing.any((profile) => profile.id == config.currentProfileId) ||
      !await preferences.saveConfig(config)) {
    throw StateError('Cannot finish profile import');
  }
  await preferences.setVersion(Migration.currentVersion);
  await prefs.remove(_pendingImport);
  return true;
}

Future<void> _importProfiles(Map<String, String> files) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.containsKey('flclash.config') ||
      await preferences.getVersion() != 0 ||
      (await database.profilesDao.query().get()).isNotEmpty) {
    throw StateError('Refusing to replace embedded data');
  }
  final home = await appPath.homeDirPath;
  final stage = await Directory.systemTemp.createTemp('import-');
  try {
    final config = jsonDecode(files['config.json']!) as Map<String, dynamic>;
    final rows = config['profiles'] as List;
    final seen = <String>{};
    final ids = <String>[];
    for (final row in rows) {
      final id = row['id'] as String;
      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) || !seen.add(id)) {
        throw const FormatException();
      }
      ids.add(id);
      final path = BackupEntries.profile(id);
      final file = File(BackupEntries.resolve(stage.path, path));
      await file.parent.create(recursive: true);
      await file.writeAsString(files[path]!, flush: true);
    }
    final data = await migrateLegacyConfig(
      configMap: config,
      sourcePath: stage.path,
      targetPath: home,
    );
    final snapshot = data.snapshot!;
    final migrated = Config.realFromJson(data.configMap);
    if (snapshot.profiles.length != rows.length ||
        !snapshot.profiles.any((p) => p.id == migrated.currentProfileId)) {
      throw StateError('Incomplete profile migration');
    }
    for (final (index, profile) in snapshot.profiles.indexed) {
      final source = await File(
        await appPath.getProfilePath('${profile.id}'),
      ).readAsString();
      if (source != files[BackupEntries.profile(ids[index])]) {
        throw StateError('Profile copy failed');
      }
    }
    if (!await prefs.setString(_pendingImport, jsonEncode(migrated))) {
      throw StateError('Cannot stage profile import');
    }
    await database.restore(snapshot);
    await _finishImport();
  } finally {
    await stage.delete(recursive: true);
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
