import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'error.dart';
import 'options.dart';

const _expectedCa =
    'a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505';

({BuildConfig config, List<String> inputs}) prepareEmbeddedCore(
  String root,
  BuildConfig config,
  String asset,
  String target,
) {
  final ca = File(p.normalize(p.join(root, '..', '..', asset)));
  if (sha256.convert(ca.readAsBytesSync()).toString() != _expectedCa) {
    throw BuildException('Unexpected embedded CA bundle');
  }
  final source = p.join(root, config.concordDir);
  final relative = p.join('.dart_tool', 'embedded', target, 'concord');
  final dest = p.join(root, relative);
  final inputs = [ca.path];
  final files = <String>{};
  void copy(Directory dir) {
    inputs.add(dir.path);
    for (final item in dir.listSync(followLinks: false)) {
      final name = p.basename(item.path);
      if (name == '.git' || name == 'target') continue;
      if (item is Directory) {
        copy(item);
      } else if (item is File) {
        final path = p.relative(item.path, from: source);
        final file = path == p.join('assets', 'ca-certificates.crt')
            ? ca
            : item;
        inputs.add(item.path);
        final out = File(p.join(dest, path));
        files.add(out.path);
        if (!out.existsSync() ||
            out.lengthSync() != file.lengthSync() ||
            sha256.convert(out.readAsBytesSync()) !=
                sha256.convert(file.readAsBytesSync())) {
          out.parent.createSync(recursive: true);
          file.copySync(out.path);
        }
      }
    }
  }

  copy(Directory(source));
  void prune(Directory dir) {
    for (final item in dir.listSync(followLinks: false)) {
      if (item is Directory) {
        if (p.basename(item.path) != 'target') prune(item);
      } else if (!files.contains(item.path)) {
        item.deleteSync();
      }
    }
  }

  prune(Directory(dest));
  return (
    config: BuildConfig(
      concordDir: relative,
      coreBundleId: 'win.huarun.huarunwin.core',
      productName: config.productName,
      helperDir: config.helperDir,
    ),
    inputs: inputs,
  );
}
