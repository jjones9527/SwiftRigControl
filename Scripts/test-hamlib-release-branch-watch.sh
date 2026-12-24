#!/usr/bin/env bash
# Offline fixture test for the release-branch section of hamlib-diff.sh.
# Builds a local "upstream" with master and a Hamlib-4.7 branch, clones it
# the way the workflow does, and checks that only the branch-only fix is
# reported and that a tag on the branch shows up in the tags section.
set -euo pipefail

TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

UP="$TMP/upstream"
git init -q -b master "$UP"
commit() { # file content subject
    mkdir -p "$(dirname "$UP/$1")"
    printf '%s\n' "$2" >> "$UP/$1"
    git -C "$UP" add -A
    git -C "$UP" commit -q -m "$3"
}

commit rigs/kenwood/k3.c base "Initial import"
commit NEWS base "Initial NEWS"
git -C "$UP" branch Hamlib-4.6
git -C "$UP" switch -q -c Hamlib-4.7

# Release branch: backport (same subject as a master commit), a branch-only
# fix on a watched path, a NEWS-only commit, and a version bump.
commit rigs/kenwood/k3.c backport "k3: fix passband readback"
commit rigs/kenwood/k3.c branchfix "k3: branch-only AGC fix"
commit NEWS 4.7.1 "Update NEWS for 4.7.1"
commit configure.ac 4.7.1 "Bump version to 4.7.1"
commit unwatched/foo.c x "Unwatched branch-only change"
GIT_COMMITTER_DATE="2099-01-01T00:00:00" git -C "$UP" tag -a Hamlib-4.7.1-test -m "4.7.1 test tag"

git -C "$UP" switch -q master
commit rigs/kenwood/k3.c backport-adapted "k3: fix passband readback"

CLONE="$TMP/clone"
git clone -q --depth=500 "file://$UP" "$CLONE"

export HAMLIB_CLONE="$CLONE"
# shellcheck source=Scripts/hamlib-diff.sh
source "$TEST_ROOT/Scripts/hamlib-diff.sh"
log() { :; }  # keep the output quiet

assert_contains() { [[ "$1" == *"$2"* ]] || { printf 'FAIL: missing %s in:\n%s\n' "$2" "$1" >&2; exit 1; }; }
assert_absent()   { [[ "$1" != *"$2"* ]] || { printf 'FAIL: unexpected %s in:\n%s\n' "$2" "$1" >&2; exit 1; }; }

[[ "$(remote_release_branch)" == "Hamlib-4.7" ]] || { echo "FAIL: newest branch"; exit 1; }
fetch_release_branch
[[ "$(latest_release_branch)" == "Hamlib-4.7" ]] || { echo "FAIL: fetched branch"; exit 1; }

BRANCH_WATERMARK_FILE="$TMP/no-such-marker"
resolve_branch_baseline Hamlib-4.7
[[ "$BRANCH_BASELINE" == "$(git -C "$UP" rev-parse Hamlib-4.6)" ]] || { echo "FAIL: baseline is not merge-base"; exit 1; }
[[ -z "$BRANCH_IS_NEW" ]] || { echo "FAIL: spurious new-branch flag"; exit 1; }

_ANYTHING_ACTIONABLE=""
out="$(section_release_branch_only Hamlib-4.7 "$BRANCH_BASELINE")"
assert_contains "$out" 'k3: branch-only AGC fix'
assert_contains "$out" 'rigs/kenwood/k3.c'
assert_absent "$out" 'fix passband readback'
assert_absent "$out" "Update NEWS"
assert_absent "$out" 'Bump version'
assert_absent "$out" 'Unwatched'

# Tags on the release branch are visible to the tags section.
tags="$(section_new_tags "$BRANCH_BASELINE")"
assert_contains "$tags" 'Hamlib-4.7.1-test'

# A stored marker for an older branch flags the new branch and restarts at the merge-base.
printf 'Hamlib-4.6 %s\n' "$(git -C "$UP" rev-parse Hamlib-4.6)" > "$TMP/marker"
BRANCH_WATERMARK_FILE="$TMP/marker"
resolve_branch_baseline Hamlib-4.7
[[ "$BRANCH_IS_NEW" == "Hamlib-4.6" ]] || { echo "FAIL: new-branch flag"; exit 1; }
flag="$(section_new_release_branch Hamlib-4.7 "$BRANCH_IS_NEW")"
assert_contains "$flag" 'New Hamlib release branch'

# A stored marker on the same branch is used as the baseline.
head_sha="$(git -C "$CLONE" rev-parse origin/Hamlib-4.7)"
printf 'Hamlib-4.7 %s\n' "$head_sha" > "$TMP/marker"
resolve_branch_baseline Hamlib-4.7
[[ "$BRANCH_BASELINE" == "$head_sha" && -z "$BRANCH_IS_NEW" ]] || { echo "FAIL: stored marker"; exit 1; }
[[ -z "$(section_release_branch_only Hamlib-4.7 "$BRANCH_BASELINE")" ]] || { echo "FAIL: nothing new expected"; exit 1; }

printf 'Hamlib release-branch watch checks passed.\n'
