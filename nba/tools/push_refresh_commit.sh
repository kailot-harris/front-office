#!/usr/bin/env bash
# Push the refresh workflow's one data commit (NBA_analytics#728).
#
# Another writer (the game-flow archive pass, a publish) can push between the
# workflow's checkout and this push. When a push fails, fetch the branch, replay
# the commit on top of it and push again. A replay that git cannot combine fails
# the step and names the files: no side is picked and nothing is force-pushed.
set -uo pipefail

MAX_ATTEMPTS=3
WAIT="${PUSH_RETRY_WAIT_SECONDS:-5}"
branch="$(git rev-parse --abbrev-ref HEAD)"

for ((attempt = 1; attempt <= MAX_ATTEMPTS; attempt++)); do
  git push && exit 0
  echo "Push failed (attempt $attempt of $MAX_ATTEMPTS)."
  [ "$attempt" -eq "$MAX_ATTEMPTS" ] && break
  sleep $((attempt * WAIT))

  # A failed fetch is a network or auth problem; the next push reports it.
  git fetch origin "$branch" || continue
  # --autostash: a tracked file the run modified but did not commit must not
  # block the replay.
  if ! git rebase --autostash FETCH_HEAD; then
    conflicts="$(git diff --name-only --diff-filter=U | paste -sd ' ' -)"
    # Fails harmlessly when the replay stopped before it started.
    git rebase --abort 2>/dev/null
    if [ -n "$conflicts" ]; then
      echo "::error::Refresh commit not pushed: $branch moved and both sides changed the same file in ways git cannot combine: $conflicts. Run the workflow again to refresh from the new $branch."
    else
      echo "::error::Refresh commit not pushed: $branch moved and git could not replay the commit on it. See the git output above."
    fi
    exit 1
  fi
done

echo "::error::Refresh commit not pushed: push still failing after $MAX_ATTEMPTS attempts. See the git output above."
exit 1
