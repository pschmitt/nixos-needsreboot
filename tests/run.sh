#!/usr/bin/env bash
# Compares made-up systems. Usage: tests/run.sh [PROGRAM]
set -euo pipefail

PROGRAM=${1:-$(dirname "$0")/../nixos-needsreboot.sh}
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT
FAILED=0

# system NAME [COMPONENT=TARGET...]: a system, by default like "base"
system() {
  local dir=$WORK/$1 change
  shift
  mkdir -p "$dir"
  ln -s /nix/store/aaa-linux-7.4/bzImage "$dir/kernel"
  ln -s /nix/store/aaa-linux-7.4-modules "$dir/kernel-modules"
  ln -s /nix/store/aaa-initrd-linux-7.4/initrd "$dir/initrd"
  ln -s /nix/store/aaa-systemd-262.2 "$dir/systemd"
  ln -s /nix/store/aaa-firmware/lib/firmware "$dir/firmware"
  echo -n "quiet loglevel=4" > "$dir/kernel-params"
  for change in "$@"
  do
    rm "$dir/${change%%=*}"
    case "$change" in
      *=) ;;
      kernel-params=*) echo -n "${change#*=}" > "$dir/kernel-params" ;;
      *) ln -s "${change#*=}" "$dir/${change%%=*}" ;;
    esac
  done
}

# check NAME EXIT_CODE PATTERN ARGS...: PATTERN "" means no output at all
check() {
  local name=$1 want=$2 pattern=$3 out rc=0
  shift 3
  out=$("$PROGRAM" --booted "$WORK/base" "$@" 2>&1) || rc=$?
  if [[ "$rc" == "$want" ]] &&
    { [[ -n "$pattern" && "$out" =~ $pattern ]] || [[ -z "$pattern" && -z "$out" ]]; }
  then
    echo "ok    $name"
  else
    echo "FAIL  $name: exit code $rc (want $want), output:"
    echo "$out"
    FAILED=1
  fi
}

# check_json NAME JQ_FILTER ARGS...
check_json() {
  local name=$1 filter=$2 out
  shift 2
  out=$("$PROGRAM" --booted "$WORK/base" --json "$@") || true
  if jq -e "$filter" <<< "$out" > /dev/null
  then
    echo "ok    $name"
  else
    echo "FAIL  $name:"
    echo "$out"
    FAILED=1
  fi
}

system base
system same
system kernel kernel=/nix/store/bbb-linux-7.4.1/bzImage
system rebuilt-kernel kernel=/nix/store/bbb-linux-7.4/bzImage
system modules kernel-modules=/nix/store/bbb-linux-7.4-modules
system params "kernel-params=quiet loglevel=7 mitigations=off"
system reordered "kernel-params=loglevel=4 quiet"
system systemd systemd=/nix/store/bbb-systemd-263
system rebuilt-systemd systemd=/nix/store/bbb-systemd-262.2
system initrd initrd=/nix/store/bbb-initrd-linux-7.4/initrd
system firmware firmware=/nix/store/bbb-firmware/lib/firmware
system no-kernel kernel=
system mixed systemd=/nix/store/bbb-systemd-263 kernel=/nix/store/bbb-linux-7.4.1/bzImage

check "same system" 2 "not required" "$WORK/same"
check "new kernel" 0 "Reboot required.*linux-7.4 -> linux-7.4.1" "$WORK/kernel"
check "rebuilt kernel" 0 "Reboot required.*\(rebuilt\)" "$WORK/rebuilt-kernel"
check "new modules" 0 "Reboot required" "$WORK/modules"
check "kernel parameters" 0 "removed: loglevel=4, added: loglevel=7 mitigations=off" "$WORK/params"
check "reordered parameters" 0 "added: loglevel=4 quiet" "$WORK/reordered"
check "new systemd" 0 "Reboot advised" "$WORK/systemd"
check "rebuilt systemd" 2 "systemd.*rebuilt" "$WORK/rebuilt-systemd"
check "initrd only" 2 "not required.*initrd" "$WORK/initrd"
check "firmware only" 2 "not required.*firmware" "$WORK/firmware"
check "missing kernel" 0 "linux-7.4 -> none" "$WORK/no-kernel"
check "the highest level wins" 0 "Reboot required" "$WORK/mixed"

check "--required initrd" 0 "Reboot required" --required initrd "$WORK/initrd"
check "--required with a list" 0 "Reboot required" --required initrd,firmware "$WORK/firmware"
check "--required all" 0 "Reboot required" --required all "$WORK/rebuilt-systemd"
check "--advised initrd" 0 "Reboot advised" --advised initrd "$WORK/initrd"
check "--info systemd" 2 "not required.*systemd" --info systemd "$WORK/systemd"
check "the last option wins" 0 "Reboot required" --ignore all --required kernel "$WORK/mixed"
check "--ignore" 2 "" --quiet --ignore kernel "$WORK/kernel"
check_json "--ignore hides the change" '.changes == []' --ignore initrd "$WORK/initrd"
check "unknown component" 1 "unknown component: foo" --required foo "$WORK/same"

check "--quiet" 0 "" --quiet "$WORK/kernel"
check "no colors in a pipe" 0 "^Reboot required" "$WORK/kernel"
check "--help" 0 "Usage" --help
check "unknown option" 1 "unknown option" --nope
check "missing system" 1 "cannot find the system" "$WORK/nope"
check "missing booted system" 1 "cannot find the booted" --booted "$WORK/nope" "$WORK/same"

check_json "JSON without changes" \
  '.reboot == false and .level == "none" and .changes == [] and (.bootedAt | fromdate > 0)' \
  "$WORK/same"
check_json "JSON of a new kernel" \
  '.reboot and .level == "required" and (.changes | length == 1) and (.changes[0]
    | .component == "kernel" and .old == "linux-7.4" and .new == "linux-7.4.1"
      and .newPath == "/nix/store/bbb-linux-7.4.1/bzImage")' \
  "$WORK/kernel"
check_json "JSON of a missing kernel" '.changes[0] | .new == null and .newPath == null' "$WORK/no-kernel"

exit "$FAILED"
