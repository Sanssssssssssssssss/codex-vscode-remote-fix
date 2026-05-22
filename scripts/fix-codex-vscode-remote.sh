#!/usr/bin/env bash
set -euo pipefail

EXT_ROOT="${VSCODE_EXTENSIONS:-$HOME/.vscode-server/extensions}"
MODE="fix"
DRY_RUN=0
INSTALL_SERVER_ENV=0
RESTART_EXTENSION_HOST=0

usage() {
  cat <<'USAGE'
Usage:
  fix-codex-vscode-remote.sh [options]

Options:
  --check                 Verify that the installed Codex extension is patched.
  --dry-run               Print what would change without writing files.
  --ext-root PATH         VS Code Remote extensions directory.
  --install-server-env    Install a VS Code Remote server-env-setup TMPDIR block.
  --restart-extension-host
                          Restart VS Code extension host after patching.
  -h, --help              Show this help.

Environment:
  CODEX_VSCODE_EXTENSION_DIR  Exact openai.chatgpt extension directory to patch.
  CODEX_IPC_TMPDIR            Preferred per-user IPC temp root for Codex.
  VSCODE_EXTENSIONS           Alternative extension root.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --check)
      MODE="check"
      ;;
    --dry-run)
      DRY_RUN=1
      ;;
    --ext-root)
      shift
      EXT_ROOT="${1:?missing path after --ext-root}"
      ;;
    --install-server-env)
      INSTALL_SERVER_ENV=1
      ;;
    --restart-extension-host)
      RESTART_EXTENSION_HOST=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

log() {
  printf '%s\n' "$*"
}

run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

find_extension_dir() {
  if [ -n "${CODEX_VSCODE_EXTENSION_DIR:-}" ]; then
    printf '%s\n' "$CODEX_VSCODE_EXTENSION_DIR"
    return
  fi

  if [ ! -d "$EXT_ROOT" ]; then
    echo "VS Code extension root not found: $EXT_ROOT" >&2
    exit 1
  fi

  find "$EXT_ROOT" -maxdepth 1 -type d -name 'openai.chatgpt-*' | sort -V | tail -n 1
}

install_server_env() {
  local env_file="$HOME/.vscode-server/server-env-setup"
  local tmp_root="${CODEX_IPC_TMPDIR:-$HOME/.vscode-server/tmp}"
  local block

  block=$(cat <<EOF
# codex-vscode-remote-ipc-fix begin
export TMPDIR="\${CODEX_IPC_TMPDIR:-$tmp_root}"
mkdir -p "\$TMPDIR" 2>/dev/null || true
chmod 700 "\$TMPDIR" 2>/dev/null || true
# codex-vscode-remote-ipc-fix end
EOF
)

  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] ensure $env_file contains codex TMPDIR block"
    return
  fi

  mkdir -p "$(dirname "$env_file")"
  if [ -f "$env_file" ] && grep -q 'codex-vscode-remote-ipc-fix begin' "$env_file"; then
    log "server-env-setup already contains Codex TMPDIR block: $env_file"
    return
  fi

  if [ ! -f "$env_file" ]; then
    printf '#!/bin/sh\n' > "$env_file"
  fi
  printf '\n%s\n' "$block" >> "$env_file"
  chmod 700 "$env_file" 2>/dev/null || true
  log "installed VS Code Remote TMPDIR block: $env_file"
}

patch_extension() {
  local ext_dir="$1"
  local target="$ext_dir/out/extension.js"
  local old='let t=yR.join(mie.tmpdir(),"codex-ipc");'
  local previous='let t=yR.join(process.env.TMPDIR||process.env.XDG_RUNTIME_DIR||process.env.HOME&&yR.join(process.env.HOME,".vscode-server","tmp")||mie.tmpdir(),"codex-ipc");'
  local new='let t=yR.join(process.env.CODEX_IPC_TMPDIR||process.env.TMPDIR||process.env.XDG_RUNTIME_DIR||process.env.HOME&&yR.join(process.env.HOME,".vscode-server","tmp")||mie.tmpdir(),"codex-ipc");'
  local backup

  if [ -z "$ext_dir" ] || [ ! -d "$ext_dir" ]; then
    echo "Codex VS Code extension not found under $EXT_ROOT" >&2
    exit 1
  fi
  if [ ! -f "$target" ]; then
    echo "extension entrypoint not found: $target" >&2
    exit 1
  fi

  if grep -Fq "$new" "$target"; then
    log "already patched: $target"
    return 0
  fi

  if [ "$MODE" = "check" ]; then
    echo "not patched: $target" >&2
    return 1
  fi

  if ! grep -Fq "$old" "$target" && ! grep -Fq "$previous" "$target"; then
    echo "known Codex IPC snippet not found in: $target" >&2
    echo "this script is version-specific and was tested with openai.chatgpt@26.519.32039" >&2
    return 1
  fi

  backup="$target.codex-ipc-fix.$(date +%Y%m%d%H%M%S).bak"
  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] copy $target to $backup"
    log "[dry-run] patch Codex IPC temp directory in $target"
    return 0
  fi

  cp "$target" "$backup"
  OLD_SNIPPET="$old" PREVIOUS_SNIPPET="$previous" NEW_SNIPPET="$new" perl -0pi -e '
    BEGIN {
      $old = $ENV{"OLD_SNIPPET"};
      $previous = $ENV{"PREVIOUS_SNIPPET"};
      $new = $ENV{"NEW_SNIPPET"};
    }
    s/\Q$old\E/$new/g;
    s/\Q$previous\E/$new/g;
  ' "$target"
  log "patched: $target"
  log "backup:  $backup"
}

restart_extension_host() {
  if [ "$RESTART_EXTENSION_HOST" -ne 1 ]; then
    return
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    log "[dry-run] restart VS Code extension host"
    return
  fi
  pkill -u "$(id -u)" -f 'bootstrap-fork --type=extensionHost' || true
  log "requested VS Code extension host restart"
}

main() {
  local ext_dir
  local tmp_root="${CODEX_IPC_TMPDIR:-$HOME/.vscode-server/tmp}"

  run mkdir -p "$tmp_root"
  run chmod 700 "$tmp_root"

  ext_dir="$(find_extension_dir)"
  patch_extension "$ext_dir"

  if [ "$INSTALL_SERVER_ENV" -eq 1 ]; then
    install_server_env
  fi

  restart_extension_host

  if [ "$MODE" = "check" ]; then
    log "Codex VS Code Remote IPC fix is installed."
  else
    log "Done. Reload the VS Code window to use the patched extension."
  fi
}

main "$@"
