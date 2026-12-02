#!/usr/bin/env bash
# Offline regression checks; no GitHub access or real Hamlib clone required.
set -euo pipefail

TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$TEST_ROOT/Scripts/hamlib-diff.sh"

git() {
    case "$*" in
        *"log --no-merges --diff-filter=A --format=COMMIT %h %s --name-only baseline..HEAD -- rigs")
            cat <<'FIXTURE'
COMMIT abc1234 Add a radio from a new manufacturer

rigs/newvendor/newradio.c
rigs/newvendor/newradio.h
COMMIT def5678 Documentation update

rigs/newvendor/notes.h
FIXTURE
            ;;
        *"diff --unified=0 baseline HEAD -- rigs")
            [[ "${EMPTY_DIFF:-0}" == 1 ]] && return 0
            cat <<'FIXTURE'
diff --git a/rigs/icom/shared.c b/rigs/icom/shared.c
--- a/rigs/icom/shared.c
+++ b/rigs/icom/shared.c
@@ -1,0 +2 @@
+    RIG_MODEL(RIG_MODEL_NEW_VARIANT),
+    .model_name = "New variant",
+    .rig_model = RIG_MODEL_LEGACY_STYLE,
diff --git a/rigs/newvendor/newradio.c b/rigs/newvendor/newradio.c
--- a/rigs/newvendor/newradio.c
+++ b/rigs/newvendor/newradio.c
+    RIG_MODEL(RIG_MODEL_NEW_VENDOR),
FIXTURE
            ;;
        *) printf 'Unexpected Git invocation: %s\n' "$*" >&2; return 1 ;;
    esac
}

_ANYTHING_ACTIONABLE=""
new_files="$(section_new_radios baseline)"
[[ "$new_files" == *'rigs/newvendor/newradio.c'* ]]
[[ "$new_files" != *'newradio.h'* ]]
[[ "$new_files" != *'def5678'* ]]

registrations="$(section_new_model_registrations baseline)"
[[ "$registrations" == *'rigs/icom/shared.c'*'RIG_MODEL_NEW_VARIANT'* ]]
[[ "$registrations" == *'RIG_MODEL_LEGACY_STYLE'* ]]
[[ "$registrations" == *'rigs/newvendor/newradio.c'*'RIG_MODEL_NEW_VENDOR'* ]]
[[ "$registrations" != *'model_name'* ]]

EMPTY_DIFF=1
[[ -z "$(section_new_model_registrations baseline)" ]]
printf 'Hamlib new-radio watch checks passed.\n'
