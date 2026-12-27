import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

import 'constant.dart' as constant;
import 'embedding.dart';

extension PackageInfoExtension on PackageInfo {
  // The Android package version belongs to the host in embedded mode.
  String get flClashVersion => embeddedHost?.version ?? version;

  String get ua => [
    '${constant.appName}/v$flClashVersion',
    'clash-verge',
    'Platform/${Platform.operatingSystem}',
  ].join(' ');
}

const releaseNotesBeginMarker = '<!-- flclash:changelog:begin -->';
const releaseNotesEndMarker = '<!-- flclash:changelog:end -->';

List<String> parseReleaseBody(String? body) {
  if (body == null) return [];
  final regex = RegExp(r'^[ \t]*-[ \t]+(.*)$', multiLine: true);
  return regex
      .allMatches(scopeReleaseNotes(body))
      .map((match) => match.group(1)?.trim() ?? '')
      .where((item) => item.isNotEmpty)
      .toList();
}

String scopeReleaseNotes(String body) {
  final begin = body.indexOf(releaseNotesBeginMarker);
  if (begin < 0) return body;
  final start = begin + releaseNotesBeginMarker.length;
  final end = body.indexOf(releaseNotesEndMarker, start);
  return end < 0 ? body.substring(start) : body.substring(start, end);
}
