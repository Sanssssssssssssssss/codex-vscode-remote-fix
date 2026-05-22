# Codex VS Code Remote IPC Fix

Fix for `openai.chatgpt@26.519.32039` (`Codex - OpenAI's coding agent`) failing to open in VS Code Remote when `/tmp/codex-ipc` is owned by another user.

## Symptom

The Codex panel opens to an error state, and the VS Code Remote extension log contains:

```text
listen EACCES: permission denied /tmp/codex-ipc/ipc-<uid>.sock
Codex app-server process exited unexpectedly
```

This happens on shared remote machines or HPC login nodes where another user has already created `/tmp/codex-ipc` with private permissions.

## Fix

Run this on the remote machine:

```bash
./scripts/fix-codex-vscode-remote.sh --install-server-env
```

Then reload the VS Code window:

```text
Developer: Reload Window
```

To verify:

```bash
./scripts/fix-codex-vscode-remote.sh --check
```

## What It Changes

The script patches the installed Codex VS Code extension at:

```text
~/.vscode-server/extensions/openai.chatgpt-*/out/extension.js
```

It changes the Unix socket directory from shared `/tmp/codex-ipc` to a user-controlled temp directory. The patched lookup order is:

1. `CODEX_IPC_TMPDIR`
2. `TMPDIR`
3. `XDG_RUNTIME_DIR`
4. `~/.vscode-server/tmp`
5. system temp directory

It also writes an optional VS Code Remote `server-env-setup` block so future VS Code server sessions inherit a private `TMPDIR`.

## Notes

This is an idempotent local workaround for extension version `26.519.32039`. VS Code extension updates can overwrite installed extension files; rerun the script after updating Codex if the problem returns.

The script creates a timestamped backup before editing the extension file.
