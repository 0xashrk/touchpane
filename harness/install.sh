#!/bin/sh
# Links this app's skills into ~/.omp/agent/skills. Re-run after adding a skill.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.omp/agent/skills"
for dir in "$here"/skills/*/; do
  [ -d "$dir" ] || continue
  ln -sfn "$dir" "$HOME/.omp/agent/skills/$(basename "$dir")"
  echo "linked $(basename "$dir")"
done
