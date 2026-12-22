// osprey: namespace=flutter_app
// osprey: module=Git

import 'package:flutter/material.dart';
import 'host_process.dart';

/// Everything here shells out to /usr/bin/git, one synchronous call at a time.

class GitOut {
  final bool ok;
  final String out;
  final String err;
  const GitOut({required this.ok, required this.out, required this.err});
}

/// One changed file: a two-letter porcelain status (" M", "A ", "??") and its path.
class Change {
  final String status;
  final String path;
  const Change({required this.status, required this.path});

  bool get isUntracked => status == '??';
  bool get isStaged => take(status, 1) != ' ' && take(status, 1) != '?';
  String get badge => changeBadge(status);
}

/// kind: 0 local branch, 1 remote branch, 2 tag.
class GitRef {
  final String name;
  final int kind;
  const GitRef({required this.name, required this.kind});
}

class RefEntry {
  final String id;
  final String name;
  final int kind;
  final String hash;
  final int ahead;
  final int behind;
  const RefEntry({required this.id, required this.name, required this.kind, required this.hash,
    required this.ahead, required this.behind});
}

class Commit {
  final String hash;
  final String author;
  final String when;
  final String subject;
  final String body;
  final List<String> parents;
  final List<GitRef> refs;
  final bool isHead;
  const Commit({required this.hash, required this.author, required this.when, required this.subject,
    required this.body, required this.parents, required this.refs, required this.isHead});
}

class RefList {
  final List<RefEntry> branches;
  final List<RefEntry> remotes;
  final List<RefEntry> tags;
  final List<Commit> stashes;
  const RefList({this.branches = const [], this.remotes = const [], this.tags = const [], this.stashes = const []});
}

/// How the current branch relates to its remote; empty strings mean "none".
class RemoteStatus {
  final String remote;
  final String upstream;
  final int ahead;
  final int behind;
  const RemoteStatus({this.remote = '', this.upstream = '', this.ahead = 0, this.behind = 0});
}

// MARK: small string helpers

String _code(int point) => switch (fromCodePoint(point)) {
  Success(value: final text) => text,
  Error(message: _) => '',
};

String unitSep() => _code(31);
String recordSep() => _code(30);

List<String> splitOn(String text, String separator) => switch (split(text, separator)) {
  Success(value: final parts) => parts,
  Error(message: _) => [text],
};

String fieldAt(List<String> fields, int index) => switch (listGet(fields, index)) {
  Success(value: final field) => field,
  Error(message: _) => '',
};

int intOr(String text, int fallback) => switch (parseInt(trim(text))) {
  Success(value: final number) => number,
  Error(message: _) => fallback,
};

String baseName(String path) {
  final parts = splitOn(path, '/');
  return fieldAt(parts, satSub(listLength(parts), 1));
}

String dirName(String path) {
  final parts = splitOn(path, '/');
  return join(listTake(parts, satSub(listLength(parts), 1)), '/');
}

String changeBadge(String status) {
  final x = take(status, 1);
  final y = switch (substring(status, 1, 2)) {
    Success(value: final letter) => letter,
    Error(message: _) => ' ',
  };
  if (x == '?') return 'U';
  if (x == 'A' || y == 'A') return 'A';
  if (x == 'D' || y == 'D') return 'D';
  if (x == 'R' || y == 'R') return 'R';
  return 'M';
}

// MARK: running git

int _indexOr(String text, String needle) => switch (indexOf(text, needle)) {
  Success(value: final at) => at,
  Error(message: _) => 0,
};

String replaceAll(String text, String from, String to) => switch (replace(text, from, to)) {
  Success(value: final result) => result,
  Error(message: _) => text,
};

/// One argument, quoted for /bin/sh.
String shellQuote(String arg) {
  final quote = "'";
  final escaped = replaceAll(arg, quote, "'\\''");
  return '$quote$escaped$quote';
}

/// Runs a shell command through the host. Its reply is "<exit code>\n<stderr bytes>\n<stderr><stdout>".
GitOut runCommand(String command, List<int> okCodes) {
  final reply = runShell(command);
  final first = _indexOr(reply, '\n');
  final code = intOr(take(reply, first), -1);
  final rest = drop(reply, satAdd(first, 1));
  final second = _indexOr(rest, '\n');
  final errorBytes = intOr(take(rest, second), 0);
  final body = drop(rest, satAdd(second, 1));
  final err = trim(take(body, errorBytes));
  final ok = listContains(okCodes, code);
  return GitOut(ok: ok, out: drop(body, errorBytes), err: ok ? '' : (err == '' ? 'git failed (exit $code)' : err));
}

GitOut runGitCodes(String repo, List<String> args, List<int> okCodes) {
  final quoted = join(mapList(args, (arg) => shellQuote(arg)), ' ');
  return runCommand('GIT_TERMINAL_PROMPT=0 GIT_OPTIONAL_LOCKS=0 /usr/bin/git -c core.quotepath=false -C ${shellQuote(repo)} $quoted', okCodes);
}

GitOut runGit(String repo, List<String> args) => runGitCodes(repo, args, [0]);

/// Runs a git command that changes something: '' on success, else git's message.
String gitAct(String repo, List<String> args) {
  final result = runGit(repo, args);
  return result.ok ? '' : result.err;
}

// MARK: repository

/// The repository's top-level folder for any path inside it, '' when there is none.
String repoRoot(String path) {
  final result = runGit(path, ['rev-parse', '--show-toplevel']);
  return result.ok ? trim(result.out) : '';
}

bool hasHead(String repo) => runGit(repo, ['rev-parse', '--verify', '-q', 'HEAD']).ok;

/// The checked-out branch, '' when HEAD is detached.
String currentBranch(String repo) {
  final result = runGit(repo, ['symbolic-ref', '--short', '-q', 'HEAD']);
  return result.ok ? trim(result.out) : '';
}

String shortHead(String repo) {
  final result = runGit(repo, ['rev-parse', '--short', '--verify', '-q', 'HEAD']);
  return result.ok ? trim(result.out) : '';
}

int _trackCount(String track, String word) {
  var found = 0;
  for (final piece in splitOn(track, ', ')) {
    final text = trim(piece);
    if (startsWith(text, '$word ')) found = intOr(drop(text, satAdd(length(word), 1)), 0);
  }
  return found;
}

RefEntry? _parseRef(String line) {
  final fields = splitOn(line, unitSep());
  // Symbolic refs ("origin/HEAD") only repeat another entry.
  if (listLength(fields) < 5 || fieldAt(fields, 4) != '') return null;
  final full = fieldAt(fields, 0);
  final kind = startsWith(full, 'refs/heads/') ? 0 : (startsWith(full, 'refs/tags/') ? 2 : 1);
  final name = join(listDrop(splitOn(full, '/'), 2), '/');
  final target = fieldAt(fields, 2) == '' ? fieldAt(fields, 1) : fieldAt(fields, 2);
  final track = fieldAt(fields, 3);
  return RefEntry(id: full, name: name, kind: kind, hash: target,
    ahead: _trackCount(track, 'ahead'), behind: _trackCount(track, 'behind'));
}

List<Commit> _stashes(String repo) {
  final result = runGit(repo, ['stash', 'list', '--format=%H%x1f%P%x1f%an%x1f%ar%x1f%gs%x1e']);
  if (!result.ok) return [];
  return foldList(splitOn(result.out, recordSep()), [], (found, record) {
    final fields = splitOn(trim(record), unitSep());
    if (listLength(fields) < 5) return found;
    return listAppend(found, Commit(hash: fieldAt(fields, 0), author: fieldAt(fields, 2), when: fieldAt(fields, 3),
      subject: fieldAt(fields, 4), body: '', parents: [], refs: [], isHead: false));
  });
}

/// Everything the ref sidebar lists.
RefList loadRefs(String repo) {
  final format = '--format=%(refname)%1f%(objectname)%1f%(*objectname)%1f%(upstream:track,nobracket)%1f%(symref)';
  final result = runGit(repo, ['for-each-ref', format, '--sort=version:refname', 'refs/heads', 'refs/remotes', 'refs/tags']);
  List<RefEntry> entries = [];
  if (result.ok) {
    for (final line in lines(result.out)) {
      final entry = _parseRef(line);
      if (entry != null) entries = listAppend(entries, entry);
    }
  }
  return RefList(
    branches: filterList(entries, (entry) => entry.kind == 0),
    remotes: filterList(entries, (entry) => entry.kind == 1),
    tags: filterList(entries, (entry) => entry.kind == 2),
    stashes: _stashes(repo),
  );
}

// MARK: working tree

/// Uncommitted changes: staged, unstaged and untracked files.
List<Change> loadChanges(String repo) {
  final result = runGit(repo, ['status', '--porcelain=v1', '--untracked-files=all']);
  if (!result.ok) return [];
  return foldList(lines(result.out), [], (found, line) {
    if (length(line) < 4) return found;
    final status = take(line, 2);
    final rest = drop(line, 3);
    final arrow = switch (indexOf(rest, ' -> ')) {
      Success(value: final at) => at,
      Error(message: _) => -1,
    };
    // A rename lists "old -> new"; the new path is the one that exists.
    final path = arrow >= 0 ? drop(rest, satAdd(arrow, 4)) : rest;
    return listAppend(found, Change(status: status, path: path));
  });
}

/// Unified diff of one file against HEAD (working tree and index).
String changeDiff(String repo, Change change) {
  if (change.isUntracked) {
    // `--no-index` exits with 1 when the files differ.
    final result = runGitCodes(repo, ['diff', '--no-index', '--', '/dev/null', change.path], [0, 1]);
    return result.ok ? result.out : result.err;
  }
  final args = hasHead(repo) ? ['diff', 'HEAD', '--', change.path] : ['diff', '--cached', '--', change.path];
  final result = runGit(repo, args);
  return result.ok ? result.out : result.err;
}

String stagePaths(String repo, List<String> paths) => gitAct(repo, listConcat(['add', '-A', '--'], paths));

String unstagePaths(String repo, List<String> paths) => hasHead(repo)
  ? gitAct(repo, listConcat(['restore', '--staged', '--'], paths))
  : gitAct(repo, listConcat(['rm', '--cached', '-r', '-q', '--'], paths));

String stageAll(String repo) => gitAct(repo, ['add', '-A']);

String unstageAll(String repo) => hasHead(repo)
  ? gitAct(repo, ['reset', '-q'])
  : gitAct(repo, ['rm', '--cached', '-r', '-q', '.']);

/// Commits what is staged; `description` may be empty.
String commitStaged(String repo, String summary, String description) {
  final args = ['commit', '-q', '-m', summary];
  return gitAct(repo, trim(description) == '' ? args : listConcat(args, ['-m', description]));
}

// MARK: remote

RemoteStatus remoteStatus(String repo) {
  final remotesResult = runGit(repo, ['remote']);
  final remotes = remotesResult.ok ? lines(remotesResult.out) : [];
  if (listLength(remotes) == 0) return RemoteStatus();
  final upstreamResult = runGit(repo, ['rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{upstream}']);
  final upstream = upstreamResult.ok ? trim(upstreamResult.out) : '';
  final fallback = listContains(remotes, 'origin') ? 'origin' : fieldAt(remotes, 0);
  if (upstream == '') return RemoteStatus(remote: fallback);
  final owners = filterList(remotes, (name) => startsWith(upstream, '$name/'));
  final remote = listLength(owners) > 0 ? fieldAt(owners, 0) : fallback;
  var ahead = 0;
  var behind = 0;
  final counts = runGit(repo, ['rev-list', '--left-right', '--count', '@{upstream}...HEAD']);
  if (counts.ok) {
    // Left side = only on the upstream (behind), right side = only on HEAD (ahead).
    final parts = splitOn(trim(replaceAll(counts.out, '\t', ' ')), ' ');
    if (listLength(parts) == 2) {
      behind = intOr(fieldAt(parts, 0), 0);
      ahead = intOr(fieldAt(parts, 1), 0);
    }
  }
  return RemoteStatus(remote: remote, upstream: upstream, ahead: ahead, behind: behind);
}

String fetchAll(String repo) => gitAct(repo, ['fetch', '--all', '--prune', '-q']);

/// Fetches and merges the upstream into the current branch (no editor, merge rather than rebase).
String pullMerge(String repo) => gitAct(repo, ['pull', '--no-rebase', '--no-edit', '-q']);

/// Pushes the current branch; with a `remote` the branch is published there and starts tracking it.
String pushBranch(String repo, String remote) =>
  remote == '' ? gitAct(repo, ['push']) : gitAct(repo, ['push', '-u', remote, 'HEAD']);

String switchBranch(String repo, String name) => gitAct(repo, ['switch', '-q', name]);

/// Checks out a remote branch such as "origin/feature" through a local branch of the same name.
String checkoutRemote(String repo, String name) {
  final remotesResult = runGit(repo, ['remote']);
  final remotes = remotesResult.ok ? lines(remotesResult.out) : [];
  final owners = filterList(remotes, (remote) => startsWith(name, '$remote/'));
  if (listLength(owners) == 0) return '$name does not belong to a known remote';
  final local = drop(name, satAdd(length(fieldAt(owners, 0)), 1));
  final existing = runGit(repo, ['rev-parse', '--verify', '-q', 'refs/heads/$local']);
  return existing.ok
    ? switchBranch(repo, local)
    : gitAct(repo, ['switch', '-q', '-c', local, '--track', 'refs/remotes/$name']);
}

// MARK: history

class Decoration {
  final List<GitRef> refs;
  final bool isHead;
  const Decoration({required this.refs, required this.isHead});
}

/// Parses `%D` with full ref names, e.g. "HEAD -> refs/heads/main, tag: refs/tags/v1".
Decoration parseDecoration(String text) {
  List<GitRef> refs = [];
  var isHead = false;
  for (final raw in splitOn(text, ', ')) {
    var entry = raw;
    if (entry == 'HEAD') isHead = true;
    if (startsWith(entry, 'HEAD -> ')) {
      isHead = true;
      entry = drop(entry, 8);
    }
    if (startsWith(entry, 'tag: ')) entry = drop(entry, 5);
    if (startsWith(entry, 'refs/heads/')) {
      refs = listAppend(refs, GitRef(name: drop(entry, 11), kind: 0));
    } else if (startsWith(entry, 'refs/tags/')) {
      refs = listAppend(refs, GitRef(name: drop(entry, 10), kind: 2));
    } else if (startsWith(entry, 'refs/remotes/') && !endsWith(entry, '/HEAD')) {
      // "origin/HEAD" only repeats the remote's default branch.
      refs = listAppend(refs, GitRef(name: drop(entry, 13), kind: 1));
    }
  }
  return Decoration(refs: refs, isHead: isHead);
}

Commit? _parseCommit(String record) {
  final fields = splitOn(trim(record), unitSep());
  if (listLength(fields) < 6 || fieldAt(fields, 0) == '') return null;
  final decoration = parseDecoration(fieldAt(fields, 2));
  return Commit(hash: fieldAt(fields, 0), author: fieldAt(fields, 3), when: fieldAt(fields, 4),
    subject: fieldAt(fields, 5), body: trim(fieldAt(fields, 6)),
    parents: filterList(splitOn(fieldAt(fields, 1), ' '), (parent) => parent != ''),
    refs: decoration.refs, isHead: decoration.isHead);
}

/// The most recent `limit` commits of all branches, remotes, tags and HEAD: newest first,
/// children always before their parents.
List<Commit> loadLog(String repo, int limit) {
  final format = '--pretty=format:%H%x1f%P%x1f%D%x1f%an%x1f%ar%x1f%s%x1f%b%x1e';
  final base = ['log', '-$limit', '--date-order', '--decorate=full', format, '--branches', '--remotes', '--tags'];
  final result = runGit(repo, hasHead(repo) ? listConcat(base, ['HEAD']) : base);
  if (!result.ok) return [];
  List<Commit> commits = [];
  for (final record in splitOn(result.out, recordSep())) {
    final commit = _parseCommit(record);
    if (commit != null) commits = listAppend(commits, commit);
  }
  return commits;
}

/// Files changed by a commit, against its first parent.
List<Change> commitFiles(String repo, String hash) {
  final isRoot = !runGit(repo, ['rev-parse', '--verify', '-q', '$hash^1']).ok;
  final range = isRoot ? ['--root', hash] : ['$hash^1', hash];
  final result = runGit(repo, listConcat(['diff-tree', '--no-commit-id', '--name-status', '-r', '-M'], range));
  if (!result.ok) return [];
  return foldList(lines(result.out), [], (found, line) {
    final parts = splitOn(line, '\t');
    if (listLength(parts) < 2) return found;
    // A rename or copy lists the old path, then the new one.
    return listAppend(found, Change(status: '${take(fieldAt(parts, 0), 1)} ', path: fieldAt(parts, satSub(listLength(parts), 1))));
  });
}

String commitDiff(String repo, String hash, String path) {
  final result = runGit(repo, ['show', '--format=', '-M', '-m', '--first-parent', hash, '--', path]);
  return result.ok ? result.out : result.err;
}
