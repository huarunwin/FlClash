enum UsagePeriod { day, week, month }

/// A calendar day as `yyyymmdd`, in the zone the traffic was recorded in.
int usageDay(DateTime time) => time.year * 10000 + time.month * 100 + time.day;

class UsageRange {
  factory UsageRange(UsagePeriod period, int offset, DateTime today) {
    final (year, month, day) = (today.year, today.month, today.day);
    // Built from calendar fields, so a daylight saving day does not shift it.
    final (first, last) = switch (period) {
      UsagePeriod.day => (
        DateTime(year, month, day - offset),
        DateTime(year, month, day - offset),
      ),
      UsagePeriod.week => (
        DateTime(year, month, day - today.weekday + 1 - 7 * offset),
        DateTime(year, month, day - today.weekday + 7 - 7 * offset),
      ),
      UsagePeriod.month => (
        DateTime(year, month - offset),
        DateTime(year, month - offset + 1, 0),
      ),
    };
    return UsageRange._(period, offset, first, last);
  }

  const UsageRange._(this.period, this.offset, this.first, this.last);

  final UsagePeriod period;
  final int offset;
  final DateTime first;
  final DateTime last;

  int get from => usageDay(first);
  int get to => usageDay(last);

  int get barCount => switch (period) {
    UsagePeriod.day => 24,
    UsagePeriod.week => 7,
    UsagePeriod.month => last.day,
  };

  DateTime dateOfBar(int index) => period == UsagePeriod.day
      ? first
      : DateTime(first.year, first.month, first.day + index);

  @override
  bool operator ==(Object other) =>
      other is UsageRange &&
      other.period == period &&
      other.offset == offset &&
      other.first == first;

  @override
  int get hashCode => Object.hash(period, offset, first);
}

class UsageSum {
  const UsageSum({
    this.proxyUp = 0,
    this.proxyDown = 0,
    this.directUp = 0,
    this.directDown = 0,
    this.unknownUp = 0,
    this.unknownDown = 0,
  });

  final int proxyUp;
  final int proxyDown;
  final int directUp;
  final int directDown;

  final int unknownUp;
  final int unknownDown;
  int get unknown => unknownUp + unknownDown;

  int get up => proxyUp + directUp + unknownUp;
  int get down => proxyDown + directDown + unknownDown;
  int get proxy => proxyUp + proxyDown;
  int get direct => directUp + directDown;
  int get total => proxy + direct + unknown;

  /// Rounded half up in integers, so a float error never decides a half.
  int get proxyPercent => total == 0 ? 0 : (proxy * 200 + total) ~/ (total * 2);

  UsageSum operator +(UsageSum other) => UsageSum(
    proxyUp: proxyUp + other.proxyUp,
    proxyDown: proxyDown + other.proxyDown,
    directUp: directUp + other.directUp,
    directDown: directDown + other.directDown,
    unknownUp: unknownUp + other.unknownUp,
    unknownDown: unknownDown + other.unknownDown,
  );

  @override
  bool operator ==(Object other) =>
      other is UsageSum &&
      other.proxyUp == proxyUp &&
      other.proxyDown == proxyDown &&
      other.directUp == directUp &&
      other.directDown == directDown &&
      other.unknownUp == unknownUp &&
      other.unknownDown == unknownDown;

  @override
  int get hashCode => Object.hash(
    proxyUp,
    proxyDown,
    directUp,
    directDown,
    unknownUp,
    unknownDown,
  );

  @override
  String toString() =>
      'UsageSum(proxy: $proxyUp/$proxyDown, direct: $directUp/$directDown)';
}

enum UsageDimension { app, domain, host, node }

typedef UsageRank = ({String name, int up, int down});

typedef UsageItem = ({UsageDimension dimension, String name});
