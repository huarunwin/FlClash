part of 'embedded.dart';

const _pending = 'flclash.pendingImportV2';
const _handled = 'legacyProxyMigrationV2';

Future<void> _requireSaved(Future<bool> write) async {
  if (!await write) throw StateError('Could not persist proxy migration');
}

Future<bool> _finishImport() async {
  final prefs = await SharedPreferences.getInstance();
  const first = 'flclash.pendingImport';
  final old = prefs.getString(first);
  if (old != null) {
    final config = Config.strictFromJson(jsonDecode(old));
    final existing = await database.profilesDao.query().get();
    if (existing.any((p) => p.id == config.currentProfileId)) {
      await _requireSaved(preferences.saveConfig(config));
      await _requireSaved(
        prefs.setInt('flclash.version', Migration.currentVersion),
      );
    }
    await _requireSaved(prefs.remove(first));
  }
  final raw = prefs.getString(_pending);
  if (raw == null) return false;
  final journal = jsonDecode(raw) as Map<String, dynamic>;
  final table = await database
      .customSelect(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='host_import'",
      )
      .get();
  final committed =
      table.isNotEmpty &&
      (await database.customSelect('SELECT token FROM host_import').get()).any(
        (row) => row.data['token'] == journal['token'],
      );
  if (!committed) {
    await _requireSaved(prefs.remove(_pending));
    return false;
  }
  final encoded = journal['config'] as String;
  Config.strictFromJson(await preferences.decodeConfig(encoded));
  await _requireSaved(prefs.setString('flclash.$configKey', encoded));
  await _requireSaved(
    prefs.setInt('flclash.version', Migration.currentVersion),
  );
  await _requireSaved(
    prefs.setInt('flclash.upgradeVersion', Migration.upgradeVersion),
  );
  if (journal['modules'] == true) {
    await _requireSaved(prefs.setBool(importedModulesKey, true));
  }
  await _requireSaved(prefs.setBool(_handled, true));
  await _requireSaved(prefs.remove(_pending));
  await database.customStatement('DROP TABLE IF EXISTS host_import');
  return true;
}

Future<void> _importProfiles(Map<String, String> files, String root) async {
  final stage = await Directory.systemTemp.createTemp('host-import-');
  try {
    final config = jsonDecode(files['config.json']!) as Map<String, dynamic>;
    final rows = config['profiles'] as List;
    final ids = <String>[];
    final output = path.join(stage.path, 'converted');
    for (final row in rows) {
      final id = row['id'] as String;
      if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(id) || ids.contains(id)) {
        throw const FormatException();
      }
      ids.add(id);
      final entry = BackupEntries.profile(id);
      final source = File(BackupEntries.resolve(stage.path, entry));
      await source.parent.create(recursive: true);
      await source.writeAsString(files[entry]!, flush: true);
    }
    final account = config.remove('legacyDav');
    final data = await migrateLegacyConfig(
      configMap: config,
      sourcePath: stage.path,
      targetPath: output,
    );
    final snapshot = data.snapshot ?? const DatabaseSnapshot(complete: false);
    var incoming = Config.strictFromJson(config);
    if (account != null) {
      incoming = incoming.copyWith(
        davProps: DAVProps(
          uri: account['uri'],
          user: account['user'],
          password: account['password'],
          fileName: account['fileName'],
        ),
      );
    }
    final scripts = config['scripts'] as List;
    if (snapshot.profiles.length != ids.length ||
        snapshot.scripts.length != scripts.length ||
        (ids.isNotEmpty &&
            !snapshot.profiles.any((p) => p.id == incoming.currentProfileId)) ||
        incoming.appSettingProps.trafficStatistics !=
            config['appSetting']['trafficStatistics']) {
      throw StateError('Incomplete proxy migration');
    }
    final stored = await preferences.getConfigMap();
    final current = stored == null ? null : Config.strictFromJson(stored);
    if (await preferences.getVersion() > Migration.currentVersion) {
      throw StateError('Newer proxy data');
    }
    final home = await appPath.homeDirPath;
    final source = _LegacyFiles(root, home, stage);
    final profiles = <Profile>[];
    final existing = (await database.profilesDao.query().get()).toList();
    final matched = <int>{};
    final scriptIds = <int, int>{};
    final keptScripts = await database.scriptsDao.query().get();
    for (final (i, script) in snapshot.scripts.indexed) {
      final entry = BackupEntries.script(script.id);
      final text = scripts[i]['content'] as String;
      await _verify(output, entry, text);
      for (final old in keptScripts) {
        if (old.label == script.label &&
            await _same(home, BackupEntries.script(old.id), text)) {
          scriptIds[script.id] = old.id;
          break;
        }
      }
      if (!scriptIds.containsKey(script.id)) {
        await source.install(output, entry);
      }
    }
    for (final (i, profile) in snapshot.profiles.indexed) {
      final entry = BackupEntries.profile(profile.id);
      final text = files[BackupEntries.profile(ids[i])]!;
      await _verify(output, entry, text);
      final overwrite = rows[i]['overwrite'];
      final rules = overwrite['standardOverwrite']['addedRules'] as List;
      if (profile.overrides.legacyGeneral == null ||
          snapshot.rules.where((r) => r.profileId == profile.id).length !=
              rules.length ||
          (overwrite['type'] == 'script' && profile.scriptId == null)) {
        throw StateError('Incomplete profile settings');
      }
      var target = profile.copyWith(
        scriptId: scriptIds[profile.scriptId] ?? profile.scriptId,
      );
      for (final old in existing.toList()) {
        if (old.url != profile.url ||
            old.label != profile.label ||
            old.type != profile.type) {
          continue;
        }
        final same = await _same(home, BackupEntries.profile(old.id), text);
        if (!same && profile.url.isEmpty) continue;
        existing.remove(old);
        matched.add(profile.id);
        if (incoming.currentProfileId == profile.id) {
          incoming = incoming.copyWith(currentProfileId: old.id);
        }
        target = old.copyWith(
          overrides: _supplement(old.overrides, profile.overrides),
          trustInbounds: old.trustInbounds || (same && profile.trustInbounds),
        );
        break;
      }
      if (!matched.contains(profile.id)) await source.install(output, entry);
      profiles.add(target);
      if (target.id != profile.id &&
          !await _same(home, BackupEntries.profile(target.id), text)) {
        continue;
      }
      for (final type in ['proxies', 'rules']) {
        await source.copyTree(
          'providers/${ids[i]}/$type',
          path.join(await appPath.getProfileProvidersPath(target.id), type),
        );
      }
    }
    final modules = <MitmModule>[];
    final existingModules = await database.mitmModulesDao.query().get();
    for (final row in config['modules'] as List) {
      final name = row['name'] as String;
      final text = row['text'] as String;
      var duplicate = false;
      for (final old in existingModules.where((m) => m.name == name)) {
        if (await _same(home, BackupEntries.mitmModule(old), text)) {
          duplicate = true;
        }
      }
      if (duplicate) continue;
      final enabled = config['enableModules'] == true;
      final module = MitmModule(
        id: snowflake.id,
        name: name,
        order: existingModules.length + modules.length,
        enabled: enabled,
        accepted: enabled,
        lastUpdateTime: DateTime.now(),
      );
      final entry = BackupEntries.mitmModule(module);
      await File(BackupEntries.resolve(output, entry)).safeWriteAsString(text);
      await source.install(output, entry);
      modules.add(module);
    }
    final restore = snapshot.copyWith(
      profiles: profiles,
      scripts: snapshot.scripts
          .where((s) => !scriptIds.containsKey(s.id))
          .toList(),
      rules: snapshot.rules
          .where((r) => !matched.contains(r.profileId))
          .toList(),
      disabledRules: snapshot.disabledRules
          .where((r) => !matched.contains(r.profileId))
          .toList(),
      mitmModules: modules,
    );
    final prefs = await SharedPreferences.getInstance();
    final token = snowflake.id;
    final migrated = await source.settings(current, incoming);
    final encoded = await preferences.encodeConfig(migrated);
    await _requireSaved(
      prefs.setString(
        _pending,
        jsonEncode({
          'token': token,
          'config': encoded,
          'modules': modules.isNotEmpty,
        }),
      ),
    );
    try {
      await database.transaction(() async {
        await database.restore(restore);
        await database.customStatement(
          'CREATE TABLE IF NOT EXISTS host_import (token INTEGER PRIMARY KEY)',
        );
        await database.customStatement('INSERT INTO host_import VALUES (?)', [
          token,
        ]);
        await source.publish();
        await _importUsage(root, stage, config['daily']);
      });
    } catch (_) {
      await source.undo();
      rethrow;
    }
    if (!await _finishImport()) throw StateError('Incomplete proxy import');
  } finally {
    await stage.delete(recursive: true);
  }
}

ProfileOverrides _supplement(
  ProfileOverrides current,
  ProfileOverrides incoming,
) {
  final dns = current.dnsOverrideKeys.isEmpty;
  final ntp = current.ntpOverrideKeys.isEmpty;
  final sniffer = current.snifferOverrideKeys.isEmpty;
  return current.copyWith(
    legacyGeneral: current.legacyGeneral ?? incoming.legacyGeneral,
    legacyHosts: current.legacyHosts ?? incoming.legacyHosts,
    dns: dns ? incoming.dns : current.dns,
    dnsOverrideKeys: dns ? incoming.dnsOverrideKeys : current.dnsOverrideKeys,
    ntp: ntp ? incoming.ntp : current.ntp,
    ntpOverrideKeys: ntp ? incoming.ntpOverrideKeys : current.ntpOverrideKeys,
    sniffer: sniffer ? incoming.sniffer : current.sniffer,
    snifferOverrideKeys: sniffer
        ? incoming.snifferOverrideKeys
        : current.snifferOverrideKeys,
  );
}

Future<bool> _same(String dir, String entry, String text) async {
  final file = File(BackupEntries.resolve(dir, entry));
  return await file.exists() && await file.readAsString() == text;
}

Future<void> _verify(String dir, String entry, String text) async {
  if (!await _same(dir, entry, text)) throw StateError('Proxy copy failed');
}

Future<bool> _regular(
  String root,
  String file, {
  bool directory = false,
}) async {
  if (!path.isWithin(root, file)) throw const FormatException();
  var parent = file;
  var found = true;
  while (parent != root) {
    final type = await FileSystemEntity.type(parent, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      found = false;
      parent = path.dirname(parent);
      continue;
    }
    final isDir = directory || parent != file;
    if (type !=
        (isDir ? FileSystemEntityType.directory : FileSystemEntityType.file)) {
      throw const FormatException();
    }
    parent = path.dirname(parent);
  }
  return found;
}

class _LegacyFiles {
  _LegacyFiles(this.root, this.home, this.stage);

  final String root;
  final String home;
  final Directory stage;
  String get core => path.join(root, 'core');

  final _pendingMoves = <String, FileSystemEntity>{};
  final _published = <FileSystemEntity>[];

  Future<void> publish() async {
    for (final entry in _pendingMoves.entries) {
      final dest = entry.key;
      if (await _regular(home, dest, directory: entry.value is Directory)) {
        throw StateError('Proxy file changed during import');
      }
      await File(dest).parent.create(recursive: true);
      _published.add(await entry.value.rename(dest));
    }
  }

  Future<void> undo() async {
    for (final item in _published.reversed) {
      if (item is Directory) {
        await item.rename(
          path.join(stage.path, 'undo-${path.basename(item.path)}'),
        );
      } else {
        await item.delete();
      }
    }
  }

  Future<void> install(String output, String entry) async {
    final dest = BackupEntries.resolve(home, entry);
    if (await _regular(home, dest)) throw StateError('Duplicate file');
    _pendingMoves[dest] = File(BackupEntries.resolve(output, entry));
  }

  Future<void> _copy(File file, String dest) async {
    if (await _regular(home, dest)) return;
    _pendingMoves[dest] = await file.copy(
      path.join(stage.path, 'item-${_pendingMoves.length}'),
    );
  }

  Future<void> copyTree(
    String name,
    String target, {
    bool identity = false,
  }) async {
    final dir = Directory(path.join(core, name));
    if (!await _regular(root, dir.path, directory: true)) return;
    if (await _regular(home, target, directory: true) && identity) return;
    final base = identity ? path.join(stage.path, 'identity') : target;
    if (identity) await Directory(base).create();
    await for (final item in dir.list(recursive: true, followLinks: false)) {
      if (item is Directory) continue;
      if (item is! File) throw const FormatException();
      final dest = path.join(base, path.relative(item.path, from: dir.path));
      if (!path.isWithin(base, dest)) throw const FormatException();
      if (identity) {
        await File(dest).parent.create(recursive: true);
        await item.copy(dest);
      } else {
        await _copy(item, dest);
      }
    }
    if (identity) _pendingMoves[target] = Directory(base);
  }

  Future<bool> _certificate() async {
    const names = ['ca.key', 'ca.crt'];
    final target = path.join(home, 'mitm');
    for (final name in names) {
      if (!await _regular(root, path.join(core, 'mitm', name))) return false;
      final dest = path.join(target, name);
      if (await _regular(home, dest) &&
          !await _same(
            target,
            name,
            await File(path.join(core, 'mitm', name)).readAsString(),
          )) {
        return false;
      }
    }
    if (!await _regular(home, target, directory: true)) {
      final pair = await Directory(path.join(stage.path, 'pair')).create();
      for (final name in names) {
        await File(
          path.join(core, 'mitm', name),
        ).copy(path.join(pair.path, name));
      }
      _pendingMoves[target] = pair;
    } else {
      for (final name in names) {
        await _copy(
          File(path.join(core, 'mitm', name)),
          path.join(target, name),
        );
      }
    }
    return true;
  }

  Future<Config> settings(Config? current, Config incoming) async {
    final canAdopt = current == null || current.tailscale == defaultTailscale;
    final identity = path.join(home, 'tailscale');
    final existingIdentity = await _regular(home, identity, directory: true);
    if (canAdopt && !existingIdentity) {
      await copyTree('tailscale', identity, identity: true);
    }
    if (!await _certificate()) {
      incoming = incoming.copyWith.patchClashConfig.mitm(
        trustedFingerprint: null,
      );
    }
    await copyTree('mitm/resources', await appPath.mitmResourcesDirPath);
    for (final name in [MMDB, ASN, GEOSITE, 'GEOIP.dat']) {
      final file = File(path.join(core, name));
      if (await _regular(root, file.path)) {
        await _copy(file, path.join(home, name));
      }
    }
    if (current == null) return incoming;
    final app = current.appSettingProps;
    final defaults = Config.realFromJson(null).appSettingProps;
    final imported = incoming.appSettingProps;
    final patch = current.patchClashConfig;
    return current.copyWith(
      currentProfileId: current.currentProfileId ?? incoming.currentProfileId,
      davProps: current.davProps ?? incoming.davProps,
      tailscale: canAdopt && !existingIdentity
          ? incoming.tailscale
          : current.tailscale,
      patchClashConfig: patch.copyWith(
        mitm: patch.mitm == defaultClashConfig.mitm
            ? incoming.patchClashConfig.mitm
            : patch.mitm,
      ),
      networkProps: current.networkProps.copyWith(
        appendSystemDns:
            current.networkProps.appendSystemDns ||
            incoming.networkProps.appendSystemDns,
      ),
      appSettingProps: app.copyWith(
        dashboardWidgets:
            listEquals(app.dashboardWidgets, defaults.dashboardWidgets) ||
                listEquals(app.dashboardWidgets, defaultDashboardWidgets)
            ? imported.dashboardWidgets
            : app.dashboardWidgets,
        dashboardSlots: listEquals(app.dashboardSlots, defaults.dashboardSlots)
            ? imported.dashboardSlots
            : app.dashboardSlots,
        statusCardStyle: app.statusCardStyle == defaults.statusCardStyle
            ? imported.statusCardStyle
            : app.statusCardStyle,
        statusCardExitAddress:
            app.statusCardExitAddress && imported.statusCardExitAddress,
        serviceOrder: app.serviceOrder.isEmpty
            ? imported.serviceOrder
            : app.serviceOrder,
        disabledServices: app.disabledServices.isEmpty
            ? imported.disabledServices
            : app.disabledServices,
        trafficStatistics: app.trafficStatistics && imported.trafficStatistics,
        usageDailyOnly: app.usageDailyOnly ?? imported.usageDailyOnly,
      ),
    );
  }
}
