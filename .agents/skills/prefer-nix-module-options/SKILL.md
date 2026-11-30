---
name: prefer-nix-module-options
description: Prefer existing NixOS or Home Manager module options when configuring programs and services. Use before adding extraConfig or writing a raw config file.
---

# Prefer Nix module options

Find the NixOS or Home Manager module that manages the program or service. Read it at the revision pinned in `flake.lock` to check which options it supports and what config they generate.

Use a dedicated option if one exists. Otherwise, put the directive in `settings` or the module's equivalent attribute set. For directives the options can't express, use `extraConfig` or another raw-text option the module provides. Write a raw config file only if the module has no such option.

When replacing raw config, check that the new options apply in the same scope and order and preserve behavior. Keep any directives that still need raw text.
