# nixos-needsreboot mirror

A mirror of [Mynacol/nixos-needsreboot](https://codeberg.org/Mynacol/nixos-needsreboot)
on Codeberg, so that builds do not depend on Codeberg being up. The project
itself is developed there; report issues there.

- `main` is an exact copy of the upstream branch. Do not commit to it, the
  sync overwrites it.
- `mirror` (this branch) only holds the
  [workflow](.github/workflows/sync.yaml) that syncs it twice a day.

```nix
inputs.nixos-needsreboot.url = "github:pschmitt/nixos-needsreboot/main";
```
