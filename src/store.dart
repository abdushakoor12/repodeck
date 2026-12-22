// osprey: namespace=flutter_app
// osprey: module=Store

import 'package:flutter/material.dart';
import 'git.dart';

/// The repositories the user has added, kept in ~/.osprey-repodeck.json:
/// {"version": 1, "repos": ["/path/one", "/path/two"]}

String storeFile() => switch (env('OSPREY_REPODECK_FILE')) {
  Success(value: final path) => path,
  Error(message: _) => switch (env('HOME')) {
    Success(value: final home) => '$home/.osprey-repodeck.json',
    Error(message: _) => '',
  },
};

String homeFolder() => switch (env('HOME')) {
  Success(value: final home) => home,
  Error(message: _) => '',
};

String _swap(String text, String from, String to) => switch (replace(text, from, to)) {
  Success(value: final result) => result,
  Error(message: _) => text,
};

// Backslashes first, so the ones added by the later steps are left alone.
String _quoted(String text) {
  final escaped = _swap(_swap(_swap(_swap(_swap(text, '\\', '\\\\'), '"', '\\"'), '\n', '\\n'), '\r', '\\r'), '\t', '\\t');
  return '"$escaped"';
}

String serializeRepos(List<String> repos) {
  final items = mapList(repos, (path) => '    ${_quoted(path)}');
  final body = listLength(items) == 0 ? '[]' : '[\n${join(items, ',\n')}\n  ]';
  return '{\n  "version": 1,\n  "repos": $body\n}\n';
}

List<String> _reposIn(int document) {
  List<String> found = [];
  for (var row = 0; row < jsonLength(document, 'repos'); row++) {
    found = switch (jsonGet(document, 'repos[$row]')) {
      Success(value: final path) => listAppend(found, path),
      Error(message: _) => found,
    };
  }
  return found;
}

List<String> parseRepos(String text) {
  List<String> found = [];
  switch (jsonParse(text)) {
    case Success(value: final document):
      found = _reposIn(document);
      switch (jsonFree(document)) {
        case Success(value: _):
          break;
        case Error(message: _):
          break;
      }
    case Error(message: _):
      break;
  }
  return found;
}

List<String> loadRepos() => switch (readFile(storeFile())) {
  Success(value: final text) => parseRepos(text),
  Error(message: _) => [],
};

bool saveRepos(List<String> repos) => switch (writeFile(storeFile(), serializeRepos(repos))) {
  Success(value: _) => true,
  Error(message: _) => false,
};

/// The path with a leading "~" expanded.
String expandHome(String path) {
  if (path == '~') return homeFolder();
  if (startsWith(path, '~/')) return '${homeFolder()}${drop(path, 1)}';
  return path;
}

/// Asks macOS for a folder with its own chooser; '' when cancelled.
String chooseFolder() {
  final script = 'POSIX path of (choose folder with prompt "Open Repository")';
  final result = runCommand('/usr/bin/osascript -e ${shellQuote(script)}', [0]);
  return result.ok ? trim(result.out) : '';
}
