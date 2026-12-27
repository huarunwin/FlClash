import 'dart:io';

import 'package:flutter/foundation.dart';

// Keep this in sync with Android GlobalState, including background starts.
const embeddedNamespace = 'flclash_module';

class EmbeddedHost {
  EmbeddedHost({required this.onExit});

  final VoidCallback onExit;
  HttpClient Function()? createClient;
}

EmbeddedHost? embeddedHost;
bool get isEmbedded => embeddedHost != null;
String embeddedAsset(String path) =>
    isEmbedded ? 'packages/fl_clash/$path' : path;
