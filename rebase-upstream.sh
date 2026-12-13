#!/usr/bin/env bash
set -euo pipefail

step() {
  if [[ ${COLOR_STEPS:-0} == 1 ]]; then
    printf '\033[36m%s\033[0m\n' "$*"
    printf '\033]2;%s\007' "$*"
  else
    printf '%s\n' "$*"
  fi
}

COLOR_STEPS=0
[[ ! -t 1 ]] || COLOR_STEPS=1

# This rewrites the 'gm/*' branches so their commits appear on top of the upstreams.
# If a conflict occurs the script will stop so you can resolve it manually.

cd "$(git rev-parse --show-toplevel)"

run_rebase() {
  local index gbranch upstream
  local -a GMBRANCHES=(gm/ez2 gm/mapbase gm/maplabs gm/rtbr gm/rtsl gm/source-sdk-2013-sp)
  local -a UPSTREAMS=(upstream/ez2 upstream/mapbase upstream/maplabs upstream/rtbr upstream/maplabs upstream/source-sdk-2013-sp)

  for index in "${!GMBRANCHES[@]}"; do
    gbranch="${GMBRANCHES[$index]}"
    upstream="${UPSTREAMS[$index]}"

    if ! git show-ref --verify --quiet "refs/heads/$upstream"; then
      echo "Upstream branch '$upstream' not found locally. Run fetch-upstream.sh first."
      exit 1
    fi

    if ! git show-ref --verify --quiet "refs/heads/$gbranch"; then
      echo "Branch '$gbranch' not found locally; skipping."
      continue
    fi

    step "Rebasing '$gbranch' onto '$upstream'..."
    git switch "$gbranch"

    # Rebase commits that are unique to gbranch onto upstream.
    # --autostash helps keep working tree state; on conflict, rebase stops.
    if ! git rebase --autostash "$upstream"; then
      echo "Rebase of '$gbranch' onto '$upstream' failed due to conflicts."
      echo "Resolve conflicts, then run: git rebase --continue"
      echo "Or to abort and restore original branch: git rebase --abort"
      exit 2
    fi

    step "Rebase of '$gbranch' onto '$upstream' completed successfully."
  done

  if git show-ref --verify --quiet refs/heads/main; then
    git switch main >/dev/null
  fi

}

# Parse the complete operation before switching away from main.
run_rebase

step "All done."

read -r -n 1 -s -p "Press any key to continue..."
echo
