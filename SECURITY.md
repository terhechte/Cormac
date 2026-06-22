# Security Model

This document explains Cormac's security posture so users and packagers can
make an informed decision before running it.

## Why Cormac is not sandboxed

Cormac is a terminal workspace: its core job is spawning and managing user
shells, running command-line tools, and hosting coding agents that operate on
your repositories. That is fundamentally incompatible with the default macOS
app sandbox, which prohibits spawning arbitrary processes. Cormac therefore
ships **unsandboxed**, with the **Hardened Runtime enabled** plus a small set
of exceptions (see `App/Cormac.entitlements`):

| Entitlement | Why |
| --- | --- |
| `cs.allow-jit`, `cs.allow-unsigned-executable-memory` | MLX JIT-compiles Metal shaders for local AI inference |
| `cs.disable-library-validation` | Cormac embeds `libghostty`, a third-party xcframework |
| `cs.allow-dyld-environment-variables` | Required by the embedded terminal/agent tooling |
| `network.client` / `network.server` | Agent protocols (JSON-RPC over local transports), model downloads |
| `files.user-selected.read-write` | Opening workspaces and files |
| `automation.apple-events` | Workspace automation features |

This is the same trade-off other terminal emulators (Ghostty, iTerm2, kitty)
make. Anything your shell can do, Cormac can do — treat it with the same trust
you give your terminal.

## What the agent permission system does

When you run an ACP coding agent inside Cormac:

- **File reads and writes requested through the agent protocol are confined to
  the workspace root.** Paths are canonicalized (symlinks resolved, `..`
  normalized) before validation, and the canonical path is what gets accessed,
  so symlinks inside the workspace cannot be used to reach files outside it.
- **Permission requests are surfaced in the UI** and the agent blocks until
  you approve or deny. Requests arriving while a session is shutting down are
  automatically denied rather than left hanging.

## What it does not protect against

- **Terminal commands run by an agent (after you approve them) execute in a
  real shell** with your user's privileges. The workspace confinement above
  applies to the agent protocol's file API, not to arbitrary shell commands
  you approve.
- **Cormac itself is not a sandbox.** Untrusted code run in a Cormac terminal
  has the same access as untrusted code run in any terminal.
- **Local AI models are downloaded from Hugging Face.** Downloads are
  validated for completeness (expected files present and non-empty, disk
  space checked upfront), but model weights are trusted as published by the
  upstream repository.

## Untrusted content rendering

Markdown produced by agents is rendered with an *untrusted* policy by
default: external images are blocked and external links are neutralized, so a
prompt-injected agent cannot exfiltrate data through tracking pixels or trick
you with disguised link targets.

## Reporting a vulnerability

Please report security issues privately via GitHub security advisories (or
email the maintainer) rather than opening a public issue. Reports will be
acknowledged as quickly as possible.
