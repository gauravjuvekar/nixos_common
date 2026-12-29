---
name: track-hacks
description: Keep HACKS.md up to date when adding bug workarounds, nixpkgs-patcher patches, or nixpkgs-master prefetches, and reevaluate and remove obsolete hacks after flake.lock updates.
---

# Track and prune hacks

`HACKS.md` at the repository root is the index of all active workarounds, `nixpkgs-patcher` patches, `nixpkgs-master` prefetches, and tracked upstream bugs. Keep inline comments beside the code as well—do not delete inline comments when adding entries to `HACKS.md`.

## When adding a workaround or prefetched fix

Before adding a local workaround for a `nixpkgs` bug, follow the `check-nixpkgs-fixes` skill to check for an upstream PR first.

Whenever you add any of the following, add or update a row in `HACKS.md` in the appropriate section (`nixpkgs-patcher` patches, `nixpkgs-master` prefetches, `nixpkgs` / NixOS workarounds, or Other upstream project bugs & workarounds):

- A `nixpkgs-patch-pr-<num>` input in `flake.nix`
- A package pulled from `nixpkgs-master` because a fix has not reached `nixos-unstable` yet
- Any overlay, `overrideAttrs`, patch, module setting, or script workaround for an upstream bug

Include:
1. Affected file path(s) and a short description of the workaround and root cause.
2. Upstream issue/PR link(s) plus a tracker link when one exists (for `NixOS/nixpkgs` PRs, include `https://nixpk.gs/pr-tracker.html?pr=<num>`; for kernel/mailing-list fixes, link Bugzilla/Patchwork).
3. A concrete removal condition.

## After `flake.lock` updates

Whenever `flake.lock` is updated (or when auditing hacks), reevaluate every entry in `HACKS.md` against the newly pinned revisions:

1. **`nixpkgs-patcher` patches (`nixpkgs-patch-pr-*`)**:
   - Check whether the PR has reached the newly locked `nixpkgs` revision (via `https://nixpk.gs/pr-tracker.html?pr=<num>`, GitHub PR merge commit vs. the locked `nixpkgs` rev, or inspecting the pinned `nixpkgs` source).
   - If already included, remove the `nixpkgs-patch-pr-*` input from `flake.nix`, update `flake.lock` to drop the unused input, and remove its row from `HACKS.md`.
2. **`nixpkgs-master` prefetches**:
   - Check whether the fix or required version is now in the locked `nixpkgs` (`nixos-unstable`). If so, switch back to `pkgs` (and drop `nixpkgs-master` from `flake.nix`/`flake.lock` if unused) and remove the row from `HACKS.md`.
3. **`nixpkgs` / NixOS and other upstream workarounds**:
   - Check the linked upstream issue, PR, tracker, and the newly pinned package, module, or kernel source (and test removing the override/patch when no tracker exists).
   - If fixed in the pinned revision, remove the workaround and its inline comment, validate the build (`validate-nix-config`), and remove the row from `HACKS.md`.
   - If a local `nixpkgs` workaround now has an upstream fix PR that has not reached `nixos-unstable`, replace it with `nixpkgs-patcher` per `check-nixpkgs-fixes` and update `HACKS.md`.
   - If still needed, keep the row and update any changed upstream tracker links or status notes.
