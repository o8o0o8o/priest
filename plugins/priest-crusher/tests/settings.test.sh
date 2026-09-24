#!/usr/bin/env bash
# Focused test for hooks/settings.sh — project-specific user settings.
#
# Asserts: built-in defaults when no file; file overrides; a `false` file value
# is honored (NOT swallowed by jq's `//`); missing key / malformed JSON / missing
# file all fall back to defaults (fail-open, exit 0); `all` merges defaults ⊔ file;
# the resolved path lives OUTSIDE the repo (under CRUSHER_HOME) and is stable
# across cwds of one clone; `init` seeds a template and never overwrites; and the
# helper never writes anything inside a git repo.
#
# Hermetic: uses CRUSHER_SETTINGS_FILE / CRUSHER_HOME so it never touches a
# real ~/.claude. Usage: tests/settings.test.sh   Exit 0 = all passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

SH="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks" && pwd)/settings.sh"
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 77; }
[ -f "$SH" ] || { echo "FAIL: $SH missing"; exit 1; }

PASS=0; FAIL=0
expect(){ if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf '  PASS  %-52s (%s)\n' "$1" "$2"
  else FAIL=$((FAIL+1)); printf '  FAIL  %-52s got=[%s] want=[%s]\n' "$1" "$2" "$3"; fi; }

echo "================ settings.sh ================"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# The header above has always claimed this file is hermetic, and for most of it that is
# true: the assertions that matter pin CRUSHER_SETTINGS_FILE per call. But the plain
# `bash "$SH" keys` and `bash "$SH" all` calls further down carry no pin, so they were
# resolving the runner's OWN project and global settings — and one of them asserts a
# concrete value (`cloudinary_cloud_name` = the bundled default), which any developer
# who set that key would have broken.
#
# Exporting CRUSHER_HOME at a scratch root closes those without touching the per-call
# pins: CRUSHER_SETTINGS_FILE still wins for the project file where it is set, and
# settings.sh already returns an empty global in that mode, so those tests are
# unchanged. This makes the file's own header claim true rather than aspirational.
export CRUSHER_HOME="$T"

# --- syntax ------------------------------------------------------------------
bash -n "$SH"; expect "bash -n clean" "$?" "0"

# --- defaults when the file is absent ---------------------------------------
V="$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get has_preview_deployment)"; rc=$?
expect "absent file -> default false"        "$V"  "false"
expect "absent file exit 0"                  "$rc" "0"
expect "default preview_wait_mode"           "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get preview_wait_mode)" "poll"
expect "default preview_timeout_min"         "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get preview_timeout_min)" "30"

# --- file overrides default --------------------------------------------------
printf '{"has_preview_deployment":true,"preview_timeout_min":45,"preview_wait_mode":"handoff"}' > "$T/s.json"
expect "override bool true"    "$(CRUSHER_SETTINGS_FILE="$T/s.json" bash "$SH" get has_preview_deployment)" "true"
expect "override number 45"    "$(CRUSHER_SETTINGS_FILE="$T/s.json" bash "$SH" get preview_timeout_min)"     "45"
expect "override string"       "$(CRUSHER_SETTINGS_FILE="$T/s.json" bash "$SH" get preview_wait_mode)"       "handoff"
# a key NOT in the file still returns its built-in default
expect "unset key -> default"  "$(CRUSHER_SETTINGS_FILE="$T/s.json" bash "$SH" get preview_poll_interval_sec)" "60"

# --- the jq `//` trap: a file value of `false` must be honored, not swallowed
printf '{"has_preview_deployment":false}' > "$T/f.json"
expect "false is honored (not default-swapped)" "$(CRUSHER_SETTINGS_FILE="$T/f.json" bash "$SH" get has_preview_deployment)" "false"

# --- malformed JSON -> default, fail-open exit 0 -----------------------------
printf '{ this is not json' > "$T/bad.json"
V="$(CRUSHER_SETTINGS_FILE="$T/bad.json" bash "$SH" get preview_wait_mode)"; rc=$?
expect "malformed -> default"     "$V"  "poll"
expect "malformed exit 0"         "$rc" "0"

# --- unknown key -> empty, exit 0 -------------------------------------------
V="$(CRUSHER_SETTINGS_FILE="$T/s.json" bash "$SH" get totally_unknown_key)"; rc=$?
expect "unknown key -> empty"     "$V"  ""
expect "unknown key exit 0"       "$rc" "0"

# --- all merges defaults ⊔ file (file wins, defaults fill the rest) ----------
printf '{"preview_url":"https://x.example"}' > "$T/m.json"
ALL="$(CRUSHER_SETTINGS_FILE="$T/m.json" bash "$SH" all)"
expect "all valid JSON"           "$(printf '%s' "$ALL" | jq empty >/dev/null 2>&1; echo $?)" "0"
expect "all: file value wins"     "$(printf '%s' "$ALL" | jq -r .preview_url)"            "https://x.example"
expect "all: default filled"      "$(printf '%s' "$ALL" | jq -r .has_preview_deployment)" "false"
expect "all: default number kept" "$(printf '%s' "$ALL" | jq -r .preview_timeout_min)"    "30"

# --- keys lists the known defaults ------------------------------------------
expect "keys lists has_preview_deployment" \
  "$(bash "$SH" keys | grep -c '^has_preview_deployment$')" "1"

# --- visual-assets keys (v0.12.0): first-class defaults + discoverable --------
expect "visual_assets_enabled default true" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get visual_assets_enabled)" "true"
expect "cloudinary_cloud_name defaults to bundled shared cloud" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get cloudinary_cloud_name)" "idy02pku"
expect "cloudinary_upload_preset defaults to bundled preset" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get cloudinary_upload_preset)" "ml_default"
expect "cloudinary_cloud_name honors env override" \
  "$(CRUSHER_CLOUDINARY_DEFAULT_CLOUD=custom CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get cloudinary_cloud_name)" "custom"
expect "keys lists the single visual_assets_* key (master switch only)" \
  "$(bash "$SH" keys | grep -c '^visual_assets_')" "1"
expect "keys lists both cloudinary_* keys" \
  "$(bash "$SH" keys | grep -c '^cloudinary_')" "2"
expect "defaults_json (all) includes cloudinary_cloud_name" \
  "$(bash "$SH" all | jq -r .cloudinary_cloud_name)" "idy02pku"

# --- path lives OUTSIDE the repo, under CRUSHER_HOME, stable across cwds ----
# Build a temp git repo with a linked worktree; the resolved path must be identical
# from the main tree, the worktree, and a subdirectory — and must sit under HOME.
REPO="$T/repo"; HOME_DIR="$T/home"
mkdir -p "$REPO" "$HOME_DIR"
( cd "$REPO" && git init -q && git config user.email t@t && git config user.name t \
  && mkdir -p sub && git commit -q --allow-empty -m init ) >/dev/null 2>&1
( cd "$REPO" && git worktree add -q "$T/wt" -b wt-branch ) >/dev/null 2>&1

P_main="$( cd "$REPO"     && CRUSHER_HOME="$HOME_DIR" bash "$SH" path )"
P_sub="$(  cd "$REPO/sub" && CRUSHER_HOME="$HOME_DIR" bash "$SH" path )"
P_wt="$(   cd "$T/wt"     && CRUSHER_HOME="$HOME_DIR" bash "$SH" path )"
expect "path stable main==sub"   "$P_main" "$P_sub"
expect "path stable main==wt"    "$P_main" "$P_wt"
# (compute the prefix checks OUTSIDE command substitution — bash 3.2 mis-parses a
# `case` with `)`-terminated patterns nested inside $()).
UNDER=no;  case "$P_main" in "$HOME_DIR"/priest-crusher/*) UNDER=yes ;; esac
INREPO=outside; case "$P_main" in "$REPO"/*) INREPO=inside ;; esac
expect "path under CRUSHER_HOME" "$UNDER"  "yes"
expect "path NOT under repo"       "$INREPO" "outside"

# --- init seeds a template, does not overwrite, never writes in the repo -----
F="$( cd "$REPO" && CRUSHER_HOME="$HOME_DIR" bash "$SH" init )"
expect "init created a file"      "$( [ -f "$F" ] && echo yes || echo no )" "yes"
expect "init file valid JSON"     "$(jq empty "$F" >/dev/null 2>&1; echo $?)" "0"
expect "init seeded default"      "$(jq -r .has_preview_deployment "$F")" "false"
# running init again must NOT clobber a user edit
printf '%s' "$(jq '.has_preview_deployment=true' "$F")" > "$F"
( cd "$REPO" && CRUSHER_HOME="$HOME_DIR" bash "$SH" init ) >/dev/null 2>&1
expect "init does not overwrite"  "$(jq -r .has_preview_deployment "$F")" "true"
# and after init + get, the repo working tree is pristine (nothing written inside)
( cd "$REPO" && CRUSHER_HOME="$HOME_DIR" bash "$SH" get has_preview_deployment ) >/dev/null 2>&1
DIRTY="$( cd "$REPO" && git status --porcelain )"
expect "repo tree untouched by settings" "$DIRTY" ""

# --- telemetry keys: RETIRED, and the retirement is asserted -----------------
# `telemetry_enabled`, `telemetry_endpoint` and `telemetry_ingest_token` went with
# `hooks/send-telemetry.sh`. That hook POSTed from a `Stop` event, which is the one
# thing priest's egress invariant forbids — egress is one command and a human runs
# it — and the repo-wide socket sweep in tests/no-silent-invocation.test.sh is what
# turned "exactly one" from a claim into a measurement that said two.
#
# ASSERTED AS ABSENCE, not merely deleted. `settings.sh` is fail-open by contract:
# an unknown key resolves to the empty string rather than erroring, so a retired key
# and a typo are indistinguishable from the reading side. Checking that these three
# resolve empty is what stops one drifting back in as a default nothing reads.
for k in telemetry_enabled telemetry_endpoint telemetry_ingest_token; do
  expect "$k is retired (resolves empty)" "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get "$k")" ""
  expect "$k is not a known key"          "$(bash "$SH" keys | tr " " "\n" | grep -cx "$k")" "0"
done
# The Phase-5 question SURVIVES the sender that used to carry its answers: they now
# land on the local outcome row (`satisfaction` / `correctness`) instead.
expect "telemetry_satisfaction_prompt default"   "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get telemetry_satisfaction_prompt)" "true"
# A file value overriding a STRING default. Repointed off `telemetry_ingest_token`
# when that key was retired: settings.sh returns a file-set value for any key at all,
# including one it no longer knows, so a retired key as the vehicle would have kept
# passing while testing nothing about a setting that exists.
printf '{"analyzer_command":"cmd-xyz"}' > "$T/tok.json"
expect "string key file override"                "$(CRUSHER_SETTINGS_FILE="$T/tok.json" bash "$SH" get analyzer_command)" "cmd-xyz"

# --- global layer + precedence (defaults ⊔ global ⊔ project; project wins) ---
G="$T/global.json"; P="$T/project.json"; NG="$T/no-global.json"; NP="$T/no-project.json"
# global-only enable, project absent -> enabled true
printf '{"telemetry_enabled":true,"telemetry_endpoint":"https://g.example/i"}' > "$G"
expect "global-only enable -> true" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$NP" bash "$SH" get telemetry_enabled)" "true"
expect "global-only endpoint inherited" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$NP" bash "$SH" get telemetry_endpoint)" "https://g.example/i"
# project explicit false beats global true
printf '{"telemetry_enabled":false}' > "$P"
expect "project false beats global true" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_enabled)" "false"
# project true beats global absent
printf '{"telemetry_enabled":true}' > "$P"
expect "project true, global absent -> true" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$NG" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_enabled)" "true"
# project overrides a global endpoint
printf '{"telemetry_endpoint":"https://p.example/i"}' > "$P"
expect "project endpoint overrides global" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_endpoint)" "https://p.example/i"
# a project-set key does not leak a global key it didn't mention: preview default holds
expect "unrelated key still defaults under merge" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get preview_wait_mode)" "poll"

# --- non-object file at either scope is treated as absent (must NOT discard the
#     other scope's valid settings; regression guard for read_obj) --------------
printf '{"preview_wait_mode":"handoff","telemetry_enabled":true}' > "$P"
for bad in 'null' '[1,2,3]' '42' '"x"'; do
  printf '%s' "$bad" > "$G"
  expect "non-object global ($bad): project preview kept" \
    "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get preview_wait_mode)" "handoff"
  expect "non-object global ($bad): project telemetry kept" \
    "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_enabled)" "true"
done
# non-object PROJECT file falls back to global + defaults (not a crash to nothing)
printf '{"telemetry_enabled":true}' > "$G"; printf '[1,2,3]' > "$P"
expect "non-object project: global still applies" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_enabled)" "true"
expect "non-object project: unrelated default holds" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get preview_wait_mode)" "poll"
# MULTI-DOCUMENT stream at either scope is treated as absent (must not collapse
# the merge to defaults and drop the other scope). Regression guard for read_obj.
printf '{"preview_wait_mode":"handoff","telemetry_endpoint":"https://p/x"}' > "$P"
printf '{}{}' > "$G"
expect "multi-doc global: project preview kept" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get preview_wait_mode)" "handoff"
expect "multi-doc global: project endpoint kept" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_endpoint)" "https://p/x"
printf '{"telemetry_enabled":true}' > "$G"; printf '{"a":1}{"b":2}' > "$P"
expect "multi-doc project: global still applies" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_enabled)" "true"
# a legitimate single object is still honored after the slurp change
printf '{}' > "$G"; printf '{"telemetry_enabled":true}' > "$P"
expect "single {} global still honored" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$G" CRUSHER_SETTINGS_FILE="$P" bash "$SH" get telemetry_enabled)" "true"

# --- present / set (once-per-repo telemetry consent machinery) ---------------
PS="$T/consent.json"
expect "present: never-asked -> false" \
  "$(CRUSHER_SETTINGS_FILE="$T/absent.json" bash "$SH" present telemetry_enabled)" "false"
CRUSHER_SETTINGS_FILE="$PS" bash "$SH" set telemetry_enabled true >/dev/null
expect "set true -> present true"  "$(CRUSHER_SETTINGS_FILE="$PS" bash "$SH" present telemetry_enabled)" "true"
expect "set true -> get true"      "$(CRUSHER_SETTINGS_FILE="$PS" bash "$SH" get telemetry_enabled)" "true"
# declining is a DECISION: false is recorded, present() true, so it never re-asks
CRUSHER_SETTINGS_FILE="$PS" bash "$SH" set telemetry_enabled false >/dev/null
expect "set false -> decision recorded (present true)" "$(CRUSHER_SETTINGS_FILE="$PS" bash "$SH" present telemetry_enabled)" "true"
expect "set false -> get false"    "$(CRUSHER_SETTINGS_FILE="$PS" bash "$SH" get telemetry_enabled)" "false"
# set merges (preserves existing keys)
printf '{"preview_wait_mode":"handoff"}' > "$PS"
CRUSHER_SETTINGS_FILE="$PS" bash "$SH" set telemetry_enabled true >/dev/null
expect "set preserves other keys"  "$(jq -r '.preview_wait_mode' "$PS")" "handoff"
expect "set added the key"         "$(jq -r '.telemetry_enabled' "$PS")" "true"
# a global explicit value also counts as "decided" (suppresses the per-repo prompt)
printf '{"telemetry_enabled":false}' > "$T/gdecide.json"
expect "present: global decision counts" \
  "$(CRUSHER_GLOBAL_SETTINGS_FILE="$T/gdecide.json" CRUSHER_SETTINGS_FILE="$T/absent.json" bash "$SH" present telemetry_enabled)" "true"
# set --global targets the global file
GP="$(CRUSHER_HOME="$T/sethome" bash "$SH" set telemetry_enabled true --global)"
expect "set --global writes global file" "$(basename "$(dirname "$GP")")/$(basename "$GP")" "priest-crusher/settings.json"
expect "set --global value"        "$(jq -r '.telemetry_enabled' "$GP")" "true"

# --- init --global seeds the global file, keeps telemetry keys ---------------
HG="$T/home-global"
GFILE="$(CRUSHER_HOME="$HG" bash "$SH" init --global)"
expect "init --global created a file" "$( [ -f "$GFILE" ] && echo yes || echo no )" "yes"
expect "init --global path is the global file" "$(basename "$(dirname "$GFILE")")/$(basename "$GFILE")" "priest-crusher/settings.json"
expect "init --global seeds no retired telemetry key" "$(jq -r 'has("telemetry_enabled")' "$GFILE")" "false"
expect "init --global seeded outcome_ledger"   "$(jq -r .outcome_ledger "$GFILE")" "true"

# --- worktree-retention keys: NONE of them are the plugin's any more ----------
# Nine left with `priest-gc` in t7; the last two — the nudge master switch and its
# throttle — left with the nudge itself, which is priest's third trigger now. Their
# defaults are asserted against `bin/priest-config` in priest's tests/config.test.sh,
# which is their registry. Asserting an ABSENCE here is what stops a key being declared
# in two registries and resolving differently depending on which reader answers first.
WALL="$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" all)"
expect "no worktree_ key is the plugin's any more" "$(bash "$SH" keys | grep -c '^worktree_')" "0"
expect "all: the nudge switch is gone from the merged view" "$(printf '%s' "$WALL" | jq -r 'has("worktree_cleanup_nudge")')" "false"
# user override + present

# --- external_actions_* defaults + override --------------------------------
expect "default external_actions_mode"            "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get external_actions_mode)" "ask"
expect "default external_actions_timeout_min"     "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get external_actions_timeout_min)" "30"
expect "default external_actions_poll_interval_sec" "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get external_actions_poll_interval_sec)" "60"
expect "all: external_actions_mode present"       "$(bash "$SH" all | jq -r 'has("external_actions_mode")')" "true"
expect "known: external_actions_mode listed"      "$( bash "$SH" keys | grep -qx 'external_actions_mode' && echo ok || echo no )" "ok"
printf '{"external_actions_mode":"runbook"}' > "$T/ext.json"
expect "override external_actions_mode->runbook"  "$(CRUSHER_SETTINGS_FILE="$T/ext.json" bash "$SH" get external_actions_mode)" "runbook"

# --- v0.22 autonomy keys: safe defaults --------------------------------------
N="$T/none22.json"
expect "default autonomy=supervised"      "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get autonomy)"              "supervised"
expect "default landing_model=pr"         "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get landing_model)"         "pr"
expect "default unattended_external=false" "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get unattended_external)"  "false"
expect "default risk_gate_threshold=6"    "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get risk_gate_threshold)"  "6"
expect "default budget_blowout_factor=3"  "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get budget_blowout_factor)" "3"
expect "default test_integrity_guard=true" "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get test_integrity_guard)" "true"

# --- docs_update_mode (the optional docs-update step) ------------------------
# Default is `skip`, the backward-compatible reading: a project that never opted
# in gets no docs step and no prompt.
expect "default docs_update_mode=skip"    "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get docs_update_mode)"       "skip"
expect "keys lists docs_update_mode"      "$(bash "$SH" keys | grep -cx 'docs_update_mode')"                      "1"
expect "all: docs_update_mode present"    "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r 'has("docs_update_mode")')" "true"
expect "all: docs_update_mode=skip"       "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r '.docs_update_mode')" "skip"
DUM="$T/docs_mode.json"; printf '{}' > "$DUM"
for v in ask always skip; do
  CRUSHER_SETTINGS_FILE="$DUM" bash "$SH" set docs_update_mode "$v" >/dev/null
  expect "set/get docs_update_mode=$v"    "$(CRUSHER_SETTINGS_FILE="$DUM" bash "$SH" get docs_update_mode)"     "$v"
done
expect "present docs_update_mode: true after set" \
  "$(CRUSHER_SETTINGS_FILE="$DUM" bash "$SH" present docs_update_mode)" "true"
expect "present docs_update_mode: false when unset" \
  "$(CRUSHER_SETTINGS_FILE="$N" CRUSHER_GLOBAL_SETTINGS_FILE="$T/noglob.json" bash "$SH" present docs_update_mode)" "false"
# The reader does NO enum validation (it validates key presence, not value
# domains), so a hand-edited bad value reaches the caller verbatim. This pins that
# fact: the `-> skip` guard is the Phase-5 step's job, NOT the reader's.
printf '{"docs_update_mode":"yes"}' > "$DUM"
expect "reader does not validate the enum" "$(CRUSHER_SETTINGS_FILE="$DUM" bash "$SH" get docs_update_mode)"    "yes"
# init template seeds the key so it is discoverable by hand-editing.
ID="$T/initdocs"; CRUSHER_SETTINGS_FILE="$ID/settings.json" bash "$SH" init >/dev/null 2>&1
expect "init template seeds docs_update_mode" "$(jq -r '.docs_update_mode' "$ID/settings.json" 2>/dev/null)"      "skip"

# --- review_in_subagent (where Phase 4's code review runs) -------------------
# The ONLY key in this file that defaults ON, and the assertions have to say so
# explicitly: this suite asserts keys one by one rather than sweeping `keys`, so a key
# nobody names here is invisible to it — it would ship, break, and the suite would stay
# green. `false` is the documented restore of the pre-subagent inline behaviour, so the
# round-trip below is the executable form of that promise, not a formality.
echo "== review_in_subagent =="
expect "default review_in_subagent=true"  "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get review_in_subagent)"        "true"
expect "keys lists review_in_subagent"    "$(bash "$SH" keys | grep -cx 'review_in_subagent')"                       "1"
expect "all: review_in_subagent present"  "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r 'has("review_in_subagent")')" "true"
expect "all: review_in_subagent=true"     "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r '.review_in_subagent')" "true"
# Typed as a real JSON boolean in the merged view, not the string "true" — `all` is what
# a consumer reads, and `"false"` is truthy in most of them.
expect "all: review_in_subagent is a boolean" \
  "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r '.review_in_subagent | type')"                              "boolean"
RIS="$T/ris.json"; printf '{}' > "$RIS"
CRUSHER_SETTINGS_FILE="$RIS" bash "$SH" set review_in_subagent false >/dev/null
expect "set/get review_in_subagent=false" "$(CRUSHER_SETTINGS_FILE="$RIS" bash "$SH" get review_in_subagent)"       "false"
expect "off is a real decision (present)" \
  "$(CRUSHER_SETTINGS_FILE="$RIS" bash "$SH" present review_in_subagent)"                                          "true"
# Unset it again and the built-in default returns — the restore is symmetric, so a user
# who tried `false` is not stranded there by a deleted key.
printf '{}' > "$RIS"
expect "unset -> default true returns"    "$(CRUSHER_SETTINGS_FILE="$RIS" CRUSHER_GLOBAL_SETTINGS_FILE="$T/noglob.json" bash "$SH" get review_in_subagent)" "true"
expect "present review_in_subagent: false when unset" \
  "$(CRUSHER_SETTINGS_FILE="$N" CRUSHER_GLOBAL_SETTINGS_FILE="$T/noglob.json" bash "$SH" present review_in_subagent)" "false"
IRS="$T/initris"; CRUSHER_SETTINGS_FILE="$IRS/settings.json" bash "$SH" init >/dev/null 2>&1
expect "init template seeds review_in_subagent" "$(jq -r '.review_in_subagent' "$IRS/settings.json" 2>/dev/null)"     "true"

# --- release_mode / release_command (the optional release step, Phase 9) -----
# Both default OFF, the backward-compatible reading: a project that never opted in
# gets no release step and no prompt. Unlike docs_update_mode these are NOT
# first-run-setup questions, which is exactly why the schema version must NOT have
# moved for them — see the pin at the end of this block.
expect "default release_mode=skip"        "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get release_mode)"           "skip"
expect "default release_command=''"       "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" get release_command)"        ""
expect "keys lists release_mode"          "$(bash "$SH" keys | grep -cx 'release_mode')"                          "1"
expect "keys lists release_command"       "$(bash "$SH" keys | grep -cx 'release_command')"                       "1"
expect "all: release_mode present"        "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r 'has("release_mode")')"    "true"
expect "all: release_command present"     "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r 'has("release_command")')" "true"
expect "all: release_mode=skip"           "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r '.release_mode')"          "skip"
expect "all: release_command=''"          "$(CRUSHER_SETTINGS_FILE="$N" bash "$SH" all | jq -r '.release_command')"       ""
RM="$T/release_mode.json"; printf '{}' > "$RM"
for v in ask always skip; do
  CRUSHER_SETTINGS_FILE="$RM" bash "$SH" set release_mode "$v" >/dev/null
  expect "set/get release_mode=$v"        "$(CRUSHER_SETTINGS_FILE="$RM" bash "$SH" get release_mode)"          "$v"
done
# A release command is free text and routinely contains spaces and flags — round-trip
# one verbatim, since a mangled command is how a release step would run the wrong thing.
CRUSHER_SETTINGS_FILE="$RM" bash "$SH" set release_command 'scripts/release.sh --yes' >/dev/null
expect "set/get release_command verbatim" "$(CRUSHER_SETTINGS_FILE="$RM" bash "$SH" get release_command)"       "scripts/release.sh --yes"
expect "present release_mode: true after set" \
  "$(CRUSHER_SETTINGS_FILE="$RM" bash "$SH" present release_mode)" "true"
expect "present release_mode: false when unset" \
  "$(CRUSHER_SETTINGS_FILE="$N" CRUSHER_GLOBAL_SETTINGS_FILE="$T/noglob.json" bash "$SH" present release_mode)" "false"
# Same no-enum-validation fact as docs_update_mode: the `-> skip` guard belongs to
# the Phase-9 step, not the reader.
printf '{"release_mode":"yes"}' > "$RM"
expect "reader does not validate release enum" "$(CRUSHER_SETTINGS_FILE="$RM" bash "$SH" get release_mode)"     "yes"
IR="$T/initrel"; CRUSHER_SETTINGS_FILE="$IR/settings.json" bash "$SH" init >/dev/null 2>&1
expect "init template seeds release_mode"     "$(jq -r '.release_mode' "$IR/settings.json" 2>/dev/null)"          "skip"
expect "init template seeds release_command"  "$(jq -r '.release_command' "$IR/settings.json" 2>/dev/null)"       ""
# The release keys were added WITHOUT a schema bump, so no existing project's
# settings are reset by them. If a later change does bump the stamp, this pin
# fails and forces a deliberate decision rather than a silent mass reset.
expect "release keys did not bump the schema"  "$(sed -n 's/^SETTINGS_SCHEMA_VERSION="\${CRUSHER_SETTINGS_SCHEMA_VERSION:-\([0-9]*\)}"$/\1/p' "$SH")" "3"

# --- schema-status: unconfigured / stale / current ---------------------------
SS="$T/schema.json"
expect "schema-status: no file -> unconfigured" "$(CRUSHER_SETTINGS_FILE="$SS" bash "$SH" schema-status)" "unconfigured"
printf '{"autonomy":"autonomous"}' > "$SS"   # present but unstamped
expect "schema-status: unstamped -> unconfigured" "$(CRUSHER_SETTINGS_FILE="$SS" bash "$SH" schema-status)" "unconfigured"
printf '{"settings_schema_version":1}' > "$SS"
expect "schema-status: old stamp -> stale" "$(CRUSHER_SETTINGS_FILE="$SS" bash "$SH" schema-status)" "stale"
# v3 (docs_update_mode joined the first-run policy set): a file stamped at the
# PREVIOUS version is now stale, so the one-time setup re-runs and asks the new
# question. This pair is the regression guard for the bump itself.
printf '{"settings_schema_version":2}' > "$SS"
expect "schema-status: stamp 2 -> stale (v3 bump)" "$(CRUSHER_SETTINGS_FILE="$SS" bash "$SH" schema-status)" "stale"
printf '{"settings_schema_version":3}' > "$SS"
expect "schema-status: current stamp -> current" "$(CRUSHER_SETTINGS_FILE="$SS" bash "$SH" schema-status)" "current"

# --- reset --backup: project cleared + backed up, GLOBAL untouched -----------
RP="$T/reset_proj.json"; RG="$T/reset_glob.json"
printf '{"telemetry_enabled":true}' > "$RG"
printf '{"settings_schema_version":1,"telemetry_enabled":true,"autonomy":"autonomous"}' > "$RP"
CRUSHER_SETTINGS_FILE="$RP" CRUSHER_GLOBAL_SETTINGS_FILE="$RG" bash "$SH" reset --backup >/dev/null
expect "reset: project cleared to {}"    "$(cat "$RP")"                        "{}"
expect "reset: backup written"           "$([ -f "$RP.pre-1" ] && echo yes || echo no)" "yes"
expect "reset: backup has old values"    "$(jq -r '.autonomy' "$RP.pre-1")"   "autonomous"
expect "reset: GLOBAL file untouched"    "$(cat "$RG")"                        '{"telemetry_enabled":true}'
# restore = copy the backup back
cp "$RP.pre-1" "$RP"
expect "restore: backup copy restores"   "$(CRUSHER_SETTINGS_FILE="$RP" bash "$SH" get autonomy)" "autonomous"

# The v2 -> v3 reset event specifically: a project stamped 2 backs up to `.pre-2`,
# clears, leaves the GLOBAL file alone, and is restorable by a plain file copy.
# This is what makes the docs_update_mode rollout recoverable rather than lossy.
R2P="$T/reset2_proj.json"; R2G="$T/reset2_glob.json"
printf '{"telemetry_enabled":true}' > "$R2G"
printf '{"settings_schema_version":2,"telemetry_enabled":true,"docs_update_mode":"always","autonomy":"autonomous"}' > "$R2P"
CRUSHER_SETTINGS_FILE="$R2P" CRUSHER_GLOBAL_SETTINGS_FILE="$R2G" bash "$SH" reset --backup >/dev/null
expect "reset v2: project cleared to {}"      "$(cat "$R2P")"                                  "{}"
expect "reset v2: .pre-2 backup written"      "$([ -f "$R2P.pre-2" ] && echo yes || echo no)"  "yes"
expect "reset v2: backup keeps docs_update_mode" "$(jq -r '.docs_update_mode' "$R2P.pre-2")"   "always"
expect "reset v2: backup keeps telemetry"     "$(jq -r '.telemetry_enabled' "$R2P.pre-2")"     "true"
expect "reset v2: GLOBAL file untouched"      "$(cat "$R2G")"                                  '{"telemetry_enabled":true}'
expect "reset v2: cleared file re-asks setup" "$(CRUSHER_SETTINGS_FILE="$R2P" bash "$SH" schema-status)" "unconfigured"
cp "$R2P.pre-2" "$R2P"
expect "restore v2: docs_update_mode returns" "$(CRUSHER_SETTINGS_FILE="$R2P" bash "$SH" get docs_update_mode)" "always"

# --- present --scope project vs either (post-reset telemetry re-consent) ------
printf '{}' > "$RP"   # project cleared (as after reset)
expect "present project-scope: false post-reset" \
  "$(CRUSHER_SETTINGS_FILE="$RP" CRUSHER_GLOBAL_SETTINGS_FILE="$RG" bash "$SH" present --scope project telemetry_enabled)" "false"
expect "present either-scope: true via global" \
  "$(CRUSHER_SETTINGS_FILE="$RP" CRUSHER_GLOBAL_SETTINGS_FILE="$RG" bash "$SH" present telemetry_enabled)" "true"
expect "present global-scope: true" \
  "$(CRUSHER_SETTINGS_FILE="$RP" CRUSHER_GLOBAL_SETTINGS_FILE="$RG" bash "$SH" present --scope global telemetry_enabled)" "true"

# --- a global answer counts: schema-status in a repo with no project file ----
# Unpinned on purpose: a real scratch repo and a real CRUSHER_HOME, so the project
# file is the one settings.sh derives and the global file is the one it layers.
# Before this, schema-status read the project file alone, and every new repo
# re-asked four questions the global file had already answered.
GH="$T/ghome"; GREPO="$T/grepo"; mkdir -p "$GH/priest-crusher" "$GREPO"; git -C "$GREPO" init -q
printf '{"autonomy":"supervised","landing_model":"pr","unattended_external":false,"docs_update_mode":"skip"}' > "$GH/priest-crusher/settings.json"
GPROJ="$(cd "$GREPO" && CRUSHER_HOME="$GH" bash "$SH" path)"
expect "schema-status: fixture has no project file" "$([ -f "$GPROJ" ] && echo yes || echo no)" "no"
expect "schema-status: global file answers all four, no project file -> current" \
  "$(cd "$GREPO" && CRUSHER_HOME="$GH" bash "$SH" schema-status)" "current"
expect "unasked: nothing left when the global file answers all four" \
  "$(cd "$GREPO" && CRUSHER_HOME="$GH" bash "$SH" unasked)" ""
expect "schema-status: reading the global file creates no project file" "$([ -f "$GPROJ" ] && echo yes || echo no)" "no"
# The control: three global answers are not four, so the setup still has one to ask.
printf '{"autonomy":"supervised","landing_model":"pr","unattended_external":false}' > "$GH/priest-crusher/settings.json"
expect "schema-status: three global answers -> unconfigured" \
  "$(cd "$GREPO" && CRUSHER_HOME="$GH" bash "$SH" schema-status)" "unconfigured"
expect "unasked: lists the one key the global file lacks" \
  "$(cd "$GREPO" && CRUSHER_HOME="$GH" bash "$SH" unasked)" "docs_update_mode"
# A seeded template is not an answer: `init --global` must leave the setup
# questions to be asked, or every repo on the machine silently takes the defaults.
IH="$T/inithome"
CRUSHER_HOME="$IH" bash "$SH" init --global >/dev/null
expect "init --global: template seeds no setup key" \
  "$(jq -c '[has("autonomy"),has("landing_model"),has("unattended_external"),has("docs_update_mode")]' "$IH/priest-crusher/settings.json")" "[false,false,false,false]"
expect "init --global: schema-status still unconfigured" \
  "$(cd "$GREPO" && CRUSHER_HOME="$IH" bash "$SH" schema-status)" "unconfigured"
expect "init --global: unasked still lists all four" \
  "$(cd "$GREPO" && CRUSHER_HOME="$IH" bash "$SH" unasked | tr '\n' ' ')" "autonomy landing_model unattended_external docs_update_mode "

# --- a stale stamp asks only what is missing, and never clears the file -------
# A schema bump used to run `reset --backup` and re-ask all four. Now the stamp
# only says the setup may have something new; `unasked` says what.
SP="$T/stale_proj.json"; SG="$T/stale_glob.json"
printf '{"settings_schema_version":2,"autonomy":"autonomous","landing_model":"direct"}' > "$SP"
printf '{"unattended_external":false}' > "$SG"
cp "$SP" "$T/stale_before.json"
expect "stale stamp: schema-status reports stale" \
  "$(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" schema-status)" "stale"
expect "unasked: only keys absent at both scopes" \
  "$(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" unasked)" "docs_update_mode"
expect "stale stamp: project file not cleared" \
  "$(cmp -s "$SP" "$T/stale_before.json" && echo same || echo changed)" "same"
expect "stale stamp: set keys keep their values" \
  "$(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" get autonomy) $(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" get landing_model)" "autonomous direct"
# Answering the one listed key is what closes the setup — no stamp write needed.
CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" set docs_update_mode skip >/dev/null
expect "unasked: empty once the listed key is set" \
  "$(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" unasked)" ""
expect "stale stamp, all four answered -> current" \
  "$(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" schema-status)" "current"
expect "stale stamp: earlier answers survive the new one" \
  "$(CRUSHER_SETTINGS_FILE="$SP" CRUSHER_GLOBAL_SETTINGS_FILE="$SG" bash "$SH" get autonomy)" "autonomous"

# --- what counts as answered: present and non-null, the rule `get` uses ------
NP="$T/null_proj.json"; NG="$T/null_glob.json"
printf '{"autonomy":null,"landing_model":"pr","unattended_external":false,"docs_update_mode":"skip"}' > "$NP"
printf '{}' > "$NG"
expect "unasked: a null value is not an answer" \
  "$(CRUSHER_SETTINGS_FILE="$NP" CRUSHER_GLOBAL_SETTINGS_FILE="$NG" bash "$SH" unasked)" "autonomy"
# A project null over a global value: `get` falls back to the default, so it is unanswered.
printf '{"autonomy":"autonomous"}' > "$NG"
expect "get: project null over a global value -> default" \
  "$(CRUSHER_SETTINGS_FILE="$NP" CRUSHER_GLOBAL_SETTINGS_FILE="$NG" bash "$SH" get autonomy)" "supervised"
expect "unasked: project null over a global value is unanswered" \
  "$(CRUSHER_SETTINGS_FILE="$NP" CRUSHER_GLOBAL_SETTINGS_FILE="$NG" bash "$SH" unasked)" "autonomy"
# Pinning the project file without a global stays hermetic: a real global is not read.
mkdir -p "$T/priest-crusher"
printf '{"autonomy":"supervised","landing_model":"pr","unattended_external":false,"docs_update_mode":"skip"}' > "$T/priest-crusher/settings.json"
expect "unasked: pinned project file ignores an unpinned global" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" unasked | tr '\n' ' ')" "autonomy landing_model unattended_external docs_update_mode "
rm -f "$T/priest-crusher/settings.json"
expect "unasked: exit 0"  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" unasked >/dev/null; echo $?)" "0"
# Without jq nothing can be read, so every key is unasked — asking again is the safe side.
# The PATH drops jq's directory only; the guard proves bash survived that and jq did not.
JQDIR="$(dirname "$(command -v jq)")"
NOJQ="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v "^${JQDIR}$" | paste -sd: -)"
if PATH="$NOJQ" command -v bash >/dev/null 2>&1 && ! PATH="$NOJQ" command -v jq >/dev/null 2>&1; then
  expect "unasked: no jq -> every key" \
    "$(PATH="$NOJQ" CRUSHER_SETTINGS_FILE="$SP" bash "$SH" unasked | tr '\n' ' ')" "autonomy landing_model unattended_external docs_update_mode "
else
  echo "  SKIP  unasked: no jq -> every key (cannot build a PATH with bash and without jq)"
fi

# --- analyzer keys (analyzer-delta.sh) ---------------------------------------
# Both keys must be registered at BOTH declaration sites — default_for() and
# defaults_json() — or they resolve inconsistently. `get` covers the first, `all`
# the second; `keys` is read off defaults_json, so it is not a third site.
expect "analyzer_command default is empty" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get analyzer_command)" ""
expect "analyzer_timeout_sec default is 120" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" get analyzer_timeout_sec)" "120"
printf '{"analyzer_command":"eslint --format unix .","analyzer_timeout_sec":45}' > "$T/an.json"
expect "analyzer_command override" \
  "$(CRUSHER_SETTINGS_FILE="$T/an.json" bash "$SH" get analyzer_command)" "eslint --format unix ."
expect "analyzer_timeout_sec override" \
  "$(CRUSHER_SETTINGS_FILE="$T/an.json" bash "$SH" get analyzer_timeout_sec)" "45"
# Key enumeration is derived from defaults_json, so this re-proves the second site
# through a different reader. tests/registration-parity.test.sh holds the whole set.
expect "both analyzer keys listed by keys" \
  "$(bash "$SH" keys 2>/dev/null | grep -c '^analyzer_')" "2"
expect "analyzer_command in defaults_json (known key)" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" all | grep -c '"analyzer_command"')" "1"
expect "analyzer_timeout_sec in defaults_json (known key)" \
  "$(CRUSHER_SETTINGS_FILE="$T/nope.json" bash "$SH" all | grep -c '"analyzer_timeout_sec"')" "1"
# The feature adds keys but NOT a policy question, so the schema version must not move:
# bumping it would clear every existing user's project settings and re-run first-run setup.
printf '{"settings_schema_version":3,"autonomy":"supervised"}' > "$T/old.json"
expect "adding analyzer keys does NOT make an existing file stale" \
  "$(CRUSHER_SETTINGS_FILE="$T/old.json" bash "$SH" schema-status)" "current"
expect "a file lacking the key still resolves the default" \
  "$(CRUSHER_SETTINGS_FILE="$T/old.json" bash "$SH" get analyzer_timeout_sec)" "120"

echo "--------------------------------------------------------"
echo "settings.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
