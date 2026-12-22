// osprey: namespace=flutter_app
// osprey: module=App

import 'package:flutter/material.dart';
import 'theme.dart';
import 'git.dart';
import 'graph.dart';
import 'diff.dart';
import 'store.dart';

const double toolbarH = 52.0;
const double sideW = 250.0;
const double graphRowH = 28.0;
const double sideRowH = 26.0;
const double fileRowH = 28.0;
const double diffRowH = 18.0;
const double laneW = 14.0;
const double lanePad = 14.0;
const int logLimit = 400;
const String wip = 'wip';

/// Rounds a non-negative float down to an int.
int asInt(double value) => switch (floatToInt(value)) {
  Success(value: final whole) => whole,
  Error(message: _) => 0,
};

List<Widget> cat(List<Widget> first, List<Widget> second) => listConcat(first, second);

double clampScroll(double value, double content, double view) {
  if (value < 0.0 || content <= view) return 0.0;
  return value > content - view ? content - view : value;
}

int _previousStart(String text, int index) => switch (byteAt(text, index)) {
  Success(value: final byte) => byte >= 128 && byte < 192 ? _previousStart(text, satSub(index, 1)) : index,
  Error(message: _) => 0,
};

/// One line of the ref sidebar. kind: 0 heading, 1 local branch, 2 remote branch, 3 tag, 4 stash.
class SideRow {
  final int kind;
  final String title;
  final String hash;
  final bool current;
  final int ahead;
  final int behind;
  const SideRow({required this.kind, required this.title, required this.hash, required this.current,
    required this.ahead, required this.behind});
}

List<SideRow> sideRows(RefList refs, String branch) {
  List<SideRow> rows = [];
  rows = listAppend(rows, SideRow(kind: 0, title: 'LOCAL BRANCHES (${listLength(refs.branches)})', hash: '', current: false, ahead: 0, behind: 0));
  for (final entry in refs.branches) {
    rows = listAppend(rows, SideRow(kind: 1, title: entry.name, hash: entry.hash, current: entry.name == branch, ahead: entry.ahead, behind: entry.behind));
  }
  rows = listAppend(rows, SideRow(kind: 0, title: 'REMOTE (${listLength(refs.remotes)})', hash: '', current: false, ahead: 0, behind: 0));
  for (final entry in refs.remotes) {
    rows = listAppend(rows, SideRow(kind: 2, title: entry.name, hash: entry.hash, current: false, ahead: 0, behind: 0));
  }
  rows = listAppend(rows, SideRow(kind: 0, title: 'TAGS (${listLength(refs.tags)})', hash: '', current: false, ahead: 0, behind: 0));
  for (final entry in refs.tags) {
    rows = listAppend(rows, SideRow(kind: 3, title: entry.name, hash: entry.hash, current: false, ahead: 0, behind: 0));
  }
  rows = listAppend(rows, SideRow(kind: 0, title: 'STASHES (${listLength(refs.stashes)})', hash: '', current: false, ahead: 0, behind: 0));
  for (final stash in refs.stashes) {
    rows = listAppend(rows, SideRow(kind: 4, title: stash.subject, hash: stash.hash, current: false, ahead: 0, behind: 0));
  }
  return rows;
}

class RepoDeckApp extends StatefulWidget {
  const RepoDeckApp({super.key});

  @override
  State<RepoDeckApp> createState() => AppState();
}

class AppState extends State<RepoDeckApp> {
  bool loaded = false;
  List<String> repos = [];
  String repo = '';
  String error = '';
  /// The text box taking keys: 0 none, 1 repository path, 2 commit summary, 3 commit description.
  int editing = 0;
  String pathDraft = '';
  String summary = '';
  String details = '';

  String branch = '';
  String detachedAt = '';
  RefList refs = RefList();
  RemoteStatus remote = RemoteStatus();
  List<Change> changes = [];
  List<Commit> commits = [];
  List<GraphRow> graph = [];
  int laneCount = 1;

  /// A commit hash, or `wip` for the uncommitted changes.
  String selectedCommit = '';
  List<Change> files = [];
  String selectedFile = '';
  List<DiffLine> diffLines = [];

  double sideScroll = 0.0;
  double graphScroll = 0.0;
  double rightScroll = 0.0;
  double diffScroll = 0.0;

  // MARK: repositories

  void _load() {
    repos = loadRepos();
    loaded = true;
    switch (env('REPODECK_REPO')) {
      case Success(value: final path):
        if (path != '') openRepo(path);
      case Error(message: _):
        break;
    }
  }

  void _remember(String path) {
    if (listContains(repos, path)) return;
    repos = listSort(listAppend(repos, path));
    if (!saveRepos(repos)) error = 'Could not save the repository list';
  }

  void forget(String path) {
    repos = filterList(repos, (known) => known != path);
    if (!saveRepos(repos)) error = 'Could not save the repository list';
  }

  void openRepo(String path) {
    final given = expandHome(trim(path));
    final root = repoRoot(given);
    _clearRepo();
    if (root == '') {
      error = '$given is not a git repository';
      return;
    }
    _remember(root);
    repo = root;
    _reload();
  }

  void closeRepo() {
    repo = '';
    _clearRepo();
  }

  void _clearRepo() {
    error = '';
    editing = 0;
    branch = '';
    detachedAt = '';
    refs = RefList();
    remote = RemoteStatus();
    changes = [];
    commits = [];
    graph = [];
    laneCount = 1;
    selectedCommit = '';
    files = [];
    selectedFile = '';
    diffLines = [];
    summary = '';
    details = '';
    sideScroll = 0.0;
    graphScroll = 0.0;
    rightScroll = 0.0;
    diffScroll = 0.0;
  }

  void _reload() {
    branch = currentBranch(repo);
    detachedAt = branch == '' ? shortHead(repo) : '';
    refs = loadRefs(repo);
    remote = remoteStatus(repo);
    changes = loadChanges(repo);
    commits = loadLog(repo, logLimit);
    graph = layoutGraph(commits);
    laneCount = graphWidth(graph);
    final known = selectedCommit == wip ? listLength(changes) > 0 : _commitNamed(selectedCommit) != null;
    if (known) {
      _select(selectedCommit);
    } else if (listLength(changes) > 0) {
      _select(wip);
    } else {
      _select(listLength(commits) > 0 ? fieldAt(mapList(commits, (commit) => commit.hash), 0) : '');
    }
  }

  Commit? _commitNamed(String hash) {
    final found = filterList(listConcat(commits, refs.stashes), (commit) => commit.hash == hash);
    return listLength(found) > 0 ? listGet0(found) : null;
  }

  Commit listGet0(List<Commit> list) => switch (listGet(list, 0)) {
    Success(value: final commit) => commit,
    Error(message: _) => Commit(hash: '', author: '', when: '', subject: '', body: '', parents: [], refs: [], isHead: false),
  };

  // MARK: selection

  void _select(String id) {
    selectedCommit = id;
    files = id == wip ? changes : (id == '' ? [] : commitFiles(repo, id));
    selectedFile = listLength(files) > 0 ? fieldAt(mapList(files, (file) => file.path), 0) : '';
    rightScroll = 0.0;
    diffScroll = 0.0;
    _loadDiff();
  }

  void _selectFile(String path) {
    selectedFile = path;
    diffScroll = 0.0;
    _loadDiff();
  }

  void _loadDiff() {
    if (selectedFile == '') {
      diffLines = [];
      return;
    }
    String text = '';
    if (selectedCommit == wip) {
      final matching = filterList(changes, (change) => change.path == selectedFile);
      text = listLength(matching) > 0 ? changeDiff(repo, _firstChange(matching)) : '';
    } else {
      text = commitDiff(repo, selectedCommit, selectedFile);
    }
    final parsed = parseDiff(text);
    diffLines = listLength(parsed) == 0
      ? [DiffLine(kind: 4, before: -1, after: -1, text: trim(text) == '' ? 'No textual changes' : take(trim(text), 300))]
      : parsed;
  }

  Change _firstChange(List<Change> list) => switch (listGet(list, 0)) {
    Success(value: final change) => change,
    Error(message: _) => Change(status: '  ', path: ''),
  };

  /// Reselects a ref's commit and scrolls the graph to it.
  void _pickRef(String hash) {
    var index = -1;
    for (var i = 0; i < listLength(commits); i++) {
      if (index < 0 && fieldAt(mapList(commits, (commit) => commit.hash), i) == hash) index = i;
    }
    _select(hash);
    if (index >= 0) {
      final offset = listLength(changes) > 0 ? 1 : 0;
      graphScroll = toFloat(satAdd(index, offset)) * graphRowH - 120.0;
    }
  }

  // MARK: actions

  void _refreshChanges() {
    changes = loadChanges(repo);
    if (selectedCommit != wip) return;
    if (listLength(changes) == 0) {
      _select(listLength(commits) > 0 ? fieldAt(mapList(commits, (commit) => commit.hash), 0) : '');
      return;
    }
    final keep = selectedFile;
    files = changes;
    final stillThere = listLength(filterList(changes, (change) => change.path == keep)) > 0;
    selectedFile = stillThere ? keep : fieldAt(mapList(files, (file) => file.path), 0);
    _loadDiff();
  }

  void toggleStage(Change change) {
    error = change.isStaged ? unstagePaths(repo, [change.path]) : stagePaths(repo, [change.path]);
    _refreshChanges();
  }

  void stageEverything() {
    error = stageAll(repo);
    _refreshChanges();
  }

  void unstageEverything() {
    error = unstageAll(repo);
    _refreshChanges();
  }

  int stagedCount() => listLength(filterList(changes, (change) => change.isStaged));

  void commitNow() {
    if (stagedCount() == 0) {
      error = 'Stage some files first';
      return;
    }
    if (trim(summary) == '') {
      error = 'Write a commit summary first';
      return;
    }
    final problem = commitStaged(repo, trim(summary), details);
    if (problem == '') {
      summary = '';
      details = '';
      editing = 0;
      selectedCommit = '';
      _reload();
      return;
    }
    error = problem;
  }

  String syncTitle() {
    if (remote.remote == '') return 'No Remote';
    if (detachedAt != '') return 'Fetch ${remote.remote}';
    if (remote.upstream == '') return 'Publish Branch';
    if (remote.behind > 0) return 'Pull ${remote.remote} ↓${remote.behind}${remote.ahead > 0 ? ' ↑${remote.ahead}' : ''}';
    if (remote.ahead > 0) return 'Push ${remote.remote} ↑${remote.ahead}';
    return 'Fetch ${remote.remote}';
  }

  void syncNow() {
    if (remote.remote == '') return;
    if (detachedAt != '') {
      error = fetchAll(repo);
    } else if (remote.upstream == '') {
      error = pushBranch(repo, remote.remote);
    } else if (remote.behind > 0) {
      error = pullMerge(repo);
    } else if (remote.ahead > 0) {
      error = pushBranch(repo, '');
    } else {
      error = fetchAll(repo);
    }
    _reload();
  }

  void refreshNow() {
    error = '';
    _reload();
  }

  void checkoutLocal(String name) {
    error = switchBranch(repo, name);
    _reload();
  }

  void checkoutRemoteBranch(String name) {
    error = checkoutRemote(repo, name);
    _reload();
  }

  void chooseRepo() {
    final picked = chooseFolder();
    if (picked != '') openRepo(picked);
  }

  // MARK: keyboard and wheel

  String _field() => editing == 1 ? pathDraft : (editing == 2 ? summary : details);

  void _setField(String value) {
    if (editing == 1) {
      pathDraft = value;
    } else if (editing == 2) {
      summary = value;
    } else {
      details = value;
    }
  }

  void _keyboard(Size size) {
    final text = keyboardText();
    final key = keyboardKey();
    if (startsWith(key, 'wheel ')) {
      _wheel(size, key);
      return;
    }
    if (editing == 0) return;
    if (key == 'Enter' || key == 'Return' || text == '\n' || text == '\r') {
      if (editing == 1) {
        openRepo(pathDraft);
        pathDraft = '';
      } else {
        commitNow();
      }
    } else if (key == 'Escape' || key == 'Blur') {
      editing = 0;
    } else if (key == 'Backspace' || key == 'BackSpace' || key == 'Back') {
      final current = _field();
      _setField(take(current, _previousStart(current, satSub(byteLength(current), 1))));
    } else if (text != '') {
      _setField(take('${_field()}$text', 500));
    }
  }

  /// "wheel <x> <y> <pixels>": the host's mouse wheel, scrolling the pane under the pointer.
  void _wheel(Size size, String key) {
    final parts = splitOn(key, ' ');
    final x = toFloat(intOr(fieldAt(parts, 1), 0));
    final y = toFloat(intOr(fieldAt(parts, 2), 0));
    final delta = toFloat(intOr(fieldAt(parts, 3), 0));
    if (repo == '' || y < toolbarH) return;
    final rightW = _rightWidth(size.width);
    final graphBottom = toolbarH + _graphHeight(size.height);
    if (x < sideW) {
      sideScroll = sideScroll - delta;
    } else if (x >= size.width - rightW) {
      rightScroll = rightScroll - delta;
    } else if (selectedFile != '' && y >= graphBottom) {
      diffScroll = diffScroll - delta;
    } else {
      graphScroll = graphScroll - delta;
    }
  }

  double _rightWidth(double width) => width > 1100.0 ? 420.0 : 340.0;

  double _graphHeight(double height) => selectedFile == '' ? height - toolbarH : (height - toolbarH) * 0.58;

  // MARK: building blocks

  Widget _slot(double left, double top, double width, double height, Widget child) =>
    Positioned(left: left, top: top, width: width, height: height, child: child);

  Widget _fill(int color, double radius) => Container(
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
  );

  Widget _label(String text, double size, int color) => Text(text,
    style: TextStyle(fontSize: size, color: color), softWrap: false, overflow: TextOverflow.ellipsis);

  Widget _bold(String text, double size, int color) => Text(text,
    style: TextStyle(fontSize: size, color: color, weight: 700), softWrap: false, overflow: TextOverflow.ellipsis);

  Widget _right(String text, double size, int color) => Text(text,
    style: TextStyle(fontSize: size, color: color), softWrap: false, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right);

  /// Text placed in a box `height` tall, near its vertical middle.
  Widget _line(double left, double top, double width, double height, Widget text) => Positioned(
    left: left, top: top + (height - 18.0) / 2.0, width: width, height: 20.0, child: text);

  Widget _buttonFace(String label, int background, int ink) => Container(
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6.0)),
    alignment: Alignment.center,
    child: Text(label, style: TextStyle(fontSize: 13.0, color: ink, weight: 600), softWrap: false),
  );

  /// A text box; typing goes to it while `editing == id`.
  Widget _input(double left, double top, double width, double height, int id, String value, String hint) {
    final focused = editing == id;
    final shown = focused ? '$value|' : (value == '' ? hint : value);
    return _slot(left, top, width, height, GestureDetector(
      onTap: () => setState(() { editing = id; }),
      child: Container(
        decoration: BoxDecoration(
          color: colWhite,
          border: Border.all(color: focused ? colAccent : colBorder, width: focused ? 2.0 : 1.0),
          borderRadius: BorderRadius.circular(6.0),
        ),
        padding: EdgeInsets.only(left: 10.0, top: (height - 18.0) / 2.0, right: 10.0),
        child: _label(shown, 14.0, focused || value != '' ? colInk : colMuted),
      ),
    ));
  }

  /// A scrolling pane: its children are positioned relative to the pane and clipped to it.
  Widget _pane(double left, double top, double width, double height, int color, List<Widget> children) => _slot(
    left, top, width, height,
    ClipRect(child: Container(color: color, width: width, height: height, child: Stack(children: children))),
  );

  // MARK: screens

  @override
  Widget build(BuildContext context) {
    if (!loaded) _load();
    final size = MediaQuery.sizeOf(context);
    _keyboard(size);
    setTextFocus(editing != 0);
    final body = repo == '' ? _welcome(size) : _workspace(size);
    return MaterialApp(
      title: 'RepoDeck', theme: ThemeData.light(),
      home: Scaffold(
        body: Container(color: colBackground, width: size.width, height: size.height, child: Stack(children: body)),
      ),
    );
  }

  List<Widget> _welcome(Size size) {
    final width = 560.0 < size.width - 40.0 ? 560.0 : size.width - 40.0;
    final left = (size.width - width) / 2.0;
    List<Widget> items = [
      _line(left, 60.0, width, 44.0, _bold('RepoDeck', 30.0, colInk)),
      _line(left, 110.0, width, 24.0, _label('A git client in Osprey on Flosprey. Open a repository to begin.', 14.0, colMuted)),
      _input(left, 150.0, width - 190.0, 40.0, 1, pathDraft, 'Path to a repository, then Enter'),
      _slot(left + width - 180.0, 150.0, 84.0, 40.0, GestureDetector(
        onTap: () => setState(() { openRepo(pathDraft); pathDraft = ''; }),
        child: _buttonFace('Open', colAccent, colWhite))),
      _slot(left + width - 90.0, 150.0, 90.0, 40.0, GestureDetector(
        onTap: () => setState(() { chooseRepo(); }),
        child: _buttonFace('Choose…', colHover, colInk))),
    ];
    if (error != '') items = listAppend(items, _line(left, 200.0, width, 24.0, _label(error, 13.0, colDel)));
    items = listAppend(items, _line(left, 240.0, width, 24.0, _bold('REPOSITORIES (${listLength(repos)})', 12.0, colMuted)));
    final shown = listTake(repos, asInt(maxRows(size.height - 280.0, 34.0)));
    for (var row = 0; row < listLength(shown); row++) {
      final path = fieldAt(shown, row);
      final top = 270.0 + toFloat(row) * 34.0;
      items = cat(items, [
        _slot(left, top, width - 40.0, 30.0, GestureDetector(
          onTap: () => setState(() { openRepo(path); }),
          child: Container(
            decoration: BoxDecoration(color: colPanel, borderRadius: BorderRadius.circular(6.0)),
            padding: EdgeInsets.only(left: 10.0, top: 6.0, right: 10.0),
            child: _label('${baseName(path)}   $path', 13.0, colInk)))),
        _slot(left + width - 32.0, top, 30.0, 30.0, GestureDetector(
          onTap: () => setState(() { forget(path); }),
          child: _buttonFace('x', colHover, colDel))),
      ]);
    }
    return items;
  }

  double maxRows(double height, double rowHeight) => height < rowHeight ? 1.0 : height / rowHeight;

  List<Widget> _workspace(Size size) {
    final width = size.width;
    final height = size.height;
    final rightW = _rightWidth(width);
    final centerW = width - sideW - rightW;
    final graphH = _graphHeight(height);
    final diffH = height - toolbarH - graphH;
    return cat(cat(cat(cat(
      _toolbar(width),
      _sidebar(0.0, toolbarH, sideW, height - toolbarH)),
      _graphPane(sideW, toolbarH, centerW, graphH)),
      _rightPane(width - rightW, toolbarH, rightW, height - toolbarH)),
      selectedFile == '' ? [] : _diffPane(sideW, toolbarH + graphH, centerW, diffH));
  }

  List<Widget> _toolbar(double width) {
    final name = baseName(repo);
    final where = detachedAt != '' ? 'detached at $detachedAt' : branch;
    final chipW = 28.0 + toFloat(length(where)) * 7.0;
    final syncW = 190.0;
    final refreshW = 84.0;
    final errorLeft = 290.0 + (chipW > 240.0 ? 240.0 : chipW) + 16.0;
    return [
      _slot(0.0, 0.0, width, toolbarH, Container(color: colPanel)),
      _slot(0.0, toolbarH - 1.0, width, 1.0, Container(color: colBorder)),
      _slot(12.0, 10.0, 80.0, 32.0, GestureDetector(
        onTap: () => setState(() { closeRepo(); }),
        child: _buttonFace('Repos', colHover, colInk))),
      _line(106.0, 0.0, 170.0, toolbarH, _bold(name, 16.0, colInk)),
      _slot(290.0, 12.0, chipW > 240.0 ? 240.0 : chipW, 28.0,
        Container(
          decoration: BoxDecoration(color: colSelected, borderRadius: BorderRadius.circular(14.0)),
          padding: EdgeInsets.only(left: 12.0, top: 5.0, right: 12.0),
          child: _bold(where, 13.0, colAccent))),
      _line(errorLeft, 0.0, width - errorLeft - syncW - refreshW - 40.0, toolbarH, _label(error, 13.0, colDel)),
      _slot(width - 12.0 - syncW - 8.0 - refreshW, 10.0, refreshW, 32.0, GestureDetector(
        onTap: () => setState(() { refreshNow(); }),
        child: _buttonFace('Refresh', colHover, colInk))),
      _slot(width - 12.0 - syncW, 10.0, syncW, 32.0, GestureDetector(
        onTap: () => setState(() { syncNow(); }),
        child: _buttonFace(syncTitle(), remote.remote == '' ? colHover : colAccent, remote.remote == '' ? colMuted : colWhite))),
    ];
  }

  // MARK: sidebar

  List<Widget> _sidebar(double left, double top, double width, double height) {
    final rows = sideRows(refs, branch);
    final total = listLength(rows);
    sideScroll = clampScroll(sideScroll, toFloat(total) * sideRowH, height);
    final first = asInt(sideScroll / sideRowH);
    final last = min(total, satAdd(first, satAdd(asInt(height / sideRowH), 2)));
    List<Widget> items = [];
    for (var index = first; index < last; index++) {
      final row = fieldRow(rows, index);
      final y = toFloat(index) * sideRowH - sideScroll;
      final hash = row.hash;
      final name = row.title;
      final kind = row.kind;
      if (kind == 0) {
        items = listAppend(items, _line(12.0, y, width - 24.0, sideRowH, _bold(row.title, 11.0, colMuted)));
        continue;
      }
      final selected = hash != '' && hash == selectedCommit;
      final counts = (row.ahead > 0 ? '↑${row.ahead}' : '') + (row.behind > 0 ? ' ↓${row.behind}' : '');
      final buttonW = kind == 1 ? 56.0 : (kind == 2 ? 74.0 : 0.0);
      final showButton = (kind == 1 && !row.current) || kind == 2;
      items = cat(items, [
        _slot(0.0, y, width, sideRowH, GestureDetector(
          onTap: () => setState(() { _pickRef(hash); }),
          child: Container(color: selected ? colSelected : colPanel))),
        _line(12.0, y, width - 24.0 - (showButton ? buttonW + 4.0 : 0.0) - 44.0, sideRowH,
          row.current ? _bold(name, 13.0, colAccent) : _label(name, 13.0, colInk)),
        _line(width - 12.0 - (showButton ? buttonW + 4.0 : 0.0) - 44.0, y, 44.0, sideRowH, _right(counts, 11.0, colMuted)),
      ]);
      if (showButton) {
        items = listAppend(items, _slot(width - 8.0 - buttonW, y + 3.0, buttonW, sideRowH - 6.0, GestureDetector(
          onTap: () => setState(() { if (kind == 1) { checkoutLocal(name); } else { checkoutRemoteBranch(name); } }),
          child: _buttonFace(kind == 1 ? 'Switch' : 'Checkout', colHover, colInk))));
      }
    }
    return [
      _slot(width, top, 1.0, height, Container(color: colBorder)),
      _pane(left, top, width, height, colPanel, items),
    ];
  }

  SideRow fieldRow(List<SideRow> rows, int index) => switch (listGet(rows, index)) {
    Success(value: final row) => row,
    Error(message: _) => SideRow(kind: 0, title: '', hash: '', current: false, ahead: 0, behind: 0),
  };

  // MARK: graph

  GraphRow graphAt(int index) => switch (listGet(graph, index)) {
    Success(value: final row) => row,
    Error(message: _) => GraphRow(column: 0, color: 0, top: [], bottom: []),
  };

  Commit commitAt(int index) => switch (listGet(commits, index)) {
    Success(value: final commit) => commit,
    Error(message: _) => Commit(hash: '', author: '', when: '', subject: '', body: '', parents: [], refs: [], isHead: false),
  };

  double _laneX(int lane) => lanePad + toFloat(lane) * laneW;

  Widget _bar(double left, double top, double width, double height, int color) =>
    Positioned(left: left, top: top, width: width, height: height, child: Container(color: color));

  List<Widget> _lines(GraphRow row, double top) {
    final mid = top + graphRowH / 2.0;
    List<Widget> bars = [];
    for (final line in row.top) {
      final x = _laneX(line.from);
      final color = laneColor(line.color);
      bars = listAppend(bars, _bar(x - 1.0, top, 2.0, graphRowH / 2.0 + 1.0, color));
      if (line.from != line.to) {
        final target = _laneX(line.to);
        bars = listAppend(bars, _bar(min(x, target) - 1.0, mid - 1.0, (x - target).abs() + 2.0, 2.0, color));
      }
    }
    for (final line in row.bottom) {
      final x = _laneX(line.from);
      final target = _laneX(line.to);
      final color = laneColor(line.color);
      if (line.from != line.to) {
        bars = listAppend(bars, _bar(min(x, target) - 1.0, mid - 1.0, (x - target).abs() + 2.0, 2.0, color));
      }
      bars = listAppend(bars, _bar(target - 1.0, mid, 2.0, graphRowH / 2.0, color));
    }
    return bars;
  }

  Widget _dot(double x, double mid, int color, bool filled, bool head) {
    final size = head ? 14.0 : 10.0;
    return Positioned(left: x - size / 2.0, top: mid - size / 2.0, width: size, height: size,
      child: Container(decoration: BoxDecoration(
        color: filled ? color : colWhite,
        border: Border.all(color: head ? colInk : color, width: 2.0),
        borderRadius: BorderRadius.circular(size / 2.0))));
  }

  Widget _chip(double left, double top, double width, String name, int kind) => Positioned(
    left: left, top: top + 5.0, width: width, height: 18.0,
    child: Container(
      decoration: BoxDecoration(color: kind == 0 ? colAccent : (kind == 2 ? 0xFF9A6700 : 0xFF6E7781), borderRadius: BorderRadius.circular(9.0)),
      padding: EdgeInsets.only(left: 8.0, top: 2.0, right: 6.0),
      child: Text(name, style: TextStyle(fontSize: 11.0, color: colWhite, weight: 600), softWrap: false, overflow: TextOverflow.ellipsis)));

  List<Widget> _graphPane(double left, double top, double width, double height) {
    final hasWip = listLength(changes) > 0;
    final total = satAdd(listLength(commits), hasWip ? 1 : 0);
    graphScroll = clampScroll(graphScroll, toFloat(total) * graphRowH, height);
    final first = asInt(graphScroll / graphRowH);
    final last = min(total, satAdd(first, satAdd(asInt(height / graphRowH), 2)));
    final lanesW = lanePad * 2.0 + toFloat(min(laneCount, 12)) * laneW;
    final showMeta = width > 720.0;
    final whenW = 96.0;
    final authorW = 130.0;
    final textRight = showMeta ? width - whenW - authorW - 24.0 : width - 12.0;
    List<Widget> items = [];
    for (var index = first; index < last; index++) {
      final y = toFloat(index) * graphRowH - graphScroll;
      final isWip = hasWip && index == 0;
      if (isWip) {
        final head = filterList(mapList(commits, (commit) => commit), (commit) => commit.isHead);
        final column = listLength(head) > 0 ? _headColumn() : 0;
        items = cat(items, [
          _slot(0.0, y, width, graphRowH, GestureDetector(
            onTap: () => setState(() { _select(wip); }),
            child: Container(color: selectedCommit == wip ? colSelected : colPanel))),
          _dot(_laneX(column), y + graphRowH / 2.0, colMuted, false, false),
          _line(lanesW, y, width - lanesW - 12.0, graphRowH,
            _bold('Uncommitted changes (${listLength(changes)})', 13.0, colMuted)),
        ]);
        continue;
      }
      final at = hasWip ? satSub(index, 1) : index;
      final commit = commitAt(at);
      final row = graphAt(at);
      final hash = commit.hash;
      final selected = hash == selectedCommit;
      items = cat(items, [
        _slot(0.0, y, width, graphRowH, GestureDetector(
          onTap: () => setState(() { _select(hash); }),
          child: Container(color: selected ? colSelected : colPanel))),
      ]);
      items = cat(items, _lines(row, y));
      items = listAppend(items, _dot(_laneX(row.column), y + graphRowH / 2.0, laneColor(row.color), listLength(commit.parents) < 2, commit.isHead));
      var x = lanesW;
      for (final ref in listTake(commit.refs, 3)) {
        final chipW = min(150.0, 20.0 + toFloat(length(ref.name)) * 6.4);
        if (x + chipW < textRight) {
          items = listAppend(items, _chip(x, y, chipW, ref.name, ref.kind));
          x = x + chipW + 4.0;
        }
      }
      items = listAppend(items, _line(x, y, textRight - x, graphRowH, _label(commit.subject, 13.0, colInk)));
      if (showMeta) {
        items = cat(items, [
          _line(width - whenW - authorW - 12.0, y, authorW, graphRowH, _label(commit.author, 12.0, colMuted)),
          _line(width - whenW - 4.0, y, whenW, graphRowH, _label(commit.when, 12.0, colMuted)),
        ]);
      }
    }
    return [_pane(left, top, width, height, colPanel, items)];
  }

  int _headColumn() {
    var column = 0;
    for (var i = 0; i < listLength(commits); i++) {
      if (commitAt(i).isHead) column = graphAt(i).column;
    }
    return column;
  }

  // MARK: details and files

  List<Widget> _rightPane(double left, double top, double width, double height) {
    final isWip = selectedCommit == wip;
    final commit = _commitNamed(selectedCommit);
    if (selectedCommit == '') {
      return [_pane(left, top, width, height, colPanel, [_line(16.0, 16.0, width - 32.0, 24.0, _label('Nothing selected', 14.0, colMuted))])];
    }
    final headerH = isWip ? 232.0 : 160.0;
    List<Widget> header = isWip ? _wipHeader(width) : _commitHeader(commit, width);
    final listH = height - headerH;
    rightScroll = clampScroll(rightScroll, toFloat(listLength(files)) * fileRowH, listH);
    final first = asInt(rightScroll / fileRowH);
    final last = min(listLength(files), satAdd(first, satAdd(asInt(listH / fileRowH), 2)));
    List<Widget> rows = [];
    for (var index = first; index < last; index++) {
      final change = fileAt(index);
      final y = toFloat(index) * fileRowH - rightScroll;
      final path = change.path;
      final selected = path == selectedFile;
      final badge = change.badge;
      final textLeft = isWip ? 70.0 : 40.0;
      rows = cat(rows, [
        _slot(0.0, y, width, fileRowH, GestureDetector(
          onTap: () => setState(() { _selectFile(path); }),
          child: Container(color: selected ? colSelected : colPanel))),
        _line(textLeft - 24.0, y, 18.0, fileRowH, _bold(badge, 13.0, badgeColor(badge))),
        _line(textLeft, y, width - textLeft - 12.0, fileRowH,
          _label(dirName(path) == '' ? baseName(path) : '${baseName(path)}   ${dirName(path)}', 13.0, colInk)),
      ]);
      if (isWip) {
        rows = listAppend(rows, _slot(12.0, y + 6.0, 16.0, 16.0, GestureDetector(
          onTap: () => setState(() { toggleStage(change); }),
          child: Container(decoration: BoxDecoration(
            color: change.isStaged ? colAccent : colWhite,
            border: Border.all(color: change.isStaged ? colAccent : colMuted, width: 1.5),
            borderRadius: BorderRadius.circular(3.0)),
            alignment: Alignment.center,
            child: change.isStaged ? Text('✓', style: TextStyle(fontSize: 11.0, color: colWhite, weight: 700)) : SizedBox.shrink()))));
      }
    }
    return [
      _slot(left, top, 1.0, height, Container(color: colBorder)),
      _pane(left + 1.0, top, width - 1.0, headerH, colPanel, header),
      _slot(left + 1.0, top + headerH - 1.0, width - 1.0, 1.0, Container(color: colBorder)),
      _pane(left + 1.0, top + headerH, width - 1.0, listH, colPanel, rows),
    ];
  }

  Change fileAt(int index) => switch (listGet(files, index)) {
    Success(value: final change) => change,
    Error(message: _) => Change(status: '  ', path: ''),
  };

  List<Widget> _wipHeader(double width) {
    final staged = stagedCount();
    return [
      _line(16.0, 8.0, width - 32.0, 28.0, _bold('Uncommitted changes', 15.0, colInk)),
      _line(16.0, 34.0, width - 32.0, 20.0, _label('${listLength(changes)} changed, $staged staged', 12.0, colMuted)),
      _slot(16.0, 62.0, 96.0, 28.0, GestureDetector(
        onTap: () => setState(() { stageEverything(); }),
        child: _buttonFace('Stage all', colHover, colInk))),
      _slot(120.0, 62.0, 108.0, 28.0, GestureDetector(
        onTap: () => setState(() { unstageEverything(); }),
        child: _buttonFace('Unstage all', colHover, colInk))),
      _input(16.0, 104.0, width - 32.0, 36.0, 2, summary, 'Summary (required)'),
      _input(16.0, 148.0, width - 32.0, 36.0, 3, details, 'Description'),
      _slot(16.0, 192.0, width - 32.0, 32.0, GestureDetector(
        onTap: () => setState(() { commitNow(); }),
        child: _buttonFace(staged == 0 ? 'Commit' : 'Commit $staged file${staged == 1 ? '' : 's'}', staged == 0 ? colHover : colAccent, staged == 0 ? colMuted : colWhite))),
    ];
  }

  List<Widget> _commitHeader(Commit? commit, double width) {
    if (commit == null) return [];
    final parentText = listLength(commit.parents) == 0 ? 'Root commit' : 'Parents: ${join(mapList(commit.parents, (parent) => take(parent, 7)), ' ')}';
    final bodyLines = listTake(lines(commit.body), 4);
    List<Widget> header = [
      _line(16.0, 8.0, width - 32.0, 28.0, _bold(commit.subject, 15.0, colInk)),
      _line(16.0, 36.0, width - 32.0, 20.0, _label('${take(commit.hash, 7)}  ·  ${commit.author}  ·  ${commit.when}', 12.0, colMuted)),
      _line(16.0, 56.0, width - 32.0, 20.0, _label(parentText, 12.0, colMuted)),
    ];
    for (var i = 0; i < listLength(bodyLines); i++) {
      header = listAppend(header, _line(16.0, 84.0 + toFloat(i) * 17.0, width - 32.0, 18.0, _label(fieldAt(bodyLines, i), 13.0, colInk)));
    }
    return header;
  }

  // MARK: diff

  DiffLine diffAt(int index) => switch (listGet(diffLines, index)) {
    Success(value: final line) => line,
    Error(message: _) => DiffLine(kind: 4, before: -1, after: -1, text: ''),
  };

  String _number(int value) => value < 0 ? '' : '$value';

  List<Widget> _diffPane(double left, double top, double width, double height) {
    final headerH = 32.0;
    final listH = height - headerH;
    diffScroll = clampScroll(diffScroll, toFloat(listLength(diffLines)) * diffRowH, listH);
    final first = asInt(diffScroll / diffRowH);
    final last = min(listLength(diffLines), satAdd(first, satAdd(asInt(listH / diffRowH), 2)));
    List<Widget> rows = [];
    for (var index = first; index < last; index++) {
      final line = diffAt(index);
      final y = toFloat(index) * diffRowH - diffScroll;
      final background = switch (line.kind) {
        0 => colHunkBg,
        1 => colAddBg,
        2 => colDelBg,
        _ => colPanel,
      };
      final ink = switch (line.kind) {
        0 => colHunk,
        1 => colAdd,
        2 => colDel,
        4 => colMuted,
        _ => colInk,
      };
      final sign = switch (line.kind) {
        1 => '+',
        2 => '-',
        _ => ' ',
      };
      rows = cat(rows, [
        _slot(0.0, y, width, diffRowH, Container(color: background)),
        _line(4.0, y, 40.0, diffRowH, _right(_number(line.before), 11.0, colMuted)),
        _line(48.0, y, 40.0, diffRowH, _right(_number(line.after), 11.0, colMuted)),
        _line(98.0, y, width - 106.0, diffRowH, _label('$sign ${line.text}', 12.0, ink)),
      ]);
    }
    final stats = '+${diffAdded(diffLines)}  -${diffRemoved(diffLines)}';
    return [
      _slot(left, top, width, 1.0, Container(color: colBorder)),
      _pane(left, top + 1.0, width, headerH - 1.0, colBackground, [
        _line(12.0, 0.0, width - 140.0, headerH, _bold(selectedFile, 13.0, colInk)),
        _line(width - 120.0, 0.0, 108.0, headerH, _right(stats, 12.0, colMuted)),
      ]),
      _pane(left, top + headerH, width, listH, colPanel, rows),
    ];
  }
}

void main() {
  runApp(const RepoDeckApp());
}
