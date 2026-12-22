#!/usr/bin/env bash
# Builds a throwaway repository and runs the headless UI journeys against it.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
osprey=$("$here/vendor/flosprey/scripts/osprey-compiler.sh")

repo=$work/deckrepo
git init -q -b main "$repo"
cd "$repo"
git config user.name Tester && git config user.email tester@example.com
commit() { git add -A && git commit -q -m "$1"; }
echo first > a.txt && commit "Add a"
echo second > b.txt && commit "Add b"
git tag v1
for n in $(seq 1 60); do echo "$n" > "filler-$n.txt"; commit "Filler $n"; done
git switch -q -c feature HEAD~60
echo third > c.txt && commit "Add c"
git switch -q main
git merge -q --no-ff feature -m "Merge feature"
echo changed >> a.txt          # unstaged change
echo more >> b.txt && git add b.txt   # staged change
echo new > new.txt             # untracked

cd "$here"
"$osprey" build tests --no-warnings -o "$work/journeys"
export OSPREY_REPODECK_FILE=$work/repos.json
DECK_JOURNEY=repo DECK_REPO=$repo REPODECK_REPO=$repo "$work/journeys"

# What the journey did to the repository.
[ "$(git -C "$repo" log --format=%s -1 main)" = "Try it" ] || { echo "FAIL: commit missing on main"; exit 1; }
[ "$(git -C "$repo" branch --show-current)" = "feature" ] || { echo "FAIL: not on feature"; exit 1; }
echo "PASS: repository state"

rm -f "$work/repos.json"
DECK_JOURNEY=welcome DECK_REPO=$repo "$work/journeys"
grep -q deckrepo "$work/repos.json" || { echo "FAIL: repository not remembered"; exit 1; }
echo "PASS: repository remembered"
