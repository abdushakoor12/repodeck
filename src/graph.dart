// osprey: namespace=flutter_app
// osprey: module=Graph

import 'package:flutter/material.dart';
import 'git.dart';

/// A line crossing half a graph row, from one lane to another.
class GraphLine {
  final int from;
  final int to;
  final int color;
  const GraphLine({required this.from, required this.to, required this.color});
}

/// What to draw for one commit: its dot, and the lines above and below it.
class GraphRow {
  final int column;
  final int color;
  final List<GraphLine> top;
  final List<GraphLine> bottom;
  const GraphRow({required this.column, required this.color, required this.top, required this.bottom});
}

/// The commit a lane is heading for; an empty target is a free lane.
class Lane {
  final String target;
  final int color;
  const Lane({required this.target, required this.color});
}

Lane _free() => Lane(target: '', color: -1);

Lane laneAt(List<Lane> lanes, int index) => switch (listGet(lanes, index)) {
  Success(value: final lane) => lane,
  Error(message: _) => _free(),
};

List<Lane> _setLane(List<Lane> lanes, int index, Lane lane) =>
  listConcat(listAppend(listTake(lanes, index), lane), listDrop(lanes, satAdd(index, 1)));

int _firstLane(List<Lane> lanes, String target) {
  var found = -1;
  for (var i = 0; i < listLength(lanes); i++) {
    if (found < 0 && laneAt(lanes, i).target == target) found = i;
  }
  return found;
}

int _freeLane(List<Lane> lanes) {
  var found = -1;
  for (var i = 0; i < listLength(lanes); i++) {
    if (found < 0 && laneAt(lanes, i).target == '') found = i;
  }
  return found < 0 ? listLength(lanes) : found;
}

/// Widest lane index used by any row, plus one.
int graphWidth(List<GraphRow> rows) => foldList(rows, 1, (widest, row) {
  var most = satAdd(row.column, 1);
  for (final line in row.top) {
    most = max(most, max(satAdd(line.from, 1), satAdd(line.to, 1)));
  }
  for (final line in row.bottom) {
    most = max(most, max(satAdd(line.from, 1), satAdd(line.to, 1)));
  }
  return max(widest, most);
});

/// Assigns lanes to commits given newest first, with every child before its parents.
/// Parents missing from the list (cut off by the log limit) leave their line running to the bottom.
List<GraphRow> layoutGraph(List<Commit> commits) {
  List<Lane> lanes = [];
  List<GraphRow> rows = [];
  var nextColor = 0;
  for (final commit in commits) {
    var column = _firstLane(lanes, commit.hash);
    final waiting = column >= 0;
    if (!waiting) {
      column = _freeLane(lanes);
      if (column >= listLength(lanes)) lanes = listAppend(lanes, _free());
    }
    var color = laneAt(lanes, column).color;
    if (!waiting) {
      color = nextColor;
      nextColor = satAdd(nextColor, 1);
    }

    List<GraphLine> top = [];
    List<GraphLine> bottom = [];
    final before = lanes;
    for (var i = 0; i < listLength(before); i++) {
      final lane = laneAt(before, i);
      if (lane.target == '') continue;
      if (lane.target == commit.hash) {
        top = listAppend(top, GraphLine(from: i, to: column, color: lane.color));
        lanes = _setLane(lanes, i, _free());
      } else {
        top = listAppend(top, GraphLine(from: i, to: i, color: lane.color));
        bottom = listAppend(bottom, GraphLine(from: i, to: i, color: lane.color));
      }
    }

    for (var index = 0; index < listLength(commit.parents); index++) {
      final parent = fieldAt(commit.parents, index);
      if (index == 0) {
        // The first parent carries straight on; lanes meet again at the parent's own row.
        lanes = _setLane(lanes, column, Lane(target: parent, color: color));
        bottom = listAppend(bottom, GraphLine(from: column, to: column, color: color));
      } else {
        final existing = _firstLane(lanes, parent);
        if (existing >= 0) {
          bottom = listAppend(bottom, GraphLine(from: column, to: existing, color: laneAt(lanes, existing).color));
        } else {
          final free = _freeLane(lanes);
          if (free >= listLength(lanes)) lanes = listAppend(lanes, _free());
          lanes = _setLane(lanes, free, Lane(target: parent, color: nextColor));
          bottom = listAppend(bottom, GraphLine(from: column, to: free, color: nextColor));
          nextColor = satAdd(nextColor, 1);
        }
      }
    }

    while (listLength(lanes) > 0 && laneAt(lanes, satSub(listLength(lanes), 1)).target == '') {
      lanes = listTake(lanes, satSub(listLength(lanes), 1));
    }
    rows = listAppend(rows, GraphRow(column: column, color: color, top: top, bottom: bottom));
  }
  return rows;
}
