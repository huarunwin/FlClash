import 'dart:math' as math;
import 'dart:ui' show Rect;

/// The rows of the two column grid. A card that fills half a row sits beside
/// the earlier one still without a partner, whatever rows lie between.
List<List<T>> dashboardFlowRows<T>(
  Iterable<T> widgets,
  bool Function(T) fillsRow,
) {
  final rows = <List<T>>[];
  List<T>? unpaired;
  for (final widget in widgets) {
    if (fillsRow(widget)) {
      rows.add([widget]);
    } else if (unpaired != null) {
      unpaired.add(widget);
      unpaired = null;
    } else {
      rows.add(unpaired = [widget]);
    }
  }
  return rows;
}

({Map<T, Rect> rects, double height}) dashboardFlowLayout<T>(
  Iterable<T> widgets, {
  required bool Function(T) fillsRow,
  required double width,
  required double gap,
  required bool twoColumns,
  required double Function(T widget) heightOf,
}) {
  final rects = <T, Rect>{};
  final half = (width - gap) / 2;
  final rows = twoColumns
      ? dashboardFlowRows(widgets, fillsRow)
      : [
          for (final widget in widgets) [widget],
        ];
  var top = 0.0;
  for (final row in rows) {
    final height = row.map(heightOf).reduce(math.max);
    if (!twoColumns || fillsRow(row.first)) {
      rects[row.single] = Rect.fromLTWH(0, top, width, height);
    } else {
      rects[row.first] = Rect.fromLTWH(0, top, half, height);
      if (row.length == 2) {
        rects[row.last] = Rect.fromLTWH(half + gap, top, half, height);
      }
    }
    top += height + gap;
  }
  return (rects: rects, height: math.max(0, top - gap));
}
