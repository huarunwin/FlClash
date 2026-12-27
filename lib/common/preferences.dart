import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/embedding.dart';
import 'package:fl_clash/common/function.dart';
import 'package:fl_clash/common/future.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/common/system_dns.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Preferences {
  static Preferences? _instance;
  var _store = ResolveOnce(_open);

  Future<bool> get isInit async => await _store.value != null;

  Preferences._internal();

  static Future<SharedPreferences?> _open() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  Future<void> rebind() async {
    _store = ResolveOnce(_open);
    await _store.value;
  }

  factory Preferences() {
    _instance ??= Preferences._internal();
    return _instance!;
  }

  String _key(String name) => isEmbedded ? 'flclash.$name' : name;

  Future<int> getVersion() async {
    final preferences = await _store.value;
    return preferences?.getInt(_key('version')) ?? 0;
  }

  Future<void> setVersion(int version) async {
    final preferences = await _store.value;
    await preferences?.setInt(_key('version'), version);
  }

  Future<int> getUpgradeVersion() async {
    final preferences = await _store.value;
    return preferences?.getInt(_key('upgradeVersion')) ?? 0;
  }

  Future<void> setUpgradeVersion(int version) async {
    final preferences = await _store.value;
    await preferences?.setInt(_key('upgradeVersion'), version);
  }

  /// Keeps the `setupParams` an older app saved: until the Core has saved an
  /// apply of its own, an Android start without Flutter runs those.
  Future<void> saveShareState(SharedState shareState) async {
    final preferences = await _store.value;
    if (preferences == null) return;
    final state = shareState.toJson();
    try {
      if (json.decode(preferences.getString(_key(sharedStateKey)) ?? '{}')
          case {'setupParams': final Object params}) {
        state['setupParams'] = params;
      }
    } on FormatException catch (e) {
      commonPrint.log(
        'shared state: invalid JSON: $e',
        logLevel: LogLevel.warning,
      );
    }
    await preferences.setString(_key(sharedStateKey), json.encode(state));
  }

  /// Stored apart from the config, so a backup never carries it and a
  /// restored install makes its own.
  Future<String> getHostCredential() async {
    final preferences = await _store.value;
    final stored = preferences?.getString(_key(hostCredentialKey));
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    final created = '${generateRandomSecret(16)}:${generateRandomSecret(32)}';
    await preferences?.setString(_key(hostCredentialKey), created);
    return created;
  }

  Future<Map<String, Object?>?> getConfigMap() async {
    try {
      final preferences = await _store.value;
      final configString = preferences?.getString(_key(configKey));
      if (configString == null) return null;
      final stored = await decodeConfig(configString);
      if (isEmbedded &&
          stored['davProps'] is Map &&
          !jsonDecode(configString).containsKey('sealedDav')) {
        final updated = Map<String, Object?>.of(stored);
        updated['sealedDav'] = await embeddedHost!.protectDav(
          jsonEncode(updated.remove('davProps')),
        );
        if (!await preferences!.setString(
          _key(configKey),
          jsonEncode(updated),
        )) {
          throw StateError('Unable to protect saved WebDAV account');
        }
      }
      return stored;
    } catch (e) {
      if (isEmbedded) rethrow;
      commonPrint.log(
        'getConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<Map<String, Object?>?> getClashConfigMap() async {
    try {
      final preferences = await _store.value;
      final clashConfigString = preferences?.getString(_key(clashConfigKey));
      if (clashConfigString == null) return null;
      return json.decode(clashConfigString);
    } catch (e) {
      commonPrint.log(
        'getClashConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> clearClashConfig() async {
    try {
      final preferences = await _store.value;
      await preferences?.remove(_key(clashConfigKey));
      return;
    } catch (e) {
      commonPrint.log(
        'clearClashConfig error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return;
    }
  }

  final _writes = SerialTaskScheduler();

  Future<String> encodeConfig(Config config) async {
    final host = embeddedHost;
    if (host == null || config.davProps == null) return jsonEncode(config);
    final data = config.toJson()..remove('davProps');
    data['sealedDav'] = await host.protectDav(jsonEncode(config.davProps));
    return jsonEncode(data);
  }

  Future<Map<String, dynamic>> decodeConfig(String raw) async {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (isEmbedded && data['sealedDav'] is String) {
      final value = await embeddedHost!.recoverDav(data.remove('sealedDav'));
      data['davProps'] = jsonDecode(value);
    }
    return data;
  }

  Future<bool> saveConfig(Config config) =>
      isEmbedded ? _writes.run(() => _save(config)) : _save(config);

  Future<bool> _save(Config config) async {
    final prefs = await _store.value;
    if (prefs == null) return false;
    return prefs.setString(_key(configKey), await encodeConfig(config));
  }

  Future<SystemDnsRecord?> getSystemDnsRecord() async {
    try {
      final sharedPreferencesIns = await _store.value;
      final raw = sharedPreferencesIns?.getString(_key(systemDnsRecordKey));
      if (raw == null) {
        return null;
      }
      return SystemDnsRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getSystemDnsRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> clearSystemDnsRecord() async {
    final sharedPreferencesIns = await _store.value;
    await sharedPreferencesIns?.remove(_key(systemDnsRecordKey));
  }

  Future<BootRecord?> getBootRecord() async {
    try {
      final sharedPreferencesIns = await _store.value;
      final raw = sharedPreferencesIns?.getString(_key(bootRecordKey));
      if (raw == null) {
        return null;
      }
      return BootRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getBootRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveBootRecord(BootRecord record) async {
    final sharedPreferencesIns = await _store.value;
    await sharedPreferencesIns?.setString(
      _key(bootRecordKey),
      json.encode(record),
    );
  }

  Future<void> clearPreferences() async {
    final sharedPreferencesIns = await _store.value;
    if (sharedPreferencesIns == null) return;
    if (!isEmbedded) {
      await sharedPreferencesIns.clear();
      return;
    }
    for (final key in sharedPreferencesIns.getKeys().where(
      (key) => key.startsWith('flclash.'),
    )) {
      await sharedPreferencesIns.remove(key);
    }
  }
}

final preferences = Preferences();
