# RepoDeck on Flosprey

A native macOS git client with a commit graph, written in Dart-flavor Osprey on [Flosprey](https://flosprey.dev/).
It shells out to `/usr/bin/git` for everything.

![RepoDeck showing a commit graph, the ref sidebar, uncommitted changes and a diff](docs/screenshot.png)

## Run (macOS, Apple silicon)

    ./run.sh [path-to-repo]

Needs `git`, `cargo`, `ninja`, Xcode, and Flutter's Material fonts (`flutter` on PATH, or `OSPREY_FLUTTER_FONTS`).
The first build compiles the renderer and is slow. The first run also clones Flosprey into `vendor/`.

## What it does

- Commit graph of all branches, remotes and tags, with ref labels; select a commit for its message, files and diff.
- Ref sidebar: local and remote branches (with ahead/behind), tags, stashes. `Switch` / `Checkout` change branch.
- Uncommitted changes: stage and unstage files or everything, write a summary and description, commit.
- Fetch, pull or push from one smart button that picks the right action.
- Repositories you open are remembered in `~/.osprey-repodeck.json` (override: `OSPREY_REPODECK_FILE`).
- Scroll with the mouse wheel over the sidebar, graph, file list or diff.

## Layout

| Path | What |
|---|---|
| `src/git.dart` | All git access: runs commands, parses refs, log, status, diffs |
| `src/graph.dart` | Commit graph lane layout |
| `src/diff.dart` | Unified diff parser |
| `src/store.dart` | The remembered-repositories JSON file, folder chooser |
| `src/theme.dart` | Colours |
| `src/app.dart` | State, keyboard and wheel handling, every screen |
| `native/` | Patched copy of Flosprey's macOS host, and the command runner (`native/README.md`) |
| `tests/` | Headless UI journeys against a throwaway repo: `tests/run.sh` |

## Test

    tests/run.sh

## Limits

- Git commands run synchronously, so the window waits during a slow fetch, pull or push.
