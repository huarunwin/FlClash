import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Keep this in sync with Android GlobalState, including background starts.
const embeddedNamespace = 'flclash_module';

typedef EmbeddedPalette = ({
  Brightness brightness,
  Color primary,
  Color onPrimary,
  Color primaryContainer,
  Color onPrimaryContainer,
  Color surface,
  Color onSurface,
  Color onSurfaceVariant,
  Color surfaceBright,
  Color surfaceContainerLowest,
  Color surfaceContainerLow,
  Color surfaceContainer,
  Color surfaceContainerHigh,
  Color surfaceContainerHighest,
});

class EmbeddedHost extends ChangeNotifier {
  EmbeddedHost({required this.onExit});

  static const _key = '$embeddedNamespace.followHostTheme';
  final VoidCallback onExit;
  HttpClient Function()? createClient;
  late String version;
  late String name;
  late String clearDataTip;
  EmbeddedPalette? _palette;
  bool _follow = true;

  EmbeddedPalette? get palette => _follow ? _palette : null;

  void updatePalette(EmbeddedPalette value) {
    if (_palette == value) return;
    _palette = value;
    if (_follow) notifyListeners();
  }

  void restoreTheme(SharedPreferences preferences) {
    _follow = preferences.getBool(_key) ?? true;
  }

  Future<bool> followTheme(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(_key, value) || embeddedHost != this) {
        return false;
      }
    } catch (_) {
      return false;
    }
    _follow = value;
    notifyListeners();
    return true;
  }
}

EmbeddedHost? embeddedHost;
bool get isEmbedded => embeddedHost != null;
String embeddedAsset(String path) =>
    isEmbedded ? 'packages/fl_clash/$path' : path;
