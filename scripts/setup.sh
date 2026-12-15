#!/usr/bin/env bash
# Set up a dev station for this repository on macOS, Linux or WSL.
# (Native Windows: run scripts/setup.ps1 from PowerShell instead.)
#
#   scripts/setup.sh            install what is missing, then build the pinned tools
#   scripts/setup.sh --check    report what is installed and what is missing; change nothing
#   scripts/setup.sh --yes      do not ask before installing (CI, containers)
#   scripts/setup.sh --no-tools skip building the pinned Go tools at the end
#
# What it installs, through the system package manager (apt, dnf or Homebrew):
# git, Go, a C compiler (the race detector needs cgo) and shellcheck. Any Go
# release from 1.21 on is enough: go.mod's toolchain line makes the go command
# download the exact release this module builds with, checksum-verified. just
# is installed from its official release at a pinned version, checked against
# a pinned SHA-256. Safe to run again: it only installs what is missing.
#
# Must stay compatible with bash 3.2, the bash macOS ships.
set -euo pipefail

# just: bump the version and all four hashes together, copying the hashes from
# the release's SHA256SUMS (https://github.com/casey/just/releases).
JUST_VERSION=1.59.0
JUST_MIN_VERSION=1.56.0
JUST_SHA256_x86_64_unknown_linux_musl=409044617b6f06517c1035e55ca38c8c856ff8b650e41bc2aa1ef82d5903a23e
JUST_SHA256_aarch64_unknown_linux_musl=23871b1702bfd550fb5f901778fd4290ecf2ee034a45a889fbe96d89b188086d
JUST_SHA256_x86_64_apple_darwin=036ead9df9bc31dbae9934ae3b4236ed124d0bafcffd33439460ae084d5c9cb7
JUST_SHA256_aarch64_apple_darwin=6574cea774ed4cae12e24b6aa11857de33e80dab4667cf628fd5840df96a2a9d

MODE=install
ASSUME_YES=0
BUILD_TOOLS=1
# The caller's PATH: the install below extends this script's own PATH, but the
# hint about the user's shell profile must judge the PATH they will have.
ORIG_PATH=$PATH
for arg in "$@"; do
  case "$arg" in
    --check) MODE=check ;;
    --yes | -y) ASSUME_YES=1 ;;
    --no-tools) BUILD_TOOLS=0 ;;
    -h | --help)
      sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "unknown option: $arg (see --help)" >&2
      exit 2
      ;;
  esac
done

cd "$(dirname "$0")/.."

say() { printf '%s\n' "$*"; }
ok() { printf '  [ok] %-11s %s\n' "$1" "$2"; }
miss() { printf '  [!!] %-11s %s\n' "$1" "$2"; }
opt() { printf '  [--] %-11s %s\n' "$1" "$2"; }
have() { command -v "$1" >/dev/null 2>&1; }

# version_ge A B: true when version A >= version B (numeric dot-separated).
version_ge() {
  local IFS=.
  # shellcheck disable=SC2206 # splitting on dots is the point
  local a=($1) b=($2) i
  for i in 0 1 2; do
    local x=${a[i]:-0} y=${b[i]:-0}
    x=${x%%[!0-9]*} y=${y%%[!0-9]*}
    if [ "${x:-0}" -gt "${y:-0}" ]; then return 0; fi
    if [ "${x:-0}" -lt "${y:-0}" ]; then return 1; fi
  done
  return 0
}

# ---- where are we -----------------------------------------------------------
OS=$(uname -s)
ARCH=$(uname -m)
WSL=0
case "$OS" in
  Linux)
    if grep -qi microsoft /proc/version 2>/dev/null; then WSL=1; fi
    ;;
  Darwin) ;;
  MINGW* | MSYS* | CYGWIN*)
    say "This is Git Bash on Windows. Run the native setup from PowerShell instead:"
    say "  powershell -ExecutionPolicy Bypass -File scripts/setup.ps1"
    exit 1
    ;;
  *)
    say "Unsupported OS: $OS. See docs/dev-setup.md for a manual setup."
    exit 1
    ;;
esac

PKG=""
if [ "$OS" = Darwin ]; then
  if have brew; then PKG=brew; fi
elif have apt-get; then
  PKG=apt
elif have dnf; then
  PKG=dnf
fi

SUDO=""
if [ "$(id -u)" -ne 0 ] && [ "$PKG" != brew ]; then SUDO=sudo; fi

if [ "$(id -u)" -eq 0 ]; then BIN_DIR=/usr/local/bin; else BIN_DIR="$HOME/.local/bin"; fi

go_version() { go env GOVERSION 2>/dev/null | sed 's/^go//'; }
just_version() { just --version 2>/dev/null | awk '{print $2}'; }
module_toolchain() { sed -n 's/^toolchain go//p' go.mod; }

# ---- check ------------------------------------------------------------------
check() {
  local missing=0 v
  say "Required:"
  if have go; then
    v=$(go_version)
    if version_ge "$v" 1.21; then ok go "go$v (this module builds with go$(module_toolchain), fetched on demand)"
    else miss go "go$v is older than 1.21, which cannot fetch the toolchain go.mod pins"; missing=1; fi
  else
    miss go "not found"; missing=1
  fi
  if have git; then ok git "$(git --version | awk '{print $3}')"; else miss git "not found"; missing=1; fi
  if have just; then
    v=$(just_version)
    if version_ge "$v" "$JUST_MIN_VERSION"; then ok just "$v"
    else miss just "$v is older than $JUST_MIN_VERSION"; missing=1; fi
  else
    miss just "not found"; missing=1
  fi

  say "Recommended:"
  if have go && [ "$(go env CGO_ENABLED 2>/dev/null)" = 1 ]; then ok cgo "tests run with the race detector"
  else opt cgo "no C compiler found: tests run without the race detector"; fi
  if have shellcheck; then ok shellcheck "$(shellcheck --version | sed -n 's/^version: //p')"; else opt shellcheck "not found (just lint-shell needs it)"; fi
  if have uv; then ok uv "$(uv --version | awk '{print $2}')"; else opt uv "not found (just zizmor and pre-commit use it; see docs/dev-setup.md)"; fi
  if have pre-commit; then ok pre-commit "installed"; else opt pre-commit "not found (uv tool install pre-commit)"; fi
  if have gopls; then ok gopls "installed"
  elif have go && [ -x "$(go env GOPATH 2>/dev/null)/bin/gopls" ]; then
    opt gopls "in $(go env GOPATH)/bin, which is not on PATH: add it in your shell profile"
  else opt gopls "not found (just lsp)"; fi
  if have gh; then ok gh "$(gh --version | awk 'NR==1 {print $3}')"; else opt gh "not found"; fi
  if have docker; then ok docker "installed"; else opt docker "not found (only for just docker-build)"; fi
  if have claude; then ok claude "installed"; else opt claude "not found (https://code.claude.com)"; fi

  if [ "$WSL" = 1 ]; then
    say "WSL:"
    case "$PWD" in
      /mnt/*) opt checkout "this clone is on the Windows drive ($PWD): clone it under ~ for much faster builds" ;;
      *) ok checkout "on the Linux filesystem" ;;
    esac
  fi
  case ":$ORIG_PATH:" in
    *":$BIN_DIR:"*) ;;
    *)
      if [ -x "$BIN_DIR/just" ]; then
        opt PATH "$BIN_DIR is not on your PATH: add this line to your shell profile (~/.zprofile, ~/.bashrc or ~/.profile), then open a new shell:"
        say "                   export PATH=\"$BIN_DIR:\$PATH\""
      fi
      ;;
  esac
  return $missing
}

if [ "$MODE" = check ]; then
  if check; then exit 0; fi
  say ""
  say "Install what is missing with: scripts/setup.sh"
  exit 1
fi

# ---- install ----------------------------------------------------------------
confirm() {
  if [ "$ASSUME_YES" = 1 ]; then return 0; fi
  if [ ! -t 0 ]; then
    say "Not a terminal: re-run with --yes to install without asking."
    exit 1
  fi
  printf '%s [y/N] ' "$1"
  read -r answer
  case "$answer" in y | Y | yes) return 0 ;; *) return 1 ;; esac
}

packages=""
need_go=0
if ! have go || ! version_ge "$(go_version)" 1.21; then need_go=1; fi
case "$PKG" in
  apt)
    have git || packages="$packages git"
    [ "$need_go" = 0 ] || packages="$packages golang-go"
    have cc || packages="$packages gcc libc6-dev"
    have shellcheck || packages="$packages shellcheck"
    have curl || packages="$packages curl ca-certificates"
    ;;
  dnf)
    have git || packages="$packages git"
    [ "$need_go" = 0 ] || packages="$packages golang"
    have cc || packages="$packages gcc glibc-devel"
    have shellcheck || packages="$packages ShellCheck"
    have curl || packages="$packages curl"
    ;;
  brew)
    have git || packages="$packages git"
    [ "$need_go" = 0 ] || packages="$packages go"
    have shellcheck || packages="$packages shellcheck"
    # The C compiler comes with the Xcode Command Line Tools.
    have cc || say "No C compiler: run 'xcode-select --install' for the race detector."
    ;;
  *)
    if [ "$OS" = Darwin ]; then
      say "Homebrew was not found. Install it from https://brew.sh, or install Go from https://go.dev/dl."
    else
      say "No supported package manager (apt, dnf). Install git, Go 1.21+ and a C compiler yourself."
    fi
    ;;
esac

if [ -n "$packages" ]; then
  say "Will install with $PKG:$packages"
  if confirm "Continue?"; then
    # Word splitting of the package list is intended.
    # shellcheck disable=SC2086
    case "$PKG" in
      apt)
        $SUDO apt-get update -q
        $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends $packages
        ;;
      dnf) $SUDO dnf install -y $packages ;;
      brew) brew install $packages ;;
    esac
  fi
fi

install_just() {
  local target sha url tmp
  case "$OS-$ARCH" in
    Linux-x86_64) target=x86_64-unknown-linux-musl; sha=$JUST_SHA256_x86_64_unknown_linux_musl ;;
    Linux-aarch64 | Linux-arm64) target=aarch64-unknown-linux-musl; sha=$JUST_SHA256_aarch64_unknown_linux_musl ;;
    Darwin-x86_64) target=x86_64-apple-darwin; sha=$JUST_SHA256_x86_64_apple_darwin ;;
    Darwin-arm64) target=aarch64-apple-darwin; sha=$JUST_SHA256_aarch64_apple_darwin ;;
    *)
      say "No pinned just build for $OS/$ARCH; install just $JUST_VERSION yourself (https://just.systems)."
      return 1
      ;;
  esac
  url="https://github.com/casey/just/releases/download/$JUST_VERSION/just-$JUST_VERSION-$target.tar.gz"
  tmp=$(mktemp -d)
  # shellcheck disable=SC2064 # expand $tmp now, while it is set
  trap "rm -rf '$tmp'" RETURN
  say "Downloading just $JUST_VERSION ($target)"
  curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp/just.tar.gz" "$url"
  if have sha256sum; then
    echo "$sha  $tmp/just.tar.gz" | sha256sum -c --quiet -
  else
    echo "$sha  $tmp/just.tar.gz" | shasum -a 256 -c --quiet -
  fi
  tar -xzf "$tmp/just.tar.gz" -C "$tmp" just
  mkdir -p "$BIN_DIR"
  install -m 0755 "$tmp/just" "$BIN_DIR/just"
  say "Installed $BIN_DIR/just"
}

if ! have just || ! version_ge "$(just_version)" "$JUST_MIN_VERSION"; then
  if confirm "Install just $JUST_VERSION into $BIN_DIR?"; then install_just; fi
fi

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    export PATH="$BIN_DIR:$PATH"
    # Make it stick for the rest of a GitHub Actions job.
    if [ -n "${GITHUB_PATH:-}" ]; then echo "$BIN_DIR" >>"$GITHUB_PATH"; fi
    ;;
esac

if [ "$BUILD_TOOLS" = 1 ] && have go && have just; then
  say "Building the pinned dev tools (the first run takes a few minutes)"
  just tools
fi

say ""
check || true
say ""
say "Next: just --list, then just check before you push. docs/dev-setup.md has the details."
