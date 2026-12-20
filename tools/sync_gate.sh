# shellcheck shell=bash
# Per-sport gate of the subtree sync (.github/workflows/sync-sports.yml).
#
# Sourced by the sync step, and by tools/test_sync_gate.sh, which runs it
# against a scratch git repo so the hold decision and the undo are tested by
# running them, not by reading the workflow text (front-office#498).
#
# sync_gate_sport judges ONE sport's pull, after `git subtree pull` made a new
# commit, and either keeps it or holds it:
#   - data-only pull (only <sport>/web/public/data or <sport>/data, and no .R
#     file): kept without the gates below.
#   - nav gate (front-office#410), shared-UI drift gate (front-office#446):
#     held when the pull makes them fail with output different from before.
#   - checks gate (front-office#498): tools/sync_sport_checks.mjs, R offline
#     imports of this sport's folder and design-token failures new to this
#     pull. Exit 0 = pass, 10 = hold; 11 = hold because a check inside the
#     gate could not run (listed in `unrun`); any other exit = the gate itself
#     crashed (listed in `crashed`). Both lists make the "Report held sports"
#     step fail and alert, after the other sports were pushed and the deploy
#     dispatched; the sync-failure Discord notice then follows.
# A held pull is pushed to sync/<kind>-hold-<sport> (never force-pushed; an
# existing branch is left as it is) with a pull request, then dropped from
# what goes to main with `git reset --hard "$sport_before"`.
#
# Reads (set by the caller): sport, sport_before, nav_baseline,
#   drift_baseline, checks_baseline, SYNC_REF_NAME, SYNC_RUN_URL, and the
#   functions nav_checks and drift_checks. SYNC_CHECKS_ARGS (optional) is
#   passed to sync_sport_checks.mjs (the tests point it at a scratch
#   allow-list); empty in the workflow.
# Updates: synced, held, crashed, unrun, hold_errors, nav_baseline, drift_baseline,
#   the file "$checks_baseline"; sets gate_result to kept, data-only or held.

sync_gate_sport() {
  gate_result=''
  local changed_files nav_new=0 drift_new=0 checks_new=0 checks_crashed=0 checks_unrun=0
  local nav_out='' drift_out='' checks_out='' checks_rc=0
  local kind what branch failed_out fix body

  # DATA-ONLY PULLS (front-office#446): a pull that changes nothing outside
  # <sport>/web/public/data and <sport>/data cannot change navigation, shared
  # UI or design tokens, so it skips the gates. An .R file counts as code
  # wherever it sits, so it always goes through them.
  # (Listed into a variable first: `git diff | grep -q` under pipefail can
  # fail on SIGPIPE and pass for data-only.)
  changed_files="$(git diff --name-only "$sport_before" HEAD)"
  if [ -n "$changed_files" ] \
     && ! printf '%s\n' "$changed_files" | grep -vE "^${sport}/(web/public/data|data)/" >/dev/null \
     && ! printf '%s\n' "$changed_files" | grep -E '\.R$' >/dev/null; then
    echo "$sport: data-only pull; nav, shared-UI and check gates skipped"
    echo "$sport: new commits pulled"
    synced="${synced}${synced:+, }${sport}"
    gate_result=data-only
    return 0
  fi

  # "In a new way" = failing with output different from before this pull. If
  # main was already failing identically, holding this sport would not make
  # main deployable, so it is pulled as before.
  if ! nav_out="$(nav_checks 2>&1)"; then
    if [ "$nav_out" = "$nav_baseline" ]; then
      echo "::warning::$sport: nav checks were already failing the same way before this pull; pulled as usual"
    else
      nav_new=1
    fi
  fi
  if ! drift_out="$(drift_checks 2>&1)"; then
    if [ "$drift_out" = "$drift_baseline" ]; then
      echo "::warning::$sport: shared-UI drift checks were already failing the same way before this pull; pulled as usual"
    else
      drift_new=1
    fi
  fi

  # shellcheck disable=SC2086 # SYNC_CHECKS_ARGS is a list of words on purpose
  checks_out="$(node tools/sync_sport_checks.mjs --sport "$sport" --baseline "$checks_baseline" --root . ${SYNC_CHECKS_ARGS:-} 2>&1)" || checks_rc=$?
  case "$checks_rc" in
    0) ;;
    10) checks_new=1 ;;
    11) checks_new=1; checks_unrun=1
        checks_out="# CHECK COULD NOT RUN: a check inside tools/sync_sport_checks.mjs could not run for ${sport} (reason below), so nothing is known about this pull; ${sport} is held until it runs."$'\n'"$checks_out" ;;
    *) checks_new=1; checks_crashed=1
       checks_out="# GATE CRASHED: tools/sync_sport_checks.mjs exited ${checks_rc}. This is a fault in the gate, not in ${sport}; ${sport} is held until the gate runs."$'\n'"$checks_out" ;;
  esac
  printf '%s\n' "$checks_out"

  if [ "$nav_new" = 1 ] || [ "$drift_new" = 1 ] || [ "$checks_new" = 1 ]; then
    # A nav break needs an aggregator edit on the held branch, so it takes the
    # nav-hold branch even when another gate broke too.
    if [ "$nav_new" = 1 ]; then kind=nav; elif [ "$drift_new" = 1 ]; then kind=drift; else kind=checks; fi
    what=''
    if [ "$nav_new" = 1 ]; then what='nav'; fi
    if [ "$drift_new" = 1 ]; then what="${what}${what:+ and }shared-UI drift"; fi
    if [ "$checks_crashed" = 1 ]; then what="${what}${what:+ and }(crashed) R import and design-token"
    elif [ "$checks_unrun" = 1 ]; then what="${what}${what:+ and }(could not run) R import or design-token"
    elif [ "$checks_new" = 1 ]; then what="${what}${what:+ and }R import or design-token"; fi
    branch="sync/${kind}-hold-${sport}"
    echo "::warning::$sport: this pull breaks the ${what} checks; holding it on ${branch} instead of ${SYNC_REF_NAME}"
    failed_out=''
    if [ "$nav_new" = 1 ]; then failed_out="$(printf '%s\n' '# nav checks' "$nav_out")"; fi
    if [ "$drift_new" = 1 ]; then failed_out="${failed_out}${failed_out:+$'\n'}$(printf '%s\n' '# shared-UI drift checks' "$drift_out")"; fi
    if [ "$checks_new" = 1 ]; then failed_out="${failed_out}${failed_out:+$'\n'}$(printf '%s\n' '# R import and design-token checks (tools/sync_sport_checks.mjs)' "$checks_out")"; fi
    printf '%s\n' "$failed_out"
    if git ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; then
      # Never force-push: the branch may already carry the aggregator fix.
      # Known limit: the existing PR gets no new comment; the new reasons are
      # in this run's log. Newer sport commits are pulled by the first sync
      # after that PR merges.
      echo "$sport: ${branch} already exists; left as it is (this run's reasons are above, not on its pull request)"
    else
      git push origin "HEAD:refs/heads/${branch}"
      fix=''
      if [ "$nav_new" = 1 ]; then fix="$(printf '%s\n' "$fix" \
        '**Nav:** push the matching aggregator change to this branch (`nav/switcher.json`, page counts via `node tools/fill_page_counts.mjs --write .`, or the same `navOrder.ts` edit in the other sports) and check that `node tools/check_sport_nav_sync.mjs` and `node tools/test_switcher_table.mjs` pass.')"; fi
      if [ "$drift_new" = 1 ]; then fix="$(printf '%s\n' "$fix" \
        "**Shared-UI drift:** bring ${sport}'s copy back in step in the sport repo (re-sync \`web/components/fo-shared/\` from this repo's \`shared-ui/\` with \`node tools/sync-fo-shared-ui.mjs <sport web dir>\`, or make the #130 shared files agree), and check that \`node tools/check_shared_file_drift.mjs\` and \`node tools/sync-fo-shared-ui.mjs --mirrors mlb/web nba/web nfl/web wnba/web\` pass. Once the sport repo is fixed, close this PR and delete the branch; the next sync pulls the fixed sport. If this is a planned shared-UI release, set the \`SHARED_UI_RELEASE\` repository variable, close this PR, delete the branch and re-run the sync.")"; fi
      if [ "$checks_crashed" = 1 ]; then fix="$(printf '%s\n' "$fix" \
        "**Gate crashed:** this is not a fault in ${sport}. Fix \`tools/sync_sport_checks.mjs\` (or what it runs) in a pull request to this repo, then close this PR, delete the branch and re-run the sync. Every sport with a non-data pull is held the same way until then.")"
      elif [ "$checks_unrun" = 1 ]; then fix="$(printf '%s\n' "$fix" \
        "**Check could not run:** nothing is known to be wrong with ${sport}. The reason is below (for example an unreadable allow-list on this repo's main, or a token copy that is no longer a file). Fix that cause, then close this PR, delete the branch and re-run the sync.")"
      elif [ "$checks_new" = 1 ]; then fix="$(printf '%s\n' "$fix" \
        "**R import or design-token check:** a hit or a new design-token failure is fixed in the ${sport} repo: replace \`library()\`/\`require()\` of a heavy fetch package with a \`requireNamespace()\` guard, or bring \`web/app/design-tokens.css\` back to this repo's \`assets/design-tokens.css\`. Once the sport repo is fixed, close this PR and delete the branch; the next sync pulls the fixed sport. **Exception:** a \`STALE allow-list entry\` from this repo's central \`tools/r_offline_imports_allowlist.json\` (the sport removed a grandfathered line before its own allow-list reached this repo) is fixed here: remove that entry on this branch, check that \`node tools/check_r_offline_imports.mjs\` passes, and merge this PR.")"; fi
      body="$(printf '%s\n' \
        "The automated subtree pull of **${sport}** makes the ${what} checks fail, so it was held here instead of being pushed to \`${SYNC_REF_NAME}\` (front-office#410, front-office#446, front-office#498). The other sports kept syncing and deploying." \
        '' '**To finish:**' "$fix" \
        '' \
        'This PR was opened with the workflow token, so CI does not start on its own. The first push from a person or an agent starts it.' \
        '' '```' "$failed_out" '```' '' \
        "Run: ${SYNC_RUN_URL}")"
      if ! gh pr create --base "${SYNC_REF_NAME}" --head "$branch" \
           --title "Held subtree pull: ${sport} ${what} change needs an update" \
           --body "$body"; then
        echo "::error::$sport: pushed ${branch} but could not open its pull request (is 'Allow GitHub Actions to create pull requests' on?). Open it by hand."
        hold_errors=1
      fi
    fi
    held="${held}${held:+, }${sport} (${kind})"
    if [ "$checks_crashed" = 1 ]; then crashed="${crashed}${crashed:+, }${sport}"; fi
    if [ "$checks_unrun" = 1 ]; then unrun="${unrun}${unrun:+, }${sport}"; fi
    # Drop this sport's pull from what goes to main.
    git reset --hard "$sport_before"
    gate_result=held
    return 0
  fi

  nav_baseline="$(nav_checks 2>&1 || true)"
  drift_baseline="$(drift_checks 2>&1 || true)"
  node tools/sync_sport_checks.mjs --record-baseline "$checks_baseline" --root . \
    || echo '::warning::could not re-record the design-token baseline'
  echo "$sport: new commits pulled"
  synced="${synced}${synced:+, }${sport}"
  gate_result=kept
  return 0
}
