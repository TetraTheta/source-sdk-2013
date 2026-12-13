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

# Fetch latest commits from the upstream repositories and place them into local
# branches under 'upstream/'.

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

cd "$(git rev-parse --show-toplevel)"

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

step "Fetched and updated:"
echo "  - upstream/ez2  <= $EZ2_REMOTE_NAME/ez2/mapbase"
echo "  - upstream/mapbase <= $MAPBASE_REMOTE_NAME/master"
echo "  - upstream/maplabs <= $MAPLABS_REMOTE_NAME/master"
echo "  - upstream/rtbr <= $RTBR_REMOTE_NAME/stable"
echo "  - upstream/source-sdk-2013-sp <= $SOURCE_SDK_SP_REMOTE_NAME/singleplayer"

read -r -n 1 -s -p "Press any key to continue..."
echo
