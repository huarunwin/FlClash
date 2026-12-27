part of 'embedded.dart';

Future<void> _importUsage(
  String root,
  Directory stage,
  Map<String, dynamic> daily,
) async {
  final db = usageDatabase;
  final old = File(path.join(root, 'usage.sqlite'));
  final hasRows = await _regular(root, old.path);
  if (!hasRows && daily.isEmpty) return;
  if (hasRows) {
    final copy = path.join(stage.path, 'usage.sqlite');
    for (final suffix in ['', '-wal', '-journal']) {
      final source = File('${old.path}$suffix');
      if (await _regular(root, source.path)) await source.copy('$copy$suffix');
    }
    await db.customStatement('ATTACH DATABASE ? AS previous', [copy]);
  }
  try {
    await db.transaction(() async {
      const mark = 'hostMigrationV2';
      final migrated = await db
          .customSelect("SELECT 1 FROM usage_marks WHERE name = '$mark'")
          .get();
      if (migrated.isNotEmpty) return;
      if (hasRows) {
        for (final (table, keys) in [
          ('usage_hours', 'day,hour,direct'),
          ('usage_records', 'day,app,domain,host,node,direct'),
        ]) {
          await db.customStatement('''
            INSERT INTO $table ($keys,up,down)
            SELECT $keys,SUM(up),SUM(down) FROM previous.usage_records
            GROUP BY $keys
            ON CONFLICT($keys) DO UPDATE SET
              up=up+excluded.up, down=down+excluded.down
          ''');
        }
      }
      final totals = hasRows
          ? await db
                .customSelect(
                  'SELECT day,SUM(up) AS up,SUM(down) AS down FROM previous.usage_records GROUP BY day',
                )
                .get()
          : const [];
      final byDay = {for (final row in totals) row.data['day']: row.data};
      for (final entry in daily.entries) {
        final day = int.parse(entry.key);
        final known = byDay[day];
        int extra(String key) {
          final delta =
              (entry.value[key] as int? ?? 0) - (known?[key] as int? ?? 0);
          return delta > 0 ? delta : 0;
        }

        final up = extra('up');
        final down = extra('down');
        if (up == 0 && down == 0) continue;
        // A day total has no hour, route or destination to attribute it to.
        await db.customStatement(
          'INSERT INTO usage_hours (day,hour,direct,up,down) VALUES (?,-1,0,?,?) '
          'ON CONFLICT(day,hour,direct) DO UPDATE SET up=up+excluded.up,down=down+excluded.down',
          [day, up, down],
        );
      }
      await db.customStatement(
        "INSERT INTO usage_marks (name,value) VALUES ('$mark',1)",
      );
    });
  } finally {
    if (hasRows) await db.customStatement('DETACH DATABASE previous');
  }
}
