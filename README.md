# nixos-needsreboot

Tells whether a NixOS machine needs a reboot after an upgrade, and why.

```console
$ nixos-needsreboot
Reboot required
  kernel          linux-7.3.7 -> linux-7.4
  kernel-modules  linux-7.3.7-modules -> linux-7.4-modules
  systemd         systemd-262.2 (rebuilt)
  initrd          initrd-linux-7.3.7 -> initrd-linux-7.4
```

## Install

```nix
{
  inputs.nixos-needsreboot = {
    url = "github:pschmitt/nixos-needsreboot";
    inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

Then add `inputs.nixos-needsreboot.packages.${system}.default` to
`environment.systemPackages`.

## Usage

```sh
nixos-needsreboot                       # booted system against the next boot
nixos-needsreboot ./result              # against another system
nixos-needsreboot --json                # for scripts
nixos-needsreboot --quiet && reboot     # exit code only
nixos-needsreboot --required initrd     # reboot for a new initrd, too
```

| Exit code | Meaning |
|---|---|
| 0 | A reboot is required or advised |
| 2 | No reboot is needed |
| 1 | Error |

## What counts as a reason

| Component | Default level |
|---|---|
| `kernel`, `kernel-modules`, `kernel-params` | `required` |
| `systemd` | `advised` for a new version, `info` when only rebuilt |
| `initrd`, `firmware` | `info`: listed, but no reason to reboot |

`--required`, `--advised`, `--info` and `--ignore` change the level. Each takes
a comma-separated list of components, or `all`. Of several options for the same
component, the last one wins:

```sh
nixos-needsreboot --ignore all --required kernel   # only the kernel matters
```

## JSON

```json
{
  "reboot": true,
  "level": "required",
  "booted": "/nix/store/...-nixos-system-example-27.05",
  "target": "/nix/store/...-nixos-system-example-27.05",
  "bootedAt": "2027-01-02T03:04:05Z",
  "changes": [
    {
      "component": "kernel",
      "level": "required",
      "old": "linux-7.3.7",
      "new": "linux-7.4",
      "oldPath": "/nix/store/...-linux-7.3.7/bzImage",
      "newPath": "/nix/store/...-linux-7.4/bzImage"
    }
  ]
}
```

`level` is the highest level of all changes, or `none`. For `kernel-params`,
`old` holds the removed and `new` the added parameters.

## During activation

Shows the result at the end of `nixos-rebuild switch`:

```nix
system.activationScripts.nixos-needsreboot = {
  supportsDryActivation = true;
  text = ''${lib.getExe nixos-needsreboot} "$systemConfig" || true'';
};
```

## Development

`tests/run.sh` compares made-up systems, and `nix flake check` runs it.

This is a fork of
[Mynacol/nixos-needsreboot](https://codeberg.org/Mynacol/nixos-needsreboot),
which rewrote
[thefossguy/nixos-needsreboot](https://github.com/thefossguy/nixos-needsreboot)
in Bash. The `upstream` branch follows the Codeberg repository.

## License

[GPL-2.0-only](LICENSE)
