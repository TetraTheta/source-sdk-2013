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

stage() {
  STAGE=$1
  step "[$BRANCH] $STAGE"
}

error() {
  if [[ ${COLOR_STEPS:-0} == 1 ]]; then
    printf '\033[31m%s\033[0m\n' "$*" >&2
  else
    printf '%s\n' "$*" >&2
  fi
}

fail() {
  error "ERROR: $*"
  exit 1
}

assert_clean() {
  local changes
  changes=$(git status --porcelain=v1 --untracked-files=all --ignore-submodules=none)
  [[ -z "$changes" ]] || fail "Working tree changed; commit or preserve your files before continuing:"$'\n'"$changes"
}

clean_generated_source() {
  local directory target links
  [[ $(git branch --show-current) == main ]] || return 1
  for directory in sp src game; do
    [[ -z $(git ls-files -- "$directory") ]] || return 1
    [[ ! -L "$ROOT/$directory" ]] || return 1
    [[ ! -e "$ROOT/$directory" ]] && continue
    [[ -d "$ROOT/$directory" ]] || return 1
    target=$(realpath -e -- "$ROOT/$directory") || return $?
    [[ "$target" == "$(realpath -e -- "$ROOT")/$directory" ]] || return 1
    # Git for Windows exposes both junctions and symbolic links as find's type l.
    links=$(find -P "$target" -type l -print -quit) || return $?
    [[ -z "$links" ]] || return 1
    rm -rf -- "$target" || return $?
  done
}

discard_build_changes() {
  # The initial clean-tree check makes every subsequent tracked diff disposable.
  git restore --source=HEAD --staged --worktree -- .
}

finish() {
  local result=$? cleanup_result=0
  trap - EXIT INT TERM
  set +e
  cd "$ROOT"
  if [[ ${OWN_SP:-0} == 1 ]]; then
    discard_build_changes && git switch --no-overwrite-ignore main && clean_generated_source
    cleanup_result=$?
  fi
  if ((cleanup_result != 0)); then
    error 'Recovery incomplete: preserve changes, switch to main, and inspect sp, src, and game before removing them.'
    result=1
  fi
  if [[ ${LOCKED:-0} == 1 ]]; then
    rmdir "$LOCK_DIR"
  fi
  if ((result != 0)); then
    error "Result: $result | branch: ${BRANCH:-preflight} | stage: ${STAGE:-preflight}"
  else
    printf '\nResult: %s | branch: %s | stage: %s\n' "$result" "${BRANCH:-preflight}" "${STAGE:-preflight}"
  fi
  printf 'Copied DLLs:\n%s\n' "${COPIED:-  (none)}"
  [[ -z ${LOG:-} ]] || printf 'Log: %s\n' "$LOG"
  if [[ -t 0 ]]; then
    read -r -n 1 -s -p 'Press any key to continue...'
    echo
  fi
  exit "$result"
}

native() {
  MSYS2_ARG_CONV_EXCL='*' "$@"
}

check_dll() {
  local size offset flags
  [[ -s "$1" ]] || fail "Missing DLL: $1"
  size=$(stat -c %s -- "$1") || return $?
  ((size >= 88)) || fail "Truncated DLL: $1"
  [[ $(od -An -tx1 -N2 -- "$1" | tr -d '[:space:]') == 4d5a ]] || fail "Invalid DOS header: $1"
  offset=$(od --endian=little -An -tu4 -j60 -N4 -- "$1") || return $?
  ((offset >= 64 && offset <= size - 24)) || fail "Invalid PE offset: $1"
  [[ $(od -An -tx1 -j "$offset" -N6 -- "$1" | tr -d '[:space:]') == 504500004c01 ]] || fail "Expected x86 PE: $1"
  flags=$(od --endian=little -An -tu2 -j "$((offset + 22))" -N2 -- "$1") || return $?
  ((flags & 0x2000)) || fail "Expected DLL flag: $1"
}

build_variant() {
  local variant=$1 shader_variant=${2:-$1} name target project properties
  for name in Client Server Shaders; do
    [[ "$BRANCH" != gm/ez2 || "$name" != Shaders ]] || continue
    if [[ "$name" == Shaders ]]; then
      name="$name ($shader_variant)"
    else
      name="$name ($variant)"
    fi
    # MSBuild replaces solution project name punctuation with underscores.
    target=$(printf '%s' "$name" | sed 's/[%$@;.()\x27]/_/g')
    grep -Fq "= \"$name\", " everything.sln || fail "Project not found: $name"
    project=$(grep -F "= \"$name\", " everything.sln | cut -d '"' -f 6 | tr -d '\r')
    project=$(cygpath -u "$project")
    grep -Fq 'Release|Win32' "$project" || fail "Release/Win32 project configuration missing: $project"
    stage "Check settings: $name (solution platform: $SOLUTION_PLATFORM)"
    properties=$(native "$MSBUILD" "$project" -nologo '-property:Configuration=Release;Platform=Win32;PlatformToolset=v143' -getProperty:PlatformToolset,WindowsTargetPlatformVersion,VCToolsVersion) || return $?
    printf '%s\n' "$properties"
    grep -Eq '"PlatformToolset": "v143"' <<<"$properties" || fail "Expected effective v143 toolset: $name"
    grep -Eq '"WindowsTargetPlatformVersion": "[0-9][^"]*"' <<<"$properties" || fail "Windows SDK is missing: $name"
    grep -Eq '"VCToolsVersion": "14\.[0-9][^"]*"' <<<"$properties" || fail "MSVC tools are missing: $name"
    stage "Rebuild $name"
    # Keep literal quotes so MSBuild does not split RTSL's comma into two targets.
    native "$MSBUILD" everything.sln "-target:\"$target:Rebuild\"" "-property:Configuration=Release;Platform=$SOLUTION_PLATFORM;PlatformToolset=v143" -maxCpuCount:1 -nodeReuse:false -verbosity:minimal || return $?
  done
}

restore_solution_configurations() {
  local solution=everything.sln temporary=everything.sln.gunmaster guid project_guids
  if grep -Eq '^[[:space:]]*Release\|x86[[:space:]]*=' "$solution" ||
    grep -Eq '^[[:space:]]*Release\|Win32[[:space:]]*=' "$solution"; then
    return 0
  fi
  [[ -s "$solution" ]] || fail 'Visual Studio upgrade removed everything.sln.'
  project_guids=$(sed -nE 's/^Project\("[^"]+"\) = "[^"]+", "[^"]+", "(\{[[:xdigit:]-]+\})"$/\1/p' "$solution") || return $?
  [[ -n "$project_guids" ]] || fail 'VPC generated no projects in everything.sln.'
  if grep -Fxq 'Global' "$solution"; then
    sed '/^Global$/,$d' "$solution" > "$temporary" || return $?
  else
    cp -- "$solution" "$temporary" || return $?
  fi
  {
    cat <<'EOF'
Global
	GlobalSection(SolutionConfigurationPlatforms) = preSolution
		Debug|x86 = Debug|x86
		Release|x86 = Release|x86
	EndGlobalSection
	GlobalSection(ProjectConfigurationPlatforms) = postSolution
EOF
    while IFS= read -r guid; do
      printf '\t\t%s.Debug|x86.ActiveCfg = Debug|Win32\n' "$guid"
      printf '\t\t%s.Debug|x86.Build.0 = Debug|Win32\n' "$guid"
      printf '\t\t%s.Release|x86.ActiveCfg = Release|Win32\n' "$guid"
      printf '\t\t%s.Release|x86.Build.0 = Release|Win32\n' "$guid"
    done <<< "$project_guids"
    cat <<'EOF'
	EndGlobalSection
	GlobalSection(SolutionProperties) = preSolution
		HideSolutionNode = FALSE
	EndGlobalSection
EndGlobal
EOF
  } >> "$temporary" || return $?
  mv -- "$temporary" "$solution" || return $?
}

copy_variant() {
  local source=$1 destination=$2 dll expected actual
  local -a dlls=(client.dll server.dll)
  [[ "$BRANCH" == gm/ez2 ]] || dlls+=(game_shader_dx9.dll)
  for dll in "${dlls[@]}"; do
    check_dll "$GAME_ROOT/$source/bin/$dll" || return $?
  done
  mkdir -p "$destination" || return $?
  for dll in "${dlls[@]}"; do
    expected=$(sha256sum "$GAME_ROOT/$source/bin/$dll" | cut -d ' ' -f 1) || return $?
    cp -- "$GAME_ROOT/$source/bin/$dll" "$destination/$dll" || return $?
    COPIED+="  $destination/$dll"$'\n'
    actual=$(sha256sum "$destination/$dll" | cut -d ' ' -f 1) || return $?
    [[ "$expected" == "$actual" ]] || fail "Copy verification failed: $destination/$dll"
    printf 'SHA256 %s  %s\n' "$actual" "$destination/$dll"
  done
  local config="$GAME_ROOT/$source/scripts/sc_clean.txt" config_destination="${destination%/bin}/scripts/sc_clean.txt"
  [[ -f "$config" ]] || fail "Missing clean configuration: $config"
  # Keep user-edited cleanup patterns on subsequent builds.
  if [[ ! -e "$config_destination" ]]; then
    mkdir -p "${config_destination%/*}" || return $?
    cp -- "$config" "$config_destination" || return $?
    COPIED+="  $config_destination"$'\n'
    cmp -s -- "$config" "$config_destination" || fail "Copy verification failed: $config_destination"
  fi
}

main() {
  OWN_SP=0
  LOCKED=0
  COPIED=''
  LOG=''
  BRANCH=preflight
  ROOT=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)
  cd "$ROOT"
  trap finish EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  local -a all_branches=(gm/ez2 gm/mapbase gm/maplabs gm/rtbr gm/rtsl gm/source-sdk-2013-sp)
  local -a branches=()
  local requested
  if (($# == 0)); then
    branches=("${all_branches[@]}")
  else
    for requested in "$@"; do
      case "$requested" in
      ez2|mapbase|maplabs|rtbr|rtsl|source-sdk-2013-sp)
        requested="gm/$requested"
        ;;
      esac
      case "$requested" in
      gm/ez2|gm/mapbase|gm/maplabs|gm/rtbr|gm/rtsl|gm/source-sdk-2013-sp)
        branches+=("$requested")
        ;;
      *) fail "Unknown branch: $requested (use a branch name such as rtbr or gm/rtbr)." ;;
      esac
    done
  fi
  stage preflight
  [[ $(uname -s) == MINGW* ]] || fail 'Run this script with Git Bash on Windows.'
  command -v iconv >/dev/null || fail 'iconv is missing.'
  LOCK_DIR="$(git rev-parse --absolute-git-dir)/gunmaster-build.lock"
  mkdir "$LOCK_DIR" || fail "Build lock exists: $LOCK_DIR (remove only after confirming no build is running)."
  LOCKED=1
  [[ $(git branch --show-current) == main ]] || fail 'Start on main.'
  assert_clean
  for directory in sp src game; do
    [[ ! -e "$directory" && ! -L "$directory" ]] || fail "Existing $directory directory: inspect and remove it manually first."
  done
  local branch directory SOURCE_ROOT GAME_ROOT
  for branch in "${branches[@]}"; do
    git show-ref --verify --quiet "refs/heads/$branch" || fail "Missing local branch: $branch"
  done
  local vswhere='/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe' installation
  [[ -f "$vswhere" ]] || fail 'vswhere.exe is missing.'
  installation=$(native "$vswhere" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | tr -d '\r')
  [[ -n "$installation" ]] || fail 'Visual Studio C++ build tools are missing.'
  installation=$(cygpath -u "$installation")
  MSBUILD="$installation/MSBuild/Current/Bin/MSBuild.exe"
  DEVENV="$installation/Common7/IDE/devenv.com"
  [[ -f "$MSBUILD" && -f "$DEVENV" ]] || fail 'MSBuild.exe or devenv.com is missing.'
  local registry kits
  registry=$(native reg.exe query 'HKLM\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\10.0\Projects\{8BC9CEB8-8B4A-11D0-8D11-00A0C91BC942}' /v DefaultProjectExtension) || fail 'Apply fix-vpc-regkey.reg first.'
  grep -Eq 'REG_SZ[[:space:]]+vcproj[[:space:]]*$' <<<"$registry" || fail 'Apply fix-vpc-regkey.reg first.'
  compgen -G "$installation/MSBuild/Microsoft/VC/*/Platforms/Win32/PlatformToolsets/v143/Toolset.props" >/dev/null || fail 'Install MSVC v143 x86 tools.'
  kits=$(native reg.exe query 'HKLM\SOFTWARE\Microsoft\Windows Kits\Installed Roots' /v KitsRoot10 | sed -n 's/.*REG_SZ[[:space:]]*//p' | tr -d '\r') || fail 'Windows SDK registry entry is missing.'
  [[ -n "$kits" ]] || fail 'Windows SDK registry entry is missing.'
  kits=$(cygpath -u "$kits")
  compgen -G "${kits%/}/Lib/*/um/x86/kernel32.lib" >/dev/null || fail 'Install Windows 10/11 SDK.'
  local log_dir="$(git rev-parse --absolute-git-dir)/gunmaster-build-logs"
  mkdir -p "$log_dir"
  LOG="$log_dir/$(date +%Y%m%d-%H%M%S)-$$.log"
  # Strip our ANSI colors only from the log; preserve terminal output.
  exec > >(tee -i >(sed -u $'s/\033\\[[0-9;]*m//g' >>"$LOG")) 2>&1
  local -a vpc_args
  for BRANCH in "${branches[@]}"; do
    stage checkout
    assert_clean
    git switch --no-overwrite-ignore "$BRANCH"
    OWN_SP=1
    case "$BRANCH" in
    gm/ez2)
      SOURCE_ROOT="$ROOT/sp/src"
      GAME_ROOT="$ROOT/sp/game"
      vpc_args=(/ez2)
      ;;
    gm/mapbase)
      SOURCE_ROOT="$ROOT/sp/src"
      GAME_ROOT="$ROOT/sp/game"
      vpc_args=(/hl2 /episodic)
      ;;
    gm/source-sdk-2013-sp)
      SOURCE_ROOT="$ROOT/src"
      GAME_ROOT="$ROOT/game"
      vpc_args=(/hl2 /episodic)
      ;;
    gm/rtbr)
      SOURCE_ROOT="$ROOT/sp/src"
      GAME_ROOT="$ROOT/sp/game"
      vpc_args=(/rtbr)
      ;;
    *)
      SOURCE_ROOT="$ROOT/sp/src"
      GAME_ROOT="$ROOT/sp/game"
      vpc_args=(/episodic)
      ;;
    esac
    cd "$SOURCE_ROOT"
    stage VPC
    native ./devtools/bin/vpc.exe "${vpc_args[@]}" +everything /mksln everything.sln
    [[ -s everything.sln ]] || fail 'VPC did not generate everything.sln.'
    stage upgrade
    # Visual Studio can emit either UTF-8 or CP949, depending on its environment.
    local upgrade_result=0
    native "$DEVENV" everything.sln /upgrade >"$LOG.upgrade" 2>&1 || upgrade_result=$?
    if iconv -f UTF-8 -t UTF-8 "$LOG.upgrade" >/dev/null 2>&1; then
      cat "$LOG.upgrade"
    else
      iconv -f CP949 -t UTF-8 "$LOG.upgrade"
    fi
    ((upgrade_result == 0)) || fail "Visual Studio upgrade failed: $upgrade_result"
    restore_solution_configurations
    if grep -Eq '^[[:space:]]*Release\|x86[[:space:]]*=' everything.sln; then
      SOLUTION_PLATFORM=x86
    elif grep -Eq '^[[:space:]]*Release\|Win32[[:space:]]*=' everything.sln; then
      SOLUTION_PLATFORM=Win32
    else
      fail 'Release/x86 or Release/Win32 solution configuration is missing.'
    fi
    case "$BRANCH" in
    gm/ez2) build_variant 'Entropy Zero 2' ;;
    gm/mapbase)
      build_variant HL2
      build_variant Episodic
      ;;
    gm/maplabs) build_variant Episodic ;;
    gm/rtbr) build_variant 'RTBR Release' RTBR ;;
    gm/rtsl) build_variant 'Episodic, RTSL' ;;
    gm/source-sdk-2013-sp)
      build_variant HL2
      build_variant Episodic
      ;;
    esac
    stage copy
    case "$BRANCH" in
    gm/ez2) copy_variant mod_ez2 /e/GunMaster/ez2/bin ;;
    gm/mapbase)
      local dll
      for dll in client.dll server.dll game_shader_dx9.dll; do
        check_dll "$GAME_ROOT/mod_hl2/bin/$dll"
        check_dll "$GAME_ROOT/mod_episodic/bin/$dll"
      done
      copy_variant mod_hl2 /e/GunMaster/mapbase/hl2/bin
      copy_variant mod_episodic /e/GunMaster/mapbase/episodic/bin
      ;;
    gm/maplabs) copy_variant mod_episodic /e/GunMaster/maplabs/bin ;;
    gm/rtbr) copy_variant raisingthebarredux /e/GunMaster/rtbr/bin ;;
    gm/rtsl) copy_variant mod_episodic /e/GunMaster/rtsl/bin ;;
    gm/source-sdk-2013-sp)
      copy_variant mod_hl2 /e/GunMaster/source-sdk-2013-sp/hl2/bin
      copy_variant mod_episodic /e/GunMaster/source-sdk-2013-sp/episodic/bin
      ;;
    esac
    stage cleanup
    cd "$ROOT"
    discard_build_changes
    git switch --no-overwrite-ignore main
    clean_generated_source
    OWN_SP=0
  done
  stage complete
  assert_clean
}

# Read the complete program before checkout removes this main-only script.
main "$@"
