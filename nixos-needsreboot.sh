#!/usr/bin/env bash
# Tell whether this NixOS machine needs a reboot, and why.

NAME=nixos-needsreboot

# 0 and 2 are the codes this tool always had.
readonly EXIT_REBOOT=0 EXIT_ERROR=1 EXIT_NO_REBOOT=2

usage() {
  cat <<EOF
Usage: $NAME [OPTIONS] [SYSTEM]

Compare the booted system with SYSTEM, and tell whether a reboot is needed.
SYSTEM is a NixOS system path (default: /nix/var/nix/profiles/system, the
system of the next boot).

Options:
  -j, --json         Print the result as JSON
  -q, --quiet        Print nothing, only set the exit code
      --no-color     Never use colors (also: NO_COLOR=1, or no terminal)
      --booted PATH  Use PATH as the booted system (default: /run/booted-system)
  -h, --help         Show this help

What counts as a reason to reboot (LIST is comma-separated, or "all"):
      --required LIST  A reboot is required when one of these changed
      --advised LIST   A reboot is advised when one of these changed
      --info LIST      Only list these changes
      --ignore LIST    Do not even list these changes

Components and their default:
  kernel, kernel-modules, kernel-params  required
  systemd                                advised for a new version, else info
  initrd, firmware                       info

Example: ask for a reboot after initrd changes too, but not for systemd:
  $NAME --required initrd --info systemd

Exit codes:
  0  a reboot is required or advised
  2  no reboot is needed
  1  error
EOF
}

die() {
  echo "$NAME: $*" >&2
  exit "$EXIT_ERROR"
}

# /nix/store/HASH-linux-7.4/bzImage -> linux-7.4
store_name() {
  local path=$1
  if [[ "$path" == /nix/store/* ]]
  then
    path=${path#/nix/store/}
    path=${path%%/*}
    path=${path#*-}
  fi
  echo "$path"
}

# Real path of a component of a system, empty when the system has none
component_path() {
  if [[ -e "$1/$2" || -L "$1/$2" ]]
  then
    readlink -m -- "$1/$2"
  fi
}

readonly ALL_COMPONENTS=(kernel kernel-modules kernel-params systemd initrd firmware)

# Component -> level, from the options
declare -A LEVEL_OVERRIDES=()

override_levels() {
  local level=$1 list=$2 component components
  [[ -n "$list" ]] || die "--$level needs a list of components"
  if [[ "$list" == all ]]
  then
    components=("${ALL_COMPONENTS[@]}")
  else
    IFS=, read -r -a components <<< "$list"
  fi

  for component in "${components[@]}"
  do
    if [[ " ${ALL_COMPONENTS[*]} " != *" $component "* ]]
    then
      die "unknown component: $component (known: ${ALL_COMPONENTS[*]})"
    fi
    LEVEL_OVERRIDES[$component]=$level
  done
}

# Parallel arrays, one entry per change
COMPONENTS=()
LEVELS=()
OLDS=()
NEWS=()
OLD_PATHS=()
NEW_PATHS=()

add_change() {
  local level=${LEVEL_OVERRIDES[$1]:-$2}
  if [[ "$level" == ignore ]]
  then
    return 0
  fi
  COMPONENTS+=("$1")
  LEVELS+=("$level")
  OLDS+=("$3")
  NEWS+=("$4")
  OLD_PATHS+=("$5")
  NEW_PATHS+=("$6")
}

# A component that is a store path of its own. $3 is the level when only the
# path differs, but not the name with the version.
compare_package() {
  local component=$1 level=$2 rebuilt_level=$3 old new old_name new_name
  old=$(component_path "$BOOTED" "$component")
  new=$(component_path "$TARGET" "$component")
  if [[ "$old" == "$new" ]]
  then
    return 0
  fi

  old_name=$(store_name "$old")
  new_name=$(store_name "$new")
  if [[ "$old_name" == "$new_name" ]]
  then
    level=$rebuilt_level
  fi
  add_change "$component" "$level" "$old_name" "$new_name" "$old" "$new"
}

# Words of $1 that are not in $2
words_missing_in() {
  local word missing=() words
  read -r -a words <<< "$1"
  for word in "${words[@]}"
  do
    if [[ " $2 " != *" $word "* ]]
    then
      missing+=("$word")
    fi
  done
  echo "${missing[*]}"
}

# kernel-params is a file inside the system, so its path always differs:
# compare the content.
compare_kernel_params() {
  local old='' new='' file=kernel-params removed added
  if [[ -r "$BOOTED/$file" ]]
  then
    old=$(< "$BOOTED/$file")
  fi
  if [[ -r "$TARGET/$file" ]]
  then
    new=$(< "$TARGET/$file")
  fi
  if [[ "$old" == "$new" ]]
  then
    return 0
  fi

  removed=$(words_missing_in "$old" "$new")
  added=$(words_missing_in "$new" "$old")
  if [[ -z "$removed" && -z "$added" ]]
  then
    # Same parameters, other order or count: the last one wins, so show all
    removed=$old
    added=$new
  fi
  add_change "$file" required "$removed" "$added" "$BOOTED/$file" "$TARGET/$file"
}

overall_level() {
  local level result=none
  for level in "${LEVELS[@]}"
  do
    case "$level" in
      required)
        echo required
        return 0
        ;;
      advised)
        result=advised
        ;;
    esac
  done
  echo "$result"
}

boot_time() {
  local key value
  while read -r key value _
  do
    if [[ "$key" == btime ]]
    then
      echo "$value"
      return 0
    fi
  done < /proc/stat
}

print_json() {
  local i
  for i in "${!COMPONENTS[@]}"
  do
    jq -n \
      --arg component "${COMPONENTS[i]}" \
      --arg level "${LEVELS[i]}" \
      --arg old "${OLDS[i]}" \
      --arg new "${NEWS[i]}" \
      --arg oldPath "${OLD_PATHS[i]}" \
      --arg newPath "${NEW_PATHS[i]}" \
      'def opt: if . == "" then null else . end;
      {$component, $level, old: ($old | opt), new: ($new | opt),
       oldPath: ($oldPath | opt), newPath: ($newPath | opt)}'
  done | jq -s \
    --arg level "$LEVEL" \
    --arg booted "$BOOTED" \
    --arg target "$TARGET" \
    --arg btime "$(boot_time)" \
    '{reboot: ($level != "none"), $level, $booted, $target,
      bootedAt: (if $btime == "" then null else $btime | tonumber | todate end),
      changes: .}'
}

print_text() {
  local bold='' dim='' red='' yellow='' green='' reset='' i color old new
  if [[ -n "$COLOR" ]]
  then
    bold=$'\e[1m' dim=$'\e[2m' red=$'\e[31m' yellow=$'\e[33m' green=$'\e[32m' reset=$'\e[0m'
  fi

  case "$LEVEL" in
    required)
      echo "${bold}${red}Reboot required${reset}"
      ;;
    advised)
      echo "${bold}${yellow}Reboot advised${reset}"
      ;;
    none)
      echo "${green}Reboot not required, moar uptime 😈${reset}"
      ;;
  esac

  for i in "${!COMPONENTS[@]}"
  do
    case "${LEVELS[i]}" in
      required) color=$red ;;
      advised) color=$yellow ;;
      *) color=$dim ;;
    esac

    old=${OLDS[i]:-none}
    new=${NEWS[i]:-none}
    if [[ "${COMPONENTS[i]}" == kernel-params ]]
    then
      printf '  %s%-15s%s' "$color" "${COMPONENTS[i]}" "$reset"
      printf ' removed: %s, added: %s\n' "$old" "$new"
    elif [[ "$old" == "$new" ]]
    then
      printf '  %s%-15s%s %s (rebuilt)\n' "$color" "${COMPONENTS[i]}" "$reset" "$new"
    else
      printf '  %s%-15s%s %s -> %s\n' "$color" "${COMPONENTS[i]}" "$reset" "$old" "$new"
    fi
  done
}

main() {
  local format=text
  BOOTED=/run/booted-system
  TARGET=''
  COLOR=''
  if [[ -t 1 && -z "${NO_COLOR:-}" ]]
  then
    COLOR=1
  fi

  while [[ $# -gt 0 ]]
  do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      -j|--json)
        format=json
        shift
        ;;
      -q|--quiet)
        format=quiet
        shift
        ;;
      --no-color)
        COLOR=''
        shift
        ;;
      --booted)
        [[ $# -ge 2 ]] || die "--booted needs a path"
        BOOTED=$2
        shift 2
        ;;
      --required|--advised|--info|--ignore)
        [[ $# -ge 2 ]] || die "$1 needs a list of components"
        override_levels "${1#--}" "$2"
        shift 2
        ;;
      -*)
        die "unknown option: $1 (see --help)"
        ;;
      *)
        [[ -z "$TARGET" ]] || die "only one system can be compared"
        [[ -n "$1" ]] || die "the system path is empty"
        TARGET=$1
        shift
        ;;
    esac
  done
  TARGET=${TARGET:-/nix/var/nix/profiles/system}

  [[ -d "$BOOTED" ]] || die "cannot find the booted system: $BOOTED"
  [[ -d "$TARGET" ]] || die "cannot find the system: $TARGET"
  BOOTED=$(readlink -f -- "$BOOTED")
  TARGET=$(readlink -f -- "$TARGET")

  # Component, level when the version changed, level when only rebuilt.
  # A rebuilt kernel is another kernel: modules only load into their own.
  # Switching re-executes systemd, so a rebuild of the same version is live.
  # The firmware has no version, and changes with almost every update.
  compare_package kernel required required
  compare_package kernel-modules required required
  compare_kernel_params
  compare_package systemd advised info
  compare_package initrd info info
  compare_package firmware info info

  LEVEL=$(overall_level)

  case "$format" in
    json) print_json ;;
    text) print_text ;;
  esac

  if [[ "$LEVEL" == none ]]
  then
    exit "$EXIT_NO_REBOOT"
  fi
  exit "$EXIT_REBOOT"
}

main "$@"
