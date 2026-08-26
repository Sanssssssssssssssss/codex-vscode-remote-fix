# Repository guidance

## Scope

This repository contains a version-specific, idempotent workaround for the Codex VS Code Remote IPC directory ownership failure. Preserve the refusal-to-patch behavior when the installed extension does not contain a known source snippet.

## Implementation

- Keep the shell script POSIX-conscious and compatible with its documented Bash entrypoint.
- Make the smallest change that preserves idempotency, timestamped backups, and a clear failure for unsupported extension versions.
- Prefer a user-controlled runtime directory. Never fall back to a shared writable IPC directory without validating ownership and permissions.
- Quote paths and variables, preserve `set -euo pipefail`, and avoid destructive cleanup of user files.
- Do not broaden process termination beyond the current user's matching extension host.

## Validation

- Run `bash -n scripts/fix-codex-vscode-remote.sh`.
- Run `./scripts/fix-codex-vscode-remote.sh --help`.
- Test patch behavior against an isolated temporary extension fixture, covering the original snippet, the previous snippet, an already-patched file, and an unknown version.
- Do not test a write path against a real VS Code installation unless the user explicitly requests it.

## Security

- Do not commit extension bundles, backups, home-directory paths, server environment files, or machine-specific logs.
- Directories holding IPC sockets must remain private to the current user.

## Code Review Rules

- Flag any patch path that can edit an unknown extension version, skip the backup, or produce a partially patched entrypoint.
- Flag path handling that can target another user's directory or create an IPC directory with broader-than-user permissions.
- Flag non-idempotent behavior: a second run must not duplicate configuration, repatch content, or damage the first backup.

## Commits

- Use a focused branch and Conventional Commits.
