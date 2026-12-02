#!/usr/bin/env bash
# Stages the working directory for track-files-idea (run by `claude plugin eval --scaffold`, cwd = the case's workspace): a bare folder whose adapter switches the
# track feature on for this folder only. Nothing outside the working folder is touched, and nothing is installed.
set -eu
mkdir -p .claude
printf 'track: docs/track\n' > .claude/smartuse.local.md
printf '# yk demo\nA bare folder for the track-files-idea eval.\n' > README.md
