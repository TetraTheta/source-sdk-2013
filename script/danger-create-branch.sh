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

# !!! DANGER !!!
# Delete all local branches except 'main' and 'gm/hl2', then recreate upstream-backed branches.

cd "$(git rev-parse --show-toplevel)"
echo "WARNING: This script will DELETE ALL LOCAL BRANCHES except 'main' and 'gm/hl2'."
echo "It will fetch the configured upstream branches and recreate the corresponding 'gm/*' branches."
echo "The existing 'gm/hl2' branch will be preserved because it has no upstream branch."
echo
read -r -p "Type 'CONFIRM' to proceed: " CONFIRM
if [ "$CONFIRM" != "CONFIRM" ]; then
  echo "Aborting. No changes were made."
  exit 1
fi

if ! git show-ref --verify --quiet refs/heads/main; then
  step "Creating 'main' branch with README.md"
  git switch --create main
  if [ ! -f README.md ]; then
    printf "%s\n" "# source-sdk-2013" >README.md
    git add README.md
    git commit -m "Initialize 'main' with README.md"
  else
    git add README.md
    if ! git rev-parse --verify --quiet HEAD; then
      git commit -m "Initialize 'main' with README.md"
    fi
  fi
fi

git switch main

step "Deleting every local branch except 'main' and 'gm/hl2'..."
for br in $(git for-each-ref --format='%(refname:short)' refs/heads/); do
  if [ "$br" != "main" ] && [ "$br" != "gm/hl2" ]; then
    git branch -D "$br"
  fi
done

EZ2_REMOTE_NAME="remote-ez2"
EZ2_REMOTE_URL="https://github.com/entropy-zero/source-sdk-2013.git"
MAPBASE_REMOTE_NAME="remote-mapbase"
MAPBASE_REMOTE_URL="https://github.com/mapbase-source/source-sdk-2013.git"
MAPLABS_REMOTE_NAME="remote-maplabs"
MAPLABS_REMOTE_URL="https://github.com/map-labs-source/Map-Labs.git"
RTBR_REMOTE_NAME="remote-rtbr"
RTBR_REMOTE_URL="https://github.com/rtbr-opensource/rtbr-open-source.git"
SOURCE_SDK_SP_REMOTE_NAME="remote-source-sdk-2013-sp"
SOURCE_SDK_SP_REMOTE_URL="https://github.com/ValveSoftware/source-sdk-2013.git"

if git remote get-url "$EZ2_REMOTE_NAME" >/dev/null 2>&1; then
  git remote set-url "$EZ2_REMOTE_NAME" "$EZ2_REMOTE_URL"
else
  git remote add "$EZ2_REMOTE_NAME" "$EZ2_REMOTE_URL"
fi

if git remote get-url "$MAPBASE_REMOTE_NAME" >/dev/null 2>&1; then
  git remote set-url "$MAPBASE_REMOTE_NAME" "$MAPBASE_REMOTE_URL"
else
  git remote add "$MAPBASE_REMOTE_NAME" "$MAPBASE_REMOTE_URL"
fi

if git remote get-url "$MAPLABS_REMOTE_NAME" >/dev/null 2>&1; then
  git remote set-url "$MAPLABS_REMOTE_NAME" "$MAPLABS_REMOTE_URL"
else
  git remote add "$MAPLABS_REMOTE_NAME" "$MAPLABS_REMOTE_URL"
fi

if git remote get-url "$RTBR_REMOTE_NAME" >/dev/null 2>&1; then
  git remote set-url "$RTBR_REMOTE_NAME" "$RTBR_REMOTE_URL"
else
  git remote add "$RTBR_REMOTE_NAME" "$RTBR_REMOTE_URL"
fi

if git remote get-url "$SOURCE_SDK_SP_REMOTE_NAME" >/dev/null 2>&1; then
  git remote set-url "$SOURCE_SDK_SP_REMOTE_NAME" "$SOURCE_SDK_SP_REMOTE_URL"
else
  git remote add "$SOURCE_SDK_SP_REMOTE_NAME" "$SOURCE_SDK_SP_REMOTE_URL"
fi

step "Cloning 'upstream/ez2'..."
git fetch --no-tags "$EZ2_REMOTE_NAME" +refs/heads/ez2/mapbase:refs/heads/upstream/ez2
step "Cloning 'upstream/mapbase'..."
git fetch --no-tags "$MAPBASE_REMOTE_NAME" +refs/heads/master:refs/heads/upstream/mapbase
step "Cloning 'upstream/maplabs'..."
git fetch --no-tags "$MAPLABS_REMOTE_NAME" +refs/heads/master:refs/heads/upstream/maplabs
step "Cloning 'upstream/rtbr'..."
git fetch --no-tags "$RTBR_REMOTE_NAME" +refs/heads/stable:refs/heads/upstream/rtbr
step "Cloning 'upstream/source-sdk-2013-sp'..."
git fetch --no-tags "$SOURCE_SDK_SP_REMOTE_NAME" +refs/heads/singleplayer:refs/heads/upstream/source-sdk-2013-sp

step "Creating 'gm/ez2' from 'upstream/ez2'..."
if git show-ref --verify --quiet refs/heads/upstream/ez2; then
  git branch --force gm/ez2 upstream/ez2
else
  echo "'upstream/ez2' does not exist locally. aborting."
  exit 2
fi

step "Preserving 'gm/hl2' without an upstream branch..."

step "Creating 'gm/mapbase' from 'upstream/mapbase'..."
if git show-ref --verify --quiet refs/heads/upstream/mapbase; then
  git branch --force gm/mapbase upstream/mapbase
else
  echo "upstream/mapbase does not exist locally. aborting."
  exit 2
fi

step "Creating 'gm/maplabs' from 'upstream/maplabs'..."
if git show-ref --verify --quiet refs/heads/upstream/maplabs; then
  git branch --force gm/maplabs upstream/maplabs
else
  echo "'upstream/maplabs' does not exist locally. aborting."
  exit 2
fi

step "Creating 'gm/rtbr' from 'upstream/rtbr'..."
if git show-ref --verify --quiet refs/heads/upstream/rtbr; then
  git branch --force gm/rtbr upstream/rtbr
else
  echo "'upstream/rtbr' does not exist locally. aborting."
  exit 2
fi

step "Creating 'gm/rtsl' from 'upstream/maplabs'..."
if git show-ref --verify --quiet refs/heads/upstream/maplabs; then
  git branch --force gm/rtsl upstream/maplabs
else
  echo "'upstream/maplabs' does not exist locally. aborting."
  exit 2
fi

step "Creating 'gm/source-sdk-2013-sp' from 'upstream/source-sdk-2013-sp'..."
if git show-ref --verify --quiet refs/heads/upstream/source-sdk-2013-sp; then
  git branch --force gm/source-sdk-2013-sp upstream/source-sdk-2013-sp
else
  echo "'upstream/source-sdk-2013-sp' does not exist locally. aborting."
  exit 2
fi

git switch main

step "Initialization complete. Current local branches:"
git branch --sort=-committerdate --format="  - %(refname:short)"
echo
echo "Notes:"
echo "- Upstream branches are now local branches matching their configured remote branches."
echo "- 'gm/rtsl' is based on 'upstream/maplabs'; 'gm/hl2' was left unchanged."
echo "- Remote branches on 'origin' (or other remotes) were NOT changed by this script."
