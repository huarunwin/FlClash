import 'dart:io';

import 'package:flutter/foundation.dart';

class EmbeddedHost {
  EmbeddedHost({required this.onExit, required this.onDecline});

  final VoidCallback onExit;
  final VoidCallback onDecline;
  HttpClient Function()? createClient;
}

EmbeddedHost? embeddedHost;
bool get isEmbedded => embeddedHost != null;
String embeddedAsset(String path) =>
    isEmbedded ? 'packages/fl_clash/$path' : path;
