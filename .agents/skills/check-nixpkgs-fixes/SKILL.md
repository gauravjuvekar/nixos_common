---
name: check-nixpkgs-fixes
description: Check NixOS/nixpkgs for matching PRs and issues before working around a package or module bug, or when auditing existing workarounds. Use nixpkgs-patcher when an upstream PR exists and link relevant issues or PRs in comments.
---

# Check nixpkgs for upstream fixes

Before writing an overlay, override, or workaround for a nixpkgs bug (or when auditing existing ones in this repo), search `NixOS/nixpkgs` for matching PRs and issues. Check open PRs as well as PRs recently merged to `master`, `staging-next`, or `staging` that have not reached the pinned `nixpkgs` revision.

If a nixpkgs PR fixes the problem, stays scoped to the fix without pulling in unrelated rebuilds, and applies cleanly to the pinned `nixpkgs`, use `nixpkgs-patcher` instead of reimplementing it locally. Add a `nixpkgs-patch-pr-<num>` input to `flake.nix` (`nixpkgsPatcher.inputs = inputs` picks up `nixpkgs-patch-*` inputs automatically):

```nix
# <short reason> (https://github.com/NixOS/nixpkgs/pull/<num>)
nixpkgs-patch-pr-<num> = {
  url = "https://github.com/NixOS/nixpkgs/pull/<num>.diff";
  flake = false;
};
```

Lock only that input with `nix flake update nixpkgs-patch-pr-<num>`.

If no fix PR exists, implement the local workaround and add a comment beside it linking the matching nixpkgs issue (or the PR that introduced the regression, noting that no dedicated issue exists) so it is clear when the workaround can be removed. If a fix is already in the pinned `nixpkgs`, remove the workaround.

Whenever you add, change, or remove a `nixpkgs-patch-pr-<num>` input, a `nixpkgs-master` prefetch, or a local workaround, also update `HACKS.md` following the `track-hacks` skill (including a `https://nixpk.gs/pr-tracker.html?pr=<num>` tracker link for nixpkgs PRs).
