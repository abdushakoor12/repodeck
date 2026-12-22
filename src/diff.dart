// osprey: namespace=flutter_app
// osprey: module=Diff

import 'package:flutter/material.dart';
import 'git.dart';

/// kind: 0 hunk header, 1 added, 2 removed, 3 context, 4 note. A line number of -1 means "none".
class DiffLine {
  final int kind;
  final int before;
  final int after;
  final String text;
  const DiffLine({required this.kind, required this.before, required this.after, required this.text});
}

const int _maxDiffLines = 4000;

int _hunkStart(String part) => intOr(fieldAt(splitOn(drop(part, 1), ','), 0), 0);

/// Parses unified diff text into lines with old and new line numbers.
/// File headers (`diff --git`, `index`, `---`, `+++`) are dropped.
List<DiffLine> parseDiff(String diff) {
  List<DiffLine> out = [];
  var beforeNo = 0;
  var afterNo = 0;
  var inHunk = false;
  for (final line in listTake(splitOn(diff, '\n'), _maxDiffLines)) {
    final first = take(line, 1);
    if (startsWith(line, '@@')) {
      final parts = splitOn(line, ' ');
      beforeNo = _hunkStart(fieldAt(parts, 1));
      afterNo = _hunkStart(fieldAt(parts, 2));
      inHunk = true;
      out = listAppend(out, DiffLine(kind: 0, before: -1, after: -1, text: line));
    } else if (!inHunk) {
      if (startsWith(line, 'Binary files')) out = listAppend(out, DiffLine(kind: 4, before: -1, after: -1, text: line));
    } else if (first == '+') {
      out = listAppend(out, DiffLine(kind: 1, before: -1, after: afterNo, text: drop(line, 1)));
      afterNo = satAdd(afterNo, 1);
    } else if (first == '-') {
      out = listAppend(out, DiffLine(kind: 2, before: beforeNo, after: -1, text: drop(line, 1)));
      beforeNo = satAdd(beforeNo, 1);
    } else if (first == '\\') {
      out = listAppend(out, DiffLine(kind: 4, before: -1, after: -1, text: line));
    } else if (first != '') {
      out = listAppend(out, DiffLine(kind: 3, before: beforeNo, after: afterNo, text: drop(line, 1)));
      beforeNo = satAdd(beforeNo, 1);
      afterNo = satAdd(afterNo, 1);
    }
  }
  return out;
}

int diffAdded(List<DiffLine> lines) => listLength(filterList(lines, (line) => line.kind == 1));

int diffRemoved(List<DiffLine> lines) => listLength(filterList(lines, (line) => line.kind == 2));
