# shellcheck shell=bash
# review.sh — the review gates: flags, review staleness, Gate B
#
# SOURCED by hooks/enforce-gates.sh, never executed: it runs in that hook's shell,
# so `exit 2` here blocks the command exactly as it did when this block was inline,
# and falling off the end hands control to the next gate. The hook's header carries
# the failure policy (fail CLOSED) and the driver carries the order.
# Reads: $state, $project_dir, $base, $tier, $DIFF_FLAGS.

review_passed="$(jq -r '.gates.code_review.passed // false' "$state" 2>/dev/null || echo false)"
review_tool="$(jq -r '.gates.code_review.tool // ""' "$state" 2>/dev/null || echo "")"
review_clean="$(jq -r '.gates.code_review.clean_pass_after_last_fix // false' "$state" 2>/dev/null || echo false)"
reviewed_sha="$(jq -r '.gates.code_review.reviewed_diff_sha // ""' "$state" 2>/dev/null || echo "")"
gate_b_passed="$(jq -r '.gates.gate_b.passed // false' "$state" 2>/dev/null || echo false)"
gate_b_skipped="$(jq -r '.gates.gate_b.skipped_reason // ""' "$state" 2>/dev/null || echo "")"

if [ "$review_passed" != "true" ]; then
  printf 'Blocked by priest-crusher-plugin: priest-crusher run in progress (state: %s).\nA git commit is NOT permitted until the code-review loop has passed.\nRequired before commit:\n  gates.code_review.passed = true   (currently: %s)\nRun the code-review skill, fix all blockers/required findings, re-run the skill until it returns only follow-ups, then set the flags.\n' "$state" "$review_passed" >&2
  exit 2
fi

if [ "$review_tool" != "skill:priest-crusher-code-review" ]; then
  printf 'Blocked by priest-crusher-plugin: code-review must be invoked via the `priest-crusher-code-review` SKILL, not an agent or hand-rolled prompt.\nRequired:\n  gates.code_review.tool = "skill:priest-crusher-code-review"   (currently: %s)\nRe-run the review via the Skill tool with skill="priest-crusher-code-review" and update the flag with real evidence.\n' "$review_tool" >&2
  exit 2
fi

if [ "$review_clean" != "true" ]; then
  printf 'Blocked by priest-crusher-plugin: latest code-review pass is not clean after the most recent fix.\nRequired:\n  gates.code_review.clean_pass_after_last_fix = true   (currently: %s)\nAfter applying any fix, you MUST re-invoke the code-review skill; only set this flag when its latest output contains zero blockers and zero required findings.\n' "$review_clean" >&2
  exit 2
fi

# Review-staleness check: the gate flags above are booleans the model sets for
# itself. This binds them to the actual code. When the gate last passed clean,
# the model records reviewed_diff_sha = hash of `git diff <base>`. If the diff
# now hashes differently, code changed since the last clean review and a commit
# must NOT proceed without re-review. Backward-compatible: skipped when `base`
# or `reviewed_diff_sha` is absent (legacy/older runs), so it can only ever add
# a block, never spuriously allow.
#
# The diff flags are PINNED so the hash is stable regardless of the user's git
# config (and identical across machines that share the branch). Without them,
# diff.algorithm / diff.renames / diff.noprefix / diff.mnemonicPrefix / color /
# textconv / external-diff settings can each shift the diff text — and thus the
# hash — for an unchanged tree, producing a spurious staleness block. The skill
# records reviewed_diff_sha with this SAME flag set; the two must stay in lockstep.
#
# Staleness is ENFORCED DURING A MERGE TOO (this closes a former exemption that
# skipped the check wholesale while MERGE_HEAD was present and thereby let
# un-reviewed authored edits ride in on a merge commit — the one place a
# fail-closed gate had a fail-open crack). Why enforcing here is correct, not
# spurious:
#   - A CLEAN auto-merge (`git merge --no-edit`, no conflicts) auto-commits with
#     NO `git commit` verb, so it never matches the commit detector above and
#     never reaches this hook — there is nothing to exempt.
#   - The ONLY merge that reaches here is a CONFLICT finalize (`git commit
#     --no-edit` with MERGE_HEAD present) — i.e. exactly when authored resolution
#     edits exist and MUST be re-reviewed. The skill re-reviews the resolved tree
#     and refreshes reviewed_diff_sha to `hash(git diff <base>)` of that tree
#     BEFORE this commit (Phase 5 step 7), so a correct run MATCHES here, while a
#     run that skipped the re-review (stale sha from before the merge) is BLOCKED.
#     The re-review is thus a MECHANICAL requirement, not prose the model must
#     remember.
# reviewed_diff_sha is the full `git diff <base>` hash and legitimately includes
# the merged-in upstream after a refresh — that is fine: the sha only detects tree
# change; the review SCOPE stays the run's own delta (see SKILL Phase 5 step 7).
# merge_in_progress now only TAILORS the block message. Backward-compatible:
# skipped only when base or reviewed_diff_sha is absent (legacy runs), never a
# spurious allow. Boolean gates (review passed / tool / clean-after-fix above,
# gate_b below) are unchanged and still hold during a merge.
merge_in_progress=0
if git -C "$project_dir" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
  merge_in_progress=1
fi
if [ -n "$base" ] && [ -n "$reviewed_sha" ]; then
  current_sha="$(cd "$project_dir" && git diff $DIFF_FLAGS "$base" 2>/dev/null | git hash-object --stdin 2>/dev/null || true)"
  if [ -n "$current_sha" ] && [ "$current_sha" != "$reviewed_sha" ]; then
    # Two different causes reach this block and they need different fixes, so the
    # message names which one fired rather than assuming the common one:
    #
    #   an existing file changed  -> the review is stale. Re-review, refresh.
    #   the diff GAINED a path    -> a file the run CREATED was still untracked
    #                                when the sha was pinned, so `git diff <base>`
    #                                could not see it and the hash was pinned over
    #                                a diff that omits it. Staging has just pulled
    #                                it in. The review never covered that file at
    #                                all, and hooks/intent-add-untracked.sh is the
    #                                step that prevents this (see
    #                                references/phase-3-gates.md, which mandates it
    #                                on entry to Phase 3 and again before every
    #                                recomputation of a diff-pinned hash).
    #
    # Which cause it is, is PROVEN rather than guessed: recompute with the added
    # paths excluded. That reproduces the pinned hash exactly when the gained
    # paths are the whole of the difference, and not otherwise — so a match is
    # evidence, and a mismatch correctly falls through to the generic message.
    # This only runs on the block path, so it costs an already-failing commit and
    # nothing on the hot path.
    gained_n=0; gained_list=""; gained_only=0; excl=()
    while IFS= read -r -d '' gained_p; do
      gained_n=$((gained_n + 1))
      [ "$gained_n" -le 3 ] && gained_list="$gained_list${gained_list:+, }$gained_p"
      excl[${#excl[@]}]=":(exclude,literal)$gained_p"
    done < <(cd "$project_dir" && git diff $DIFF_FLAGS --diff-filter=A --name-only -z "$base" 2>/dev/null || true)
    [ "$gained_n" -gt 3 ] && gained_list="$gained_list, and $((gained_n - 3)) more"
    if [ "$gained_n" -eq 1 ]; then gained_noun="path"; else gained_noun="paths"; fi
    if [ "$gained_n" -gt 0 ]; then
      without_gained="$(cd "$project_dir" && git diff $DIFF_FLAGS "$base" -- "${excl[@]}" 2>/dev/null | git hash-object --stdin 2>/dev/null || true)"
      if [ -n "$without_gained" ] && [ "$without_gained" = "$reviewed_sha" ]; then
        gained_only=1
      fi
    fi
    # The merge branch below is deliberately NOT given this diagnosis. By the time
    # a conflict finalize runs, Phase 5 has already released the run's intent-added
    # entries with `--undo` and committed them (references/phase-5-handover.md step
    # 6), so a path gained in a merge diff comes from the merged-in upstream — a
    # different cause, whose remedy is the re-review that message already names.
    if [ "$merge_in_progress" -eq 1 ]; then
      printf 'Blocked by priest-crusher-plugin: a merge is in progress and the working-tree diff does not match the last clean code-review pass.\n  reviewed_diff_sha: %s\n  current diff sha:  %s   (git diff %s)\nThe merged / conflict-resolved tree has not been re-reviewed. BEFORE finalizing the merge commit: re-run the priest-crusher-code-review skill on the post-merge diff, drive it to a clean pass, refresh gates.code_review.reviewed_diff_sha to the resolved tree (and on STANDARD/HEAVY reset gates.gate_b.passed=false and re-run Gate B).\n' "$reviewed_sha" "$current_sha" "$base" >&2
    else
      if [ "$gained_only" -eq 1 ]; then
        printf 'Blocked by priest-crusher-plugin: the diff GAINED %d %s since the last clean code-review pass; no existing file changed.\n  reviewed_diff_sha: %s\n  current diff sha:  %s   (git diff %s)\n  gained:            %s\nExcluding those paths reproduces reviewed_diff_sha exactly, so they are the whole difference. They were created by this run and were still untracked when the sha was pinned — `git diff <base>` cannot see an untracked file — so the review never covered them and staging has now pulled them in.\nDo NOT just refresh the sha: that would accept files no review has read. Instead run hooks/intent-add-untracked.sh (it intent-to-adds run-created paths, stages no content, and is what references/phase-3-gates.md mandates on entry to Phase 3 and before every recomputation of a diff-pinned hash), then re-run the priest-crusher-code-review skill on the now-complete diff, drive it to a clean pass, and refresh gates.code_review.reviewed_diff_sha from that pass.\n' "$gained_n" "$gained_noun" "$reviewed_sha" "$current_sha" "$base" "$gained_list" >&2
      else
        printf 'Blocked by priest-crusher-plugin: the working-tree diff changed since the last clean code-review pass.\n  reviewed_diff_sha: %s\n  current diff sha:  %s   (git diff %s)\nCode was modified after gates.code_review went clean, so the review no longer covers what you are about to commit.\nRe-run the priest-crusher-code-review skill on the current diff, drive it to a clean pass, then refresh gates.code_review.reviewed_diff_sha before committing.\n' "$reviewed_sha" "$current_sha" "$base" >&2
      fi
    fi
    exit 2
  fi
fi

if [ "$tier" != "light" ] && [ "$gate_b_passed" != "true" ] && [ -z "$gate_b_skipped" ]; then
  printf 'Blocked by priest-crusher-plugin: tier=%s requires Gate B before commit.\nRequired:\n  gates.gate_b.passed = true   OR   gates.gate_b.skipped_reason set\n' "$tier" >&2
  exit 2
fi
