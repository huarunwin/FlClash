import 'dart:io';

import 'package:flutter/foundation.dart';

class EmbeddedHost {
  EmbeddedHost({
    required this.onExit,
    required this.onDecline,
    required this.decodeLegacyArchive,
    required this.protectDav,
    required this.recoverDav,
  });

  final VoidCallback onExit;
  final VoidCallback onDecline;
  final Map<String, String> Function(Map<String, dynamic>) decodeLegacyArchive;
  final Future<String> Function(String) protectDav;
  final Future<String> Function(String) recoverDav;
  HttpClient Function()? createClient;
}

const importedModulesKey = 'flclash.reviewImportedModules';
EmbeddedHost? embeddedHost;
bool get isEmbedded => embeddedHost != null;
String embeddedAsset(String path) =>
    isEmbedded ? 'packages/fl_clash/$path' : path;
