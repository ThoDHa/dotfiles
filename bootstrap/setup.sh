#!/bin/bash
#
# Base development environment setup, with an opt-in AI phase
# Idempotent — safe to run multiple times from any directory.
#
# Usage:
#   ./bootstrap/setup.sh
#   make bootstrap
#   make bootstrap-ai
#   make bootstrap-ai TOOLS="pi claude"
#   make install-opencode | make install-claude | make install-pi
#   ./bootstrap/setup.sh [--ai] [--tool=<name>|--tools=<list>] [--plan]
#

# Fail loudly on unset variables and failed pipelines. -e is safe at top
# level: run_step runs each step in an if-guarded subshell with its own
# `set -e`, so one failed step is reported and the remaining steps still run.
set -euo pipefail

BOOTSTRAP_MODE=base
BOOTSTRAP_PLAN=0
BOOTSTRAP_TOOL=""
BOOTSTRAP_TOOLS=""
BOOTSTRAP_TOOLS_SET=0
while [ $# -gt 0 ]; do
    case "$1" in
        --ai) BOOTSTRAP_MODE=ai ;;
        --plan) BOOTSTRAP_PLAN=1 ;;
        --tool=*) BOOTSTRAP_TOOL="${1#--tool=}" ;;
        --tools=*) BOOTSTRAP_TOOLS="${1#--tools=}"; BOOTSTRAP_TOOLS_SET=1 ;;
        *) echo "Usage: $0 [--ai] [--tool=<name>|--tools=<list>] [--plan]" >&2; exit 2 ;;
    esac
    shift
done
if [ "$BOOTSTRAP_MODE" != ai ] && { [ -n "$BOOTSTRAP_TOOL" ] || [ "$BOOTSTRAP_TOOLS_SET" = 1 ]; }; then
    echo "ERROR: --tool and --tools require --ai (per-tool installs are AI-phase entry points)" >&2
    exit 2
fi
if [ -n "$BOOTSTRAP_TOOL" ] && [ "$BOOTSTRAP_TOOLS_SET" = 1 ]; then
    echo "ERROR: --tool and --tools are mutually exclusive" >&2
    exit 2
fi

# The canonical AI tool names: the --tools whitelist and the unknown-name
# errors read this list; the per-tool step mapping lives in the Makefile's
# TOOL_*_STEPS declarations.
AI_TOOLS="opencode claude pi"

# The per-tool selections; --tools (resolved below) composes them from
# the named list, the interactive prompts set them, and the per-tool
# case in the AI dispatch sets a single one.
WANT_OPENCODE=0
WANT_CLAUDE=0
WANT_PI=0

# Resolve a --tools selection list (space or comma separated) into the
# WANT_* selections: the named per-tool flows compose in one setup.sh
# run, no prompts. An explicitly empty list and unknown names both
# refuse with exit 2, so a scripted run never silently falls back to the
# interactive selection. The normalized list lands in BOOTSTRAP_TOOLS.
resolve_tools() {
    local raw="$1" t normalized=""
    raw="${raw//,/ }"
    for t in $raw; do
        case " $AI_TOOLS " in
            *" $t "*) ;;
            *) echo "ERROR: unknown tool '$t' in --tools (valid: $AI_TOOLS)" >&2; return 2 ;;
        esac
        case " $normalized " in
            *" $t "*) echo "ERROR: duplicate tool '$t' in --tools" >&2; return 2 ;;
        esac
        normalized="$normalized${normalized:+ }$t"
        case "$t" in
            opencode) WANT_OPENCODE=1 ;;
            claude)   WANT_CLAUDE=1 ;;
            pi)       WANT_PI=1 ;;
        esac
    done
    if [ -z "$normalized" ]; then
        echo "ERROR: --tools needs at least one tool (valid: $AI_TOOLS); omit --tools for the interactive selection" >&2
        return 2
    fi
    BOOTSTRAP_TOOLS="$normalized"
}
if [ "$BOOTSTRAP_TOOLS_SET" = 1 ]; then
    resolve_tools "$BOOTSTRAP_TOOLS" || exit 2
fi

# ── Resolve dotfiles root regardless of call site ─────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ── Colors ────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

print_step()    { echo -e "\n${YELLOW}▶  $1${NC}"; }
print_success() { echo -e "${GREEN}✓  $1${NC}"; }
print_error()   { echo -e "${RED}✗  $1${NC}" >&2; }

# ── Failure tracking ──────────────────────────────────────────────────────────
FAILED_STEPS=()

# Run a named step in an isolated subshell.
# Errors inside the step are caught; the main script never aborts.
run_step() {
    local label="$1"
    local fn="$2"
    if [ "$BOOTSTRAP_PLAN" = "1" ]; then
        printf 'PLAN: %s\n' "$label"
        return 0
    fi
    print_step "$label"
    if ( set -e; "$fn" ); then
        print_success "$label"
    else
        print_error "FAILED — $label"
        FAILED_STEPS+=("$label")
    fi
}

# ── Session PATH ──────────────────────────────────────────────────────────────
export PATH="$HOME/.fzf/bin:$HOME/.local/bin:$PATH"
if [ "$BOOTSTRAP_MODE" = ai ]; then
    export PATH="$HOME/.opencode/bin:$PATH"
fi
export NVM_DIR="$HOME/.nvm"

# Source NVM when it is deployed and this is a real run. The session PATH
# block above and the post-NVM-step reload in main share the same guard.
source_nvm() {
    if [ "$BOOTSTRAP_PLAN" = "0" ] && [ -s "$NVM_DIR/nvm.sh" ]; then
        \. "$NVM_DIR/nvm.sh"
    fi
}
source_nvm

# ── Base-completion evidence ────────────────────────────────────────────

# The AI deployment markers: an agents tree or any deployed helper link
# means the machine opted into the AI phase at some point. Mirrors the
# Makefile's AI_DEPLOYED probe that scopes test-links. Args: <helper name
# list> (the caller reads AI_HELPERS through the bridge, so a failed
# declaration read fails the step loudly instead of reporting markers
# absent).
ai_markers_present() {
    local h
    [ -e "$HOME/.agents" ] && return 0
    for h in $1; do
        [ -e "$HOME/.local/bin/$h" ] && return 0
    done
    return 1
}

# Whether the base phase has deployed on this machine: the stamp, or the
# manual-stow fallback (a ~/.zshrc symlink resolving into a dotfiles
# checkout's shell package, the stow layout signature) so hand-stowed
# machines are not falsely rejected.
base_deployed() {
    [ -f "$BASE_STAMP" ] && return 0
    [ -L "$HOME/.zshrc" ] || return 1
    local resolved
    resolved=$(readlink -f "$HOME/.zshrc" 2>/dev/null) || return 1
    case "$resolved" in
        */shell/.zshrc) return 0 ;;
        *) return 1 ;;
    esac
}

# Hard gate for every AI install entry point (bootstrap-ai and the three
# per-tool targets): without base evidence, refuse before any step runs.
require_base_deployed() {
    if base_deployed; then return 0; fi
    echo "ERROR: the base phase has not completed on this machine" >&2
    echo "  No stamp at $BASE_STAMP and no manual-stow fallback (a ~/.zshrc symlink resolving into a dotfiles checkout)." >&2
    echo "  Run 'make bootstrap' first, then re-run this command." >&2
    return 1
}

# ── Bootstrap declarations bridge ──────────────────────────────────────────

# Resolve a bootstrap phase declaration from the repo Makefile through the
# print bridge (make print-<NAME>): the Makefile is the single home of the
# phase surfaces, so setup.sh, the Makefile targets, and the split test all
# read the same declaration. make is a preflight dependency of that bridge;
# an absent make fails loudly here with the fix named, never as a silently
# empty surface. Args: <declaration name>
make_decl() {
    if ! command -v make >/dev/null 2>&1; then
        echo "ERROR: make is required to read the bootstrap declarations from the Makefile; install make and re-run" >&2
        return 1
    fi
    make -C "$DOTFILES_DIR" -s --no-print-directory "print-$1"
}

# The stamp a green base run writes (the directory already exists for the
# tmux build stamp), declared in the Makefile (BASE_STAMP) and read
# through the bridge so the status target names the same path.
# BOOTSTRAP_BASE_STAMP overrides for tests.
BASE_STAMP="${BOOTSTRAP_BASE_STAMP:-$(make_decl BASE_STAMP)}"

# Print the plan preview of the phase surfaces: exactly what this mode's
# phase deploys and what each per-tool AI install runs, resolved from the
# Makefile declarations. Plan mode only; the step lines below it carry the
# sequencing.
print_plan_surfaces() {
    if [ "$BOOTSTRAP_MODE" = base ]; then
        local base_pkgs
        base_pkgs=$(make_decl BASE_PACKAGES)
        printf 'PLAN: base stow packages: %s\n' "$base_pkgs"
        return 0
    fi
    local ai_pkgs oc_steps cl_steps pi_steps
    ai_pkgs=$(make_decl AI_PACKAGES)
    oc_steps=$(make_decl TOOL_OPENCODE_STEPS)
    cl_steps=$(make_decl TOOL_CLAUDE_STEPS)
    pi_steps=$(make_decl TOOL_PI_STEPS)
    printf 'PLAN: ai stow packages: %s\n' "$ai_pkgs"
    printf 'PLAN: tool opencode steps: %s\n' "$oc_steps"
    printf 'PLAN: tool claude steps: %s\n' "$cl_steps"
    printf 'PLAN: tool pi steps: %s\n' "$pi_steps"
}

# ── Shared helpers ────────────────────────────────────────────────────────────

# Ask a yes/no question. Args: <question> [default:y|n]
# Non-interactive stdin falls back to the default so scripted runs keep working.
prompt_yes_no() {
    local question="$1" default="${2:-y}" hint answer
    [ "$default" = "y" ] && hint="[Y/n]" || hint="[y/N]"
    if [ "$BOOTSTRAP_PLAN" = "1" ] || [ ! -t 0 ]; then
        echo "  $question $hint — non-interactive, using default"
        [ "$default" = "y" ] && return 0 || return 1
    fi
    read -r -p "  $question $hint " answer
    answer="${answer:-$default}"
    case "$answer" in
        [yY]|[yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

# Clone a repo if the destination is absent, otherwise pull.
# Extra args after <dest> are forwarded to git clone (e.g. --depth 1).
git_clone_or_pull() {
    local label="$1" url="$2" dest="$3"
    shift 3
    if [ ! -d "$dest" ]; then
        echo "  Installing $label..."
        git clone "$@" "$url" "$dest"
    else
        echo "  Updating $label..."
        git -C "$dest" pull --ff-only 2>/dev/null || echo "  $label pull skipped"
    fi
}

# Fetch the latest release tag for a GitHub repo, falling back to <fallback>.
gh_latest_tag() {
    local repo="$1" fallback="$2"
    local tag
    if ! tag=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" \
        | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/'); then
        echo "  WARNING: could not fetch latest tag for $repo — falling back to $fallback" >&2
    fi
    [ -n "$tag" ] && echo "$tag" || echo "$fallback"
}

_install_nvim() {
    local version="$1"
    echo "  Installing NeoVim $version..."
    (
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        cd "$tmp"
        curl -fLO "https://github.com/neovim/neovim/releases/download/${version}/nvim-linux-x86_64.appimage"
        chmod u+x nvim-linux-x86_64.appimage
        ./nvim-linux-x86_64.appimage --appimage-extract
        sudo rm -rf /opt/nvim
        sudo mv squashfs-root /opt/nvim
        sudo ln -sf /opt/nvim/AppRun /usr/local/bin/nvim
    )
}

_install_eza() {
    local version="$1" arch="$2"
    (
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        cd "$tmp"
        if curl -fLO "https://github.com/eza-community/eza/releases/download/${version}/eza_${arch}.tar.gz"; then
            tar -xzf "eza_${arch}.tar.gz"
            sudo mv eza /usr/local/bin/
            echo "  eza $version installed"
        else
            echo "  eza download failed — skipping"
        fi
    )
}

# Checksum of the carried tmux patches; part of the build stamp so that a
# patch change triggers a rebuild even when the tmux version is unchanged.
_tmux_patch_sum() {
    local sum
    if ! sum=$(cat "$DOTFILES_DIR"/bootstrap/patches/tmux-*.patch 2>/dev/null | md5sum | awk '{print $1}'); then
        echo "  No tmux patches found in $DOTFILES_DIR/bootstrap/patches" >&2
        return 1
    fi
    echo "$sum"
}

_install_tmux() {
    local version="$1" p
    echo "  Building tmux $version from source..."
    local -a tmux_patches=()
    for p in "$DOTFILES_DIR"/bootstrap/patches/tmux-*.patch; do
        if [ -e "$p" ]; then tmux_patches+=("$p"); fi
    done
    if [ ${#tmux_patches[@]} -eq 0 ]; then
        echo "  No tmux patches found in $DOTFILES_DIR/bootstrap/patches — refusing to build unpatched" >&2
        return 1
    fi
    (
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        cd "$tmp"
        curl -fLO "https://github.com/tmux/tmux/releases/download/${version}/tmux-${version}.tar.gz"
        tar -xzf "tmux-${version}.tar.gz"
        cd "tmux-${version}"
        for p in "${tmux_patches[@]}"; do
            echo "  Applying $(basename "$p")..."
            patch -p1 < "$p"
        done
        ./configure
        make -j"$(nproc)"
        sudo make install
    )
    mkdir -p "$HOME/.local/state/dotfiles"
    echo "$version $(_tmux_patch_sum)" > "$HOME/.local/state/dotfiles/tmux-build-stamp"
}

# ──────────────────────────────────────────────────────────────────────────────
# Steps
# ──────────────────────────────────────────────────────────────────────────────

step_stow() {
    if ! command -v stow &>/dev/null; then
        echo "  Installing stow..."
        sudo apt-get update -q
        sudo apt-get install -y stow
    fi

    echo "  Stowing dotfiles packages..."
    make -C "$DOTFILES_DIR" clean-stow-base
    make -C "$DOTFILES_DIR" stow-base
}

# The AI stow runs per tool, not once for the phase, so a solo
# install-<tool> run is self-sufficient: each tool's step sequence starts
# with its own wrapper around the declared stow-ai set, forcing the
# opencode package when opencode is the tool.
step_stow_opencode() {
    make -C "$DOTFILES_DIR" stow-ai FORCE_OPENCODE=1
}

step_stow_claude() {
    make -C "$DOTFILES_DIR" stow-ai
}

step_stow_pi() {
    make -C "$DOTFILES_DIR" stow-ai
}

step_system_packages() {
    sudo apt-get update -q
    # util-linux provides flock, used by the tasks board tool's dashboard lock.
    # libevent-dev/libncurses-dev/bison/pkg-config are tmux build deps: tmux is
    # built from source in step_tmux rather than installed from apt.
    sudo apt-get install -y \
        git curl wget zip unzip tree stow patch \
        zsh \
        gcc make python3 python3-venv python3-dev python3-pip default-jdk \
        ripgrep fd-find bat util-linux \
        libevent-dev libncurses-dev bison pkg-config

    # Debian/Ubuntu ship bat as batcat
    if command -v batcat &>/dev/null && ! command -v bat &>/dev/null; then
        sudo ln -sf "$(command -v batcat)" /usr/local/bin/bat
        echo "  Created bat -> batcat symlink"
    fi
}

step_nvim_python() {
    local venv="$HOME/.local/share/nvim/venv"
    if [ ! -d "$venv" ]; then
        echo "  Creating NeoVim Python venv..."
        mkdir -p "$HOME/.local/share/nvim"
        python3 -m venv "$venv"
    fi
    if "$venv/bin/python" -c "import pip" 2>/dev/null; then
        "$venv/bin/pip" install --quiet --upgrade pip pynvim
    else
        echo "  pip unavailable in venv — skipping pynvim (recreate venv manually if needed)"
    fi
}

step_zsh() {
    if [ ! -d "$HOME/.oh-my-zsh" ]; then
        echo "  Installing oh-my-zsh..."
        sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    else
        echo "  Updating oh-my-zsh..."
        git -C "$HOME/.oh-my-zsh" pull --ff-only 2>/dev/null || echo "  oh-my-zsh pull skipped (local changes)"
    fi

    local zsh_custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
    for plugin in zsh-syntax-highlighting zsh-completions zsh-autosuggestions; do
        git_clone_or_pull "$plugin" "https://github.com/zsh-users/$plugin.git" "$zsh_custom/plugins/$plugin"
    done

    # oh-my-zsh --unattended replaces ~/.zshrc with a real file; delegate
    # removal to the base-only cleanup before restowing.
    make -C "$DOTFILES_DIR" clean-stow-base-shell
    make -C "$DOTFILES_DIR" restow-base-shell

    # SKIP_CHSH=1 (set by the Docker build) opts out: chsh does not work
    # inside a container.
    if [ "${SKIP_CHSH:-0}" != "1" ]; then
        local zsh_bin login_shell
        zsh_bin="$(command -v zsh)"
        # The readback below arbitrates the outcome, so the attempt is
        # allowed to fail without failing the step: a re-run from a
        # pre-re-login session can hit the chsh password prompt while
        # the passwd entry already holds zsh, and that is already the
        # desired end state.
        if [ "${SHELL:-}" != "$zsh_bin" ]; then
            echo "  Setting zsh as default shell..."
            chsh -s "$zsh_bin" || echo "  chsh attempt failed; confirming the passwd entry instead"
        fi
        # Effect confirmation: judge the passwd entry, not the attempt,
        # and print the guidance the fresh-machine run was missing.
        login_shell="$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f7 || true)"
        if [ "$login_shell" = "$zsh_bin" ]; then
            echo "  Confirmed: the login shell is $login_shell"
            echo "  For the new shell to take effect: log out and back in, and restart any running tmux server (tmux kill-server); a server captures its starting session's shell once."
        else
            echo "  ERROR: the login shell is ${login_shell:-unset}, expected $zsh_bin" >&2
            echo "  Fix manually: chsh -s \"$zsh_bin\"  (chsh prompts for your login password)" >&2
            return 1
        fi
    fi
}

step_fzf() {
    git_clone_or_pull "fzf" "https://github.com/junegunn/fzf.git" "$HOME/.fzf" --depth 1
    if ! command -v fzf &>/dev/null; then
        # The installer exits once it has its answers, so `yes` dies by
        # SIGPIPE (141) on success; keep pipefail from reporting that as
        # an installer failure.
        local status=0
        yes | "$HOME/.fzf/install" --no-update-rc || status=$?
        [ "$status" -eq 141 ] && status=0
        return "$status"
    fi
}

step_tmux() {
    # Built from source for two reasons:
    #   1. Ubuntu ships tmux 3.6, which leaks fragmented OSC color replies
    #      into panes as literal keystrokes over slow links (SSH). Fixed
    #      upstream in 3.7 (tmux/tmux#4749).
    #   2. bootstrap/patches/ carries fixes not yet upstream (duplicate DA
    #      replies from ConPTY/Windows Terminal leaking into panes), so the
    #      source build stays even once the distro package reaches 3.7+.
    local latest current="" stamp="" want
    latest=$(gh_latest_tag "tmux/tmux" "3.7b")
    command -v tmux &>/dev/null && current=$(tmux -V 2>/dev/null | awk '{print $2}' || true)
    want="$latest $(_tmux_patch_sum)"
    [ -f "$HOME/.local/state/dotfiles/tmux-build-stamp" ] \
        && stamp=$(cat "$HOME/.local/state/dotfiles/tmux-build-stamp")

    if [ "$current" = "$latest" ] && [ "$stamp" = "$want" ]; then
        echo "  tmux $current is up to date (patches applied)"
    else
        [ -n "$current" ] && echo "  Upgrading tmux $current → $latest..." \
                          || echo "  Installing tmux $latest..."
        _install_tmux "$latest"
    fi

    local tpm="$HOME/.tmux/plugins/tpm"
    mkdir -p "$HOME/.tmux/plugins"
    git_clone_or_pull "TPM" "https://github.com/tmux-plugins/tpm" "$tpm"

    if command -v tmux &>/dev/null; then
        echo "  Installing tmux plugins..."
        "$tpm/bin/install_plugins" || true
    fi
}

step_nvm() {
    local latest current=""
    latest=$(gh_latest_tag "nvm-sh/nvm" "v0.40.3")
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
    command -v nvm &>/dev/null && current="v$(nvm --version 2>/dev/null || true)"

    if [ "$current" = "$latest" ]; then
        echo "  NVM ${current#v} is up to date"
    else
        [ -n "$current" ] && echo "  Upgrading NVM ${current#v} → ${latest#v}..." \
                          || echo "  Installing NVM ${latest#v}..."
        _run_floating_installer "https://raw.githubusercontent.com/nvm-sh/nvm/${latest}/install.sh"
        \. "$NVM_DIR/nvm.sh"
    fi
    echo "  Installing Node.js LTS..."
    nvm install --lts
    nvm install-latest-npm
    npm install -g neovim tree-sitter-cli@latest --allow-scripts=tree-sitter-cli
}

step_neovim() {
    local latest current=""
    latest=$(gh_latest_tag "neovim/neovim" "v0.10.2")
    command -v nvim &>/dev/null \
        && current=$(nvim --version 2>/dev/null | sed -nE 's/NVIM (v[0-9]+\.[0-9]+\.[0-9]+).*/\1/p' || true)

    if [ "$current" = "$latest" ]; then
        echo "  NeoVim $current is up to date"
    else
        [ -n "$current" ] && echo "  Upgrading NeoVim $current → $latest..." \
                          || echo "  Installing NeoVim $latest..."
        _install_nvim "$latest"
    fi

    mkdir -p "$HOME/.config"
    git_clone_or_pull "NeoVim config" "https://github.com/ThoDHa/nvim.git" "$HOME/.config/nvim"
}

step_eza() {
    local latest arch
    latest=$(gh_latest_tag "eza-community/eza" "v0.20.8")

    case "$(uname -m)" in
        x86_64)  arch="x86_64-unknown-linux-gnu" ;;
        aarch64) arch="aarch64-unknown-linux-gnu" ;;
        armv7l)  arch="arm-unknown-linux-gnueabihf" ;;
        *)
            echo "  Unsupported arch for eza — skipping"
            return 0
            ;;
    esac

    if ! command -v eza &>/dev/null; then
        _install_eza "$latest" "$arch"
    else
        local current
        current=$(eza --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 | sed 's/^/v/' || true)
        if [ "$current" = "$latest" ]; then
            echo "  eza $current is up to date"
        else
            echo "  Upgrading eza $current → $latest..."
            _install_eza "$latest" "$arch"
        fi
    fi
}

# Fetch <url> to a temp file and execute it. The floating installers always
# install the latest release; the temp file keeps nothing piped straight from
# the network into a shell. Args after <url> are forwarded to the installer
# script.
_run_floating_installer() {
    local url="$1"
    shift
    (
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        cd "$tmp"
        curl -fsSL "$url" -o install.sh
        bash install.sh "$@"
    )
}

# Print opencode v2's latest version from its update feed; empty on any
# fetch or parse failure so callers can degrade gracefully.
_opencode_latest_version() {
    curl -fsSL https://opencode.ai/update/api/latest/cli/npm 2>/dev/null \
        | sed -n 's/.*"version":"\([^"]*\)".*/\1/p' || true
}

# Print the installed opencode version as bare X.Y.Z. v1 prints "1.18.35";
# v2 prints "opencode v2.0.31": keep the last whitespace field, then drop
# the v prefix. Prints empty when the binary is missing or fails. Checks
# the binary at <bin-path> when given, opencode on PATH otherwise.
_opencode_installed_version() {
    local version
    version=$("${1:-opencode}" --version 2>/dev/null | head -1 || true)
    version="${version##* }"
    version="${version#v}"
    printf '%s\n' "$version"
}

# Run the opencode v2 installer. It replaces ~/.opencode/bin/opencode in
# place, so the same invocation serves install, migration, and upgrade.
# --no-modify-path is mandatory: ~/.zshrc is a stow symlink into this repo,
# and without the flag the installer appends a PATH export through it into
# the managed file. shell/.zshrc already puts ~/.opencode/bin on PATH, which
# is where v2 installs. Afterwards re-read the installed version once and
# warn (non-fatal) when it differs from the update feed: the installer
# channel can serve an older build than the feed advertises. The version
# check resolves the known install dir when PATH lags behind a first
# bootstrap, so a fresh install does not warn just because PATH is stale.
_install_opencode_v2() {
    local expected installed installed_bin
    expected=$(_opencode_latest_version)
    _run_floating_installer "https://opencode.ai/v2/install" --no-modify-path
    installed_bin=$(command -v opencode 2>/dev/null || true)
    [ -n "$installed_bin" ] || installed_bin="${HOME}/.opencode/bin/opencode"
    installed=$(_opencode_installed_version "$installed_bin")
    if [ -n "$expected" ] && [ "$installed" != "$expected" ]; then
        echo "  Warning: opencode v2 installer produced ${installed:-unknown}, expected $expected"
    fi
}

# Reconcile the stow deployment after the opencode v2 installer. v2's
# one-time config migration rename-replaces the stow-owned links under
# ~/.config/opencode (opencode.json, cli.json, plus the rules/ and
# agents/ links; the migration also turns the old tui.json link into
# the real cli.json it auto-migrates) with real files, and the Makefile
# stows before the installer runs, so
# a fresh machine's first v2 invocation can be this bootstrap's own
# installer and silently break the deployment. Call after every
# installer invocation; the up-to-date path never calls it. On a host
# this warns non-fatally and leaves the repair to the user: 'make
# readopt' re-adopts the file and restores the symlink; 'make clean-stow
# stow' is the explicit alternative (plain re-stow conflicts while a
# real file occupies the target). Inside the container build
# (SKIP_CHSH=1) there is no user to ask and the repo copy is canonical,
# so the same repair runs directly; the host warning path never fails
# the step, while a failed container repair fails the step there, at
# the cause, rather than later at step_claude_stow with the migration
# damage as the only symptom.
_reconcile_opencode_stow() {
    if [ ! -L "$HOME/.config/opencode/opencode.json" ] \
        || [ ! -L "$HOME/.config/opencode/cli.json" ]; then
        if [ "${SKIP_CHSH:-0}" = "1" ]; then
            echo "  Repairing container stow shadowed by the opencode v2 migration (AI-scoped clean + stow)..."
            make -C "$DOTFILES_DIR" clean-stow-opencode stow-ai FORCE_OPENCODE=1
        else
            echo "  Warning: a stow symlink under ~/.config/opencode is missing (opencode.json, cli.json; the opencode v2 migration replaces them) — run 'make readopt' or 'make clean-stow stow' in $DOTFILES_DIR to repair"
        fi
    fi
}

step_opencode() {
    if ! command -v opencode &>/dev/null; then
        echo "  Installing opencode v2..."
        _install_opencode_v2
        _reconcile_opencode_stow
        return
    fi
    local current latest major
    current=$(_opencode_installed_version)
    major="${current%%.*}"
    if [ "$major" = "1" ]; then
        echo "  Migrating opencode v1 $current → opencode v2..."
        _install_opencode_v2
        _reconcile_opencode_stow
        # Clean up an npm-installed v1 alongside the binary migration; a
        # missing npm or a missing package is not an error.
        if command -v npm &>/dev/null && npm ls -g opencode-ai &>/dev/null; then
            echo "  Removing npm opencode-ai (v1)..."
            npm rm -g opencode-ai
        fi
        return
    fi
    latest=$(_opencode_latest_version)
    if [ -z "$latest" ]; then
        echo "  Could not fetch opencode v2 version — skipping update"
    elif [ -z "$current" ]; then
        echo "  opencode version unknown, reinstalling"
        _install_opencode_v2
        _reconcile_opencode_stow
    elif [ "$current" = "$latest" ]; then
        echo "  opencode $current is up to date"
    else
        echo "  Upgrading opencode $current → $latest (opencode v2)..."
        _install_opencode_v2
        _reconcile_opencode_stow
    fi
}

step_claude() {
    if ! command -v claude &>/dev/null; then
        echo "  Installing claude..."
        _run_floating_installer "https://claude.ai/install.sh"
        return
    fi
    local current latest
    current=$(claude --version 2>/dev/null | awk '{print $1}' || true)
    latest=$(curl -fsSL https://registry.npmjs.org/@anthropic-ai/claude-code/latest 2>/dev/null \
        | grep -o '"version":"[^"]*"' | head -1 | sed -E 's/.*"([^"]+)".*/\1/' || true)
    if [ -z "$latest" ]; then
        echo "  Could not fetch claude version — skipping update"
    elif [ "$current" = "$latest" ]; then
        echo "  claude $current is up to date"
    else
        echo "  Upgrading claude $current → $latest..."
        _run_floating_installer "https://claude.ai/install.sh"
    fi
}

step_claude_stow() {
    if [ -d "$DOTFILES_DIR/claudecode" ]; then
        make -C "$DOTFILES_DIR" stow-claudecode
    else
        echo "  claudecode package not found in dotfiles — skipping"
    fi
}

# Print pi's latest version from its update feed; empty on any fetch or
# parse failure so callers can degrade gracefully.
_pi_latest_version() {
    curl -fsSL https://pi.dev/api/latest-version 2>/dev/null \
        | grep -o '"version":"[^"]*"' | head -1 | sed -E 's/.*"([^"]+)".*/\1/' || true
}

# Print the installed pi version as bare X.Y.Z. Prints empty when the
# binary is missing or fails.
_pi_installed_version() {
    pi --version 2>/dev/null | awk '{print $1}' || true
}

# Install or upgrade the pi coding agent via npm, then deploy its
# git-managed config repo to ~/.pi/agent and point the repo's git at its
# own .githooks (whose pre-commit hook guards secrets).
step_pi() {
    # pi needs a recent Node; warn only — npm still installs, but pi may
    # fail at runtime. The engines floor is >=22.19, so the minor counts
    # when the major is exactly 22. A missing or unparseable node degrades
    # to no warning.
    local node_version node_major node_minor node_below=0
    node_version=$(node --version 2>/dev/null || true)
    node_major="${node_version#v}"
    node_minor="${node_major#*.}"
    node_major="${node_major%%.*}"
    node_minor="${node_minor%%.*}"
    case "$node_major" in
        ''|*[!0-9]*) ;;
        *)
            if [ "$node_major" -lt 22 ]; then
                node_below=1
            elif [ "$node_major" -eq 22 ]; then
                case "$node_minor" in
                    [0-9]*) [ "$node_minor" -lt 19 ] && node_below=1 ;;
                esac
            fi
            [ "$node_below" = "1" ] \
                && echo "  Warning: node $node_version is below pi's floor (>=22.19); pi may not run"
            ;;
    esac

    if ! command -v pi &>/dev/null; then
        echo "  Installing pi..."
        npm install -g --ignore-scripts @earendil-works/pi-coding-agent
    else
        local current latest
        current=$(_pi_installed_version)
        latest=$(_pi_latest_version)
        if [ -z "$latest" ]; then
            echo "  Could not fetch pi version — skipping update"
        elif [ -z "$current" ]; then
            echo "  Could not determine installed pi version — upgrading to $latest"
            npm install -g --ignore-scripts "@earendil-works/pi-coding-agent@$latest"
        elif [ "$current" = "$latest" ]; then
            echo "  pi $current is up to date"
        else
            echo "  Upgrading pi $current → $latest..."
            npm install -g --ignore-scripts "@earendil-works/pi-coding-agent@$latest"
        fi
    fi

    local pi_agent="$HOME/.pi/agent"
    if { [ -e "$pi_agent" ] || [ -L "$pi_agent" ]; } && [ ! -d "$pi_agent" ]; then
        echo "  Warning: $pi_agent exists but is not a directory — not cloning; adopt manually"
        return 0
    fi
    if [ -d "$pi_agent" ] && [ -n "$(ls -A "$pi_agent" 2>/dev/null)" ] \
        && [ ! -e "$pi_agent/.git" ]; then
        echo "  Warning: $pi_agent exists, is not empty, and is not a git repo — contents belong to pi or a manual install; not cloning; adopt manually"
        return 0
    fi
    # git_clone_or_pull pulls once the destination dir exists, so an empty
    # leftover dir is removed here to let the first clone happen. The -L
    # test keeps a symlinked path away from rmdir entirely.
    if [ -d "$pi_agent" ] && [ ! -L "$pi_agent" ] \
        && [ -z "$(ls -A "$pi_agent" 2>/dev/null)" ]; then
        rmdir "$pi_agent"
    fi
    git_clone_or_pull "pi config" "https://github.com/ThoDHa/pi.git" "$pi_agent"
    git -C "$pi_agent" config core.hooksPath .githooks
}

step_sync_pi() {
    if [ -e "$HOME/.pi/agent/.git" ]; then
        make -C "$DOTFILES_DIR" sync-pi-agents sync-agents-md
    fi
}

# Print the declared step functions for one AI tool, resolved from the
# Makefile through the bridge. Args: <tool name>
tool_steps() {
    case "$1" in
        opencode) make_decl TOOL_OPENCODE_STEPS ;;
        claude)   make_decl TOOL_CLAUDE_STEPS ;;
        pi)       make_decl TOOL_PI_STEPS ;;
        *) echo "Unknown AI tool: $1 (valid: $AI_TOOLS)" >&2; return 1 ;;
    esac
}

# Run one AI tool's full install sequence: its declared step functions in
# declaration order, each through run_step so plan mode and failure
# tracking stay uniform. A declaration-read failure (make_decl failed, or
# the Makefile resolves to no steps) is a repo-state error: the tool
# fails immediately instead of surfacing later as selected-but-not-installed
# in the verification step. Args: <tool name>
run_tool_steps() {
    local tool="$1" fn steps
    steps=$(tool_steps "$tool") \
        || { echo "ERROR: declaration read for $tool failed (repo-state error, not an install failure); fix the Makefile declarations and re-run" >&2; return 1; }
    [ -n "$steps" ] \
        || { echo "ERROR: declaration read for $tool returned no steps (repo-state error, not an install failure); fix the Makefile declarations and re-run" >&2; return 1; }
    for fn in $steps; do
        run_step "$fn" "$fn"
    done
}

# Clone the context-manager plugin directly into the opencode config dir,
# where cli.json's plugins entry references the TUI plugin file (the step's
# own existence check below verifies the clone landed it). Floating on
# latest for now; pin to a sha once the plugin API stabilizes. HTTPS (not
# SSH) so fresh machines without keys can clone.
step_context_manager() {
    git_clone_or_pull "opencode-context-manager" \
        "https://github.com/ThoDHa/opencode-context-manager.git" \
        "$HOME/.config/opencode/opencode-context-manager"
}

step_docker() {
    . /etc/os-release

    sudo apt-get install -y ca-certificates curl gnupg
    sudo install -m 0755 -d /etc/apt/keyrings

    if [ ! -f /etc/apt/keyrings/docker.gpg ]; then
        curl -fsSL "https://download.docker.com/linux/$ID/gpg" \
            | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
        sudo chmod a+r /etc/apt/keyrings/docker.gpg
    fi

    if [ ! -f /etc/apt/sources.list.d/docker.list ]; then
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/$ID $VERSION_CODENAME stable" \
            | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    fi

    sudo apt-get update -q
    sudo apt-get install -y \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin

    # USER is not exported in non-interactive contexts (Docker builds), so
    # resolve the invoking user from the process instead of the environment.
    local user="${USER:-$(id -un)}"

    if ! id -nG "$user" | grep -qw docker; then
        sudo usermod -aG docker "$user"
        echo "  Added $user to docker group (run 'newgrp docker' or log out/in)"
    else
        echo "  $user already in docker group"
    fi

    sudo systemctl enable --now docker 2>/dev/null \
        || sudo service docker start 2>/dev/null \
        || echo "  Could not auto-start docker — start manually if needed"
}

step_verify() {
    local tools=(git zsh tmux nvim node fzf rg fdfind bat eza stow tree docker)
    local optional_tools=()
    [ "$WANT_OPENCODE" = "1" ] && optional_tools+=(opencode)
    [ "$WANT_CLAUDE"   = "1" ] && optional_tools+=(claude)
    local missing=()

    echo "  Tools:"
    if [ "$BOOTSTRAP_MODE" = base ]; then
        for tool in "${tools[@]}"; do
            if command -v "$tool" &>/dev/null; then
                echo "    ✓ $tool"
            else
                echo "    ✗ $tool — NOT FOUND"
                missing+=("$tool")
            fi
        done
    fi
    for tool in "${optional_tools[@]}"; do
        if command -v "$tool" &>/dev/null; then
            echo "    ✓ $tool"
        else
            echo "    ✗ $tool — selected but not installed"
            missing+=("$tool")
        fi
    done

    echo "  Configs:"
    _check_dir()  { [ -d "$1" ] && echo "    ✓ $2" || { echo "    ✗ $2 — NOT FOUND";     missing+=("$2"); }; }
    _check_link() { [ -L "$1" ] && echo "    ✓ $2" || { echo "    ✗ $2 — NOT A SYMLINK"; missing+=("$2"); }; }
    _check_file() { [ -f "$1" ] && echo "    ✓ $2" || { echo "    ✗ $2 — NOT FOUND";     missing+=("$2"); }; }

    if [ "$BOOTSTRAP_MODE" = base ]; then
        _check_dir  "$HOME/.config/nvim"           "nvim config"
        _check_dir  "$HOME/.oh-my-zsh"             "oh-my-zsh"
        _check_dir  "$HOME/.tmux/plugins/tpm"      "TPM"
        _check_dir  "$HOME/.local/share/nvim/venv" "nvim python venv"
        _check_link "$HOME/.zshrc"                 ".zshrc symlink"
        _check_link "$HOME/.tmux.conf" ".tmux.conf symlink"
        _check_link "$HOME/.config/isort/config.toml" "isort config symlink"
        # Negative gate, conditional on the AI markers: a machine that
        # never opted into the AI phase must show a verifiably AI-free
        # base end state, so a fresh make bootstrap is provably AI-free.
        # A machine that later added AI skips this block and does not
        # false-fail on base re-runs.
        #
        # The helper names ride the Makefile's AI_HELPERS derivation
        # through the bridge; a failed or empty read is a repo-state
        # error and fails the step instead of silently reporting the
        # markers absent.
        local ai_helpers p h
        ai_helpers=$(make_decl AI_HELPERS) \
            || { echo "  ERROR: AI_HELPERS declaration read failed (repo-state error, not an install failure); fix the Makefile and re-run" >&2; return 1; }
        [ -n "$ai_helpers" ] \
            || { echo "  ERROR: AI_HELPERS resolved empty; the agents package has no helpers (repo-state error)" >&2; return 1; }
        if ! ai_markers_present "$ai_helpers"; then
            echo "  AI-free base end state:"
            for p in "$HOME/.agents" "$HOME/.config/opencode" "$HOME/.claude"; do
                if [ -e "$p" ] || [ -L "$p" ]; then
                    echo "    ✗ AI artifact present: $p"
                    missing+=("$p")
                else
                    echo "    ✓ no $p"
                fi
            done
            for h in $ai_helpers; do
                p="$HOME/.local/bin/$h"
                if [ -e "$p" ] || [ -L "$p" ]; then
                    echo "    ✗ AI artifact present: $p"
                    missing+=("$p")
                else
                    echo "    ✓ no $p"
                fi
            done
            for h in $ai_helpers; do
                if command -v "$h" >/dev/null 2>&1; then
                    echo "    ✗ AI helper on PATH: $h"
                    missing+=("$h")
                fi
            done
        fi
    fi
    if [ "$WANT_OPENCODE" = "1" ]; then
        _check_file "$HOME/.config/opencode/opencode-context-manager/plugin/context-manager.tui.tsx" "context-manager TUI plugin"
    fi
    # pi checks run only when selected and the deployed clone is present:
    # a failed clone is already reported through FAILED_STEPS, and an
    # adopted non-repo dir is not the managed clone.
    if [ "$WANT_PI" = "1" ] && [ -e "$HOME/.pi/agent/.git" ]; then
        if command -v pi &>/dev/null || compgen -G "$HOME/.nvm/versions/node/*/bin/pi" &>/dev/null; then
            echo "    ✓ pi binary"
        else
            echo "    ✗ pi binary — NOT FOUND"
            missing+=("pi binary")
        fi
        if [ "$(git -C "$HOME/.pi/agent" config --get remote.origin.url 2>/dev/null)" = "https://github.com/ThoDHa/pi.git" ]; then
            echo "    ✓ pi config origin (ThoDHa/pi)"
        else
            echo "    ✗ pi config origin — NOT ThoDHa/pi"
            missing+=("pi config origin")
        fi
        if git -C "$HOME/.pi/agent" ls-files --error-unmatch settings.json &>/dev/null; then
            echo "    ✓ pi settings.json tracked"
        else
            echo "    ✗ pi settings.json — NOT TRACKED"
            missing+=("pi settings.json")
        fi
    fi

    if [ ${#missing[@]} -gt 0 ]; then
        print_error "Missing: ${missing[*]}"
        return 1
    fi
}

# ──────────────────────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────────────────────

echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║               Dev Environment Setup & Update                  ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""

if [ "$BOOTSTRAP_MODE" = base ]; then
    if [ "$BOOTSTRAP_PLAN" = "1" ]; then print_plan_surfaces; fi
    run_step "Stow dotfiles"          step_stow
    run_step "System packages"        step_system_packages
    run_step "NeoVim Python provider" step_nvim_python
    run_step "Zsh + oh-my-zsh"       step_zsh
    run_step "fzf"                    step_fzf
    run_step "Tmux + TPM"            step_tmux
    run_step "NVM + Node.js"         step_nvm

    # Reload NVM in this shell so verification and later steps can use node/npm
    source_nvm

    run_step "NeoVim"                 step_neovim
    run_step "eza"                    step_eza
    run_step "Docker" step_docker
else
    # Every AI install entry point requires base evidence (the stamp or
    # the manual-stow fallback); real runs refuse here, before any
    # prompting or step. Plan mode previews the gate instead of running it.
    if [ "$BOOTSTRAP_PLAN" = "0" ]; then
        require_base_deployed || exit 1
    else
        if [ -f "$BASE_STAMP" ]; then
            echo "PLAN: base gate: pass (stamp)"
        elif base_deployed; then
            echo "PLAN: base gate: pass (manual-stow fallback)"
        else
            echo "PLAN: base gate: would refuse (no stamp, no fallback)"
        fi
    fi
    if [ "$BOOTSTRAP_PLAN" = "1" ]; then print_plan_surfaces; fi
    if [ -n "$BOOTSTRAP_TOOL" ]; then
        case "$BOOTSTRAP_TOOL" in
            opencode) WANT_OPENCODE=1 ;;
            claude)   WANT_CLAUDE=1 ;;
            pi)       WANT_PI=1 ;;
            *) echo "Unknown tool: $BOOTSTRAP_TOOL (valid: $AI_TOOLS)" >&2; exit 2 ;;
        esac
        echo "  Per-tool install: $BOOTSTRAP_TOOL"
    elif [ -n "$BOOTSTRAP_TOOLS" ]; then
        echo "  Tools selection: $BOOTSTRAP_TOOLS (explicit, no prompts)"
    else
        # Interactive selection. The non-interactive default is no at all
        # three prompts, so a piped run without --tools selects nothing
        # (fail-safe); scripted runs pass --tools instead.
        print_step "Optional tools"
        if command -v opencode &>/dev/null; then q="Update OpenCode?"; else q="Install OpenCode?"; fi
        if prompt_yes_no "$q" n; then WANT_OPENCODE=1; else WANT_OPENCODE=0; fi
        if command -v claude &>/dev/null; then q="Update Claude Code?"; else q="Install Claude Code?"; fi
        if prompt_yes_no "$q" n; then WANT_CLAUDE=1; else WANT_CLAUDE=0; fi
        # pi is host-only: SKIP_CHSH=1 (the container-build marker, see step_zsh)
        # forces it off instead of prompting.
        if [ "${SKIP_CHSH:-0}" = "1" ]; then
            WANT_PI=0
        else
            if command -v pi &>/dev/null; then q="Update pi?"; else q="Install pi?"; fi
            if prompt_yes_no "$q" n; then WANT_PI=1; else WANT_PI=0; fi
        fi
    fi
    echo ""
    echo "  OpenCode:    $([ "$WANT_OPENCODE" = "1" ] && echo yes || echo no)"
    echo "  Claude Code: $([ "$WANT_CLAUDE" = "1" ] && echo yes || echo no)"
    echo "  pi:          $([ "$WANT_PI" = "1" ] && echo yes || echo no)"
    echo ""

    if [ "$BOOTSTRAP_PLAN" = "0" ]; then
        for tool in git curl make stow; do
            command -v "$tool" >/dev/null || { echo "Missing $tool; run make bootstrap first." >&2; exit 1; }
        done
        if [ "$WANT_PI" = "1" ]; then
            command -v npm >/dev/null || { echo "Missing npm; run make bootstrap first." >&2; exit 1; }
        fi
    fi
    if [ "$WANT_OPENCODE" = "1" ]; then run_tool_steps opencode; else echo "  Skipping OpenCode (not selected)"; fi
    if [ "$WANT_CLAUDE"   = "1" ]; then run_tool_steps claude;    else echo "  Skipping Claude Code (not selected)"; fi
    if [ "$WANT_PI"       = "1" ]; then run_tool_steps pi;        else echo "  Skipping pi (not selected)"; fi
fi
run_step "Verification"           step_verify

echo ""
if [ ${#FAILED_STEPS[@]} -eq 0 ]; then
    if [ "$BOOTSTRAP_MODE" = base ] && [ "$BOOTSTRAP_PLAN" = "0" ]; then
        mkdir -p "$HOME/.local/state/dotfiles"
        printf '%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" > "$BASE_STAMP"
        echo "Base phase evidence written: $BASE_STAMP"
        echo ""
    fi
    echo -e "${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║                    Setup Complete! 🎉                         ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
else
    echo -e "${RED}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${RED}║            Setup completed with failures                       ║${NC}"
    echo -e "${RED}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${RED}Failed steps:${NC}"
    for s in "${FAILED_STEPS[@]}"; do
        echo "  • $s"
    done
    echo ""
    echo "Fix the issues above and re-run to retry."
fi

echo ""
echo "Next steps:"
echo "  Restart your shell: exec zsh"
if [ "$BOOTSTRAP_MODE" = base ]; then
    echo "  Open tmux and press prefix + I to install plugins"
    echo "  Open nvim to install its plugins"
    echo "  Activate docker (if new): newgrp docker (or log out and back in)"
    echo "  Optional agent setup: make bootstrap-ai"
elif [ "$WANT_PI" = "1" ]; then
    echo "  Start pi: pi (config in ~/.pi/agent)"
fi
echo ""

[ ${#FAILED_STEPS[@]} -eq 0 ]
