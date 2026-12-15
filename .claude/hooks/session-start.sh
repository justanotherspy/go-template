#!/usr/bin/env bash
# Claude Code SessionStart hook (wired in .claude/settings.json).
#
# In a Claude Code on the web session (CLAUDE_CODE_REMOTE=true) the container
# is fresh: install just and anything else missing with scripts/setup.sh,
# download the modules, install gopls for the go-lsp plugin, and build the
# pinned dev tools in the background so the session does not wait for them.
# Logs go to a temp dir, not into Claude's context. On a personal machine the
# tools are the user's business and this does nothing. Never fails: a hook
# error must not cost a session.
set -u
root="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$root" || exit 0

if [ "${CLAUDE_CODE_REMOTE:-}" != true ]; then
  exit 0
fi

log_dir="${TMPDIR:-/tmp}/go-template-session"
mkdir -p "$log_dir" || exit 0
export GOTOOLCHAIN=auto

if ! scripts/setup.sh --yes --no-tools >"$log_dir/setup.log" 2>&1; then
  echo "scripts/setup.sh failed; see $log_dir/setup.log, then run scripts/setup.sh."
  exit 0
fi

# just goes to ~/.local/bin for a non-root user: put it on the session's PATH.
if [ "$(id -u)" -ne 0 ] && [ -n "${CLAUDE_ENV_FILE:-}" ]; then
  echo "export PATH=\"\$HOME/.local/bin:\$PATH\"" >>"$CLAUDE_ENV_FILE"
  export PATH="$HOME/.local/bin:$PATH"
fi

go mod download >>"$log_dir/setup.log" 2>&1 || true
just lsp >>"$log_dir/setup.log" 2>&1 || true
nohup just tools >"$log_dir/tools.log" 2>&1 &

echo "Dev station ready: $(go env GOVERSION 2>/dev/null), just $(just --version 2>/dev/null | awk '{print $2}'). Pinned tools are building in the background (log: $log_dir/tools.log); just check runs the gate."
exit 0
