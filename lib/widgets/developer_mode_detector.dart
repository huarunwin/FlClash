import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DeveloperModeDetector extends ConsumerStatefulWidget {
  const DeveloperModeDetector({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DeveloperModeDetector> createState() =>
      _DeveloperModeDetectorState();
}

class _DeveloperModeDetectorState extends ConsumerState<DeveloperModeDetector> {
  int _counter = 0;
  Timer? _timer;

  void _handleTap() {
    _counter++;
    if (_counter >= 5) {
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(developerMode: true));
      dialogs.showBanner(
        context.appLocalizations.developerModeEnableTip,
        level: BannerLevel.success,
      );
      _resetCounter();
    } else {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 1), _resetCounter);
    }
  }

  void _resetCounter() {
    _counter = 0;
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleTap,
      child: widget.child,
    );
  }
}
