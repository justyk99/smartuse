#!/usr/bin/env bash
# Stages the working directory for track-files-idea (run by `claude plugin eval --scaffold`, cwd = the case's workspace): a bare folder whose adapter switches the
# track feature on for this folder only. Nothing outside the working folder is touched, and nothing is installed.
# Guard: it runs only in an EMPTY folder. The eval harness gives no marker that this is its own temp workspace, so the check is the folder itself: a fresh workspace has
# nothing in it, and a real project (or anyone's home folder) never does, so the adapter below is never written into one by a mistaken run.
set -eu
if [ -n "$(ls -A . 2>/dev/null)" ]; then
  echo "scaffold.sh: refused, this folder is not empty; it stages the eval's own empty workspace only" >&2
  exit 1
fi
mkdir -p .claude
printf 'track: docs/track\n' > .claude/smartuse.local.md
printf '# yk demo\nA bare folder for the track-files-idea eval.\n' > README.md
