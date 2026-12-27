#!/usr/bin/env bash

# Output the original string/path if it is no symlink.
readlink() {
  canonical="$(command readlink -m "$1")"
  if [ -n "$1" ]; then
    echo "$canonical"
  else
    echo "$1"
  fi
}

# The systems to compare.
booted="$(readlink /run/booted-system)"
if [ "$#" -ge "1" ]; then
  built="$(readlink "$1")"
else
  built="$(readlink /nix/var/nix/profiles/system)"
fi


# Extract the derivation name from its path.
strip() {
  path="$1"
  path="${path#/nix/store/*-}"
  path="${path%%/*}"
  echo "$path"
}

# Compare a path between the two systems to compare.
# Outputs a pretty string for the name/version change.
compare() {
  a="$(readlink "$booted/$1")"
  b="$(readlink "$built/$1")"
  if [ "$a" != "$b" ]; then
    echo "$(strip "$a") ➡️ $(strip "$b")"
  else
    echo ""
  fi
}


version_changes=""

for element in "kernel" "kernel-modules" "initrd"; do
  out="$(compare "$element")"
  if [ "$out" != "" ]; then
    version_changes="$version_changes$out\n"
  fi
done


if [ "$version_changes" = "" ]; then
  echo "Reboot not required, moar uptime 😈"
  exit 2
else
  echo -e "Your kernel/systemd version changed. \e[1mReboot is advised.\e[0m"
  echo -e "$version_changes"
  exit 0
fi
