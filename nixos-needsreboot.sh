#!/usr/bin/env bash

booted="$(readlink /run/booted-system/{initrd,kernel,kernel-modules})"
if [ "$#" -ge "1" ]; then
  built="$(readlink "$1"/{initrd,kernel,kernel-modules})"
else
  built="$(readlink /nix/var/nix/profiles/system/{initrd,kernel,kernel-modules})"
fi

if [ "${booted}" = "${built}" ]; then
  echo "Reboot not required, moar uptime 😈"
  exit 2
else
  echo "Your kernel/systemd version changed. Reboot is advised."
  exit 0
fi
