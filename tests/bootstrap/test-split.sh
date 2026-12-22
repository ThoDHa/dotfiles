#!/usr/bin/env bash
# Hermetic bootstrap checks: no package installs, no network, no stow.
# The base-phase pins live here: the plan shape, the Makefile declaration
# bridge, the structural AI-free boundary of the base packages, the
# deployment walks' contracts, and the read-only status surface. The AI
# phase moved to the agent-tools repository with its own pins.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
bash -n bootstrap/setup.sh

# Read a bootstrap phase declaration from the Makefile through the print
# bridge: the same channel setup.sh's plan preview consumes.
bridge() { make -s --no-print-directory "print-$1"; }

base="$(bash bootstrap/setup.sh --plan </dev/null)"

for step in "Stow dotfiles" "System packages" "NeoVim Python provider" "Zsh + oh-my-zsh" "fzf" "Tmux + TPM" "NVM + Node.js" "NeoVim" "eza" "Docker" "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$base"
done
# The negative AI-surface scan: the base plan names no AI step, no AI
# stow, and no per-tool flow, so the reduced base phase cannot grow AI
# surfaces back without this pin failing.
if grep -Eq '^PLAN: (step_|tool |ai stow|base gate|AI dotfiles|OpenCode|Context manager plugin|Claude Code|pi )' <<<"$base"; then
    echo "Base plan contains AI surfaces" >&2; exit 1
fi

# Declaration bridge: the plan's surface preview must match the Makefile
# declaration exactly, so behavior and tests move together on a change.
base_pkgs="$(bridge BASE_PACKAGES)"
grep -Fxq "PLAN: base stow packages: $base_pkgs" <<<"$base"

make -n bootstrap | grep -Fxq './bootstrap/setup.sh'

# stow-base deploys exactly the declared base set, whole packages, with
# no filtering and no AI configuration path.
base_stow="$(make -n stow-base clean-stow-base)"
for pkg in $base_pkgs; do
    grep -qw "$pkg" <<<"$base_stow"
done
if grep -Eq -- '--ignore' <<<"$base_stow"; then
    echo "Base stow filters entries; the base boundary must stay structural (whole packages)" >&2; exit 1
fi
if grep -Eq '\.agents|\.claude|\.config/opencode' <<<"$base_stow"; then
    echo "Base stow touches AI configurations" >&2; exit 1
fi

# clean-stow-base removes exactly the base packages' deployed paths and
# never an AI path.
base_clean="$(make -n clean-stow-base)"
for path in .zshrc .tmux.conf .local/bin/tmux-sessionizer .local/bin/tmux-windowizer .config/isort/config.toml; do
    grep -Fq -- "$path" <<<"$base_clean"
done
if grep -Eq -- '--ignore' <<<"$base_clean"; then
    echo "clean-stow-base carries a filter" >&2; exit 1
fi

# status target: a read-only live-state report. make -n must reveal no
# write commands, and the shapes pin against fixture HOMEs: a bare
# fixture reads base-only and incomplete, the stamped fixture reads the
# stamp.
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture" "$fixture_stamped"; tmux -L "split-test-proof-$$" kill-server >/dev/null 2>&1 || true' EXIT
fixture_stamped="$fixture-stamped"
mkdir -p "$fixture_stamped/.local/state/dotfiles"
: > "$fixture_stamped/.local/state/dotfiles/bootstrap-base-done"
status_dry="$(make -n status)"
# The dry-run carries the walk's fail-mode prose next to the command
# text, so the read-only scans strip double-quoted string literals
# before matching: a write command inside an echo string is not a
# write command, and message wording stays free to reword.
status_dry_stripped="$(sed 's/"[^"]*"//g' <<<"$status_dry")"
if grep -Eq '(^|[;&|[:space:]])(rm|mv|cp|touch|mkdir|stow|chsh|chmod|chown|apt-get|npm|tee|sudo)([[:space:]]|$)' <<<"$status_dry_stripped"; then
    echo "make status carries a write command; it must stay read-only" >&2; exit 1
fi
if grep -Fq '> ' <<<"$status_dry_stripped"; then
    echo "make status redirects output; it must stay read-only" >&2; exit 1
fi
status_bare="$(make -s --no-print-directory status HOME="$fixture")"
grep -q 'stamp: absent' <<<"$status_bare"
grep -q 'manual-stow fallback: absent' <<<"$status_bare"
grep -q 'base-only machine' <<<"$status_bare"
grep -q 'completeness: incomplete' <<<"$status_bare"
status_stamped="$(make -s --no-print-directory status HOME="$fixture_stamped")"
grep -q 'stamp: present' <<<"$status_stamped"

# Walk parity: the status walk and the test-links completeness check run
# one shared core, so a malformed .stow-local-ignore line must fail both
# targets identically. decoy-bad carries an unmatched parenthesis plus two
# deployable files, passed by absolute path through command-line overrides.
# The decoys pin STOW_TARGET rather than HOME: STOW_TARGET is := $(HOME),
# so the deployment target is still the empty fixture.
decoy_bad="$fixture/decoy-bad"
decoy_home="$fixture/decoy-home"
mkdir -p "$decoy_bad" "$decoy_home"
printf '(\n' > "$decoy_bad/.stow-local-ignore"
: > "$decoy_bad/file-a"
: > "$decoy_bad/file-b"
decoy_bad_status_rc=0
decoy_bad_status="$(make -s --no-print-directory status HOME="$decoy_home" \
    STOW_PACKAGES_ALL="$decoy_bad" STOW_PACKAGES="$decoy_bad" \
    2>/dev/null)" || decoy_bad_status_rc=$?
[ "$decoy_bad_status_rc" != 0 ] \
    || { echo "status false-greens on an invalid package ignore regex" >&2; exit 1; }
grep -Fq 'invalid ignore regex' <<<"$decoy_bad_status"
decoy_bad_tl_rc=0
decoy_bad_tl="$(make -s --no-print-directory \
    test-links STOW_TARGET="$decoy_home" \
    STOW_PACKAGES="$decoy_bad" 2>/dev/null)" || decoy_bad_tl_rc=$?
[ "$decoy_bad_tl_rc" != 0 ] \
    || { echo "test-links passed on an invalid package ignore regex" >&2; exit 1; }
grep -Fq 'invalid ignore regex' <<<"$decoy_bad_tl"

# Fail-versus-report modes: one walk, two contracts. decoy-partial carries
# a valid ignore line, one ignored file, one file deployed into the fixture
# HOME, and one absent file. test-links fails on the first missing path;
# status reports the partial counts and exits 0, because ordinary
# incompleteness is a report, not a failure. The explicit status exit-code
# check closes the gap the command-substitution shape pins leave open.
decoy_partial="$fixture/decoy-partial"
mkdir -p "$decoy_partial"
printf 'ignored-file\n' > "$decoy_partial/.stow-local-ignore"
: > "$decoy_partial/deployed-file"
: > "$decoy_partial/missing-file"
: > "$decoy_partial/ignored-file"
: > "$decoy_home/deployed-file"
decoy_partial_status_rc=0
decoy_partial_status="$(make -s --no-print-directory status HOME="$decoy_home" \
    STOW_PACKAGES_ALL="$decoy_partial" STOW_PACKAGES="$decoy_partial" \
    BASE_PACKAGES="$decoy_partial" \
    2>/dev/null)" || decoy_partial_status_rc=$?
[ "$decoy_partial_status_rc" -eq 0 ] \
    || { echo "status must exit 0 when its report is merely incomplete" >&2; exit 1; }
grep -Fq "$decoy_partial: partial (1/2 resolve, 1 missing)" <<<"$decoy_partial_status"
grep -q 'completeness: incomplete' <<<"$decoy_partial_status"
decoy_partial_tl_rc=0
decoy_partial_tl="$(make -s --no-print-directory \
    test-links STOW_TARGET="$decoy_home" \
    STOW_PACKAGES="$decoy_partial" 2>/dev/null)" || decoy_partial_tl_rc=$?
[ "$decoy_partial_tl_rc" != 0 ] \
    || { echo "test-links missed the missing-from-deployment FAIL on the partial decoy" >&2; exit 1; }
grep -q 'missing from deployment' <<<"$decoy_partial_tl"

# Single-pass walk: the status dry-run carries exactly one find
# invocation per package walk, down from two pre-unification. The
# dry-run prints the loop text once, so the static count is the
# per-package count.
find_count="$(grep -c 'find ' <<<"$status_dry" || true)"
[ "$find_count" -eq 1 ] \
    || { echo "make -n status carries $find_count find invocations in the walk; it must be single-pass" >&2; exit 1; }

# Image wiring: the Dockerfile carries exactly the base stage, no AI
# second stage, and no AI package copies, so the base build pulls in no
# AI tooling.
build_plan="$(make -n build)"
grep -Fq 'docker build -t base_dev:latest --target base --no-cache -f bootstrap/Dockerfile .' <<<"$build_plan"
grep -Fq 'FROM debian:stable AS base' bootstrap/Dockerfile
if [ "$(grep -c '^FROM ' bootstrap/Dockerfile)" != "1" ]; then
    echo "Dockerfile carries more than one build stage; the reduced tree builds the base image only" >&2; exit 1
fi
if grep -Eq '^COPY (agents|opencode|claudecode)/' bootstrap/Dockerfile; then
    echo "Dockerfile copies an AI package into the base image" >&2; exit 1
fi

# check-bootstrap joins the host aggregate.
make -n test > "$fixture/test-plan.txt"; grep -Fq 'bash tests/bootstrap/test-split.sh' "$fixture/test-plan.txt"

# Negative gate: no file shipped by a base package may be AI-known. The
# scan's path classes are the AI deployment surfaces; the scan fails
# loudly if an AI artifact ever re-enters a base package.
ai_known="(^|/)(\.agents|\.claude|\.pi|\.config/opencode)(/|\$)"
for pkg in $base_pkgs; do
    if find "$pkg" \( -type f -o -type l \) 2>/dev/null | grep -Eq "$ai_known"; then
        echo "Base package $pkg contains AI-known paths:" >&2
        find "$pkg" \( -type f -o -type l \) | grep -E "$ai_known" >&2
        exit 1
    fi
done

# Planted AI-path fixture: an AI-surface path inside a base-package
# tree must fail the scan, proving the scan fires on the deployment
# surface classes. The fixture is a scratch copy of a base package, so
# the pin runs under a read-only repo mount too.
fixture_pkg="$fixture/base-pkg/shell"
mkdir -p "$fixture_pkg/.config/opencode"
cp shell/.zshrc "$fixture_pkg/.zshrc"
: > "$fixture_pkg/.config/opencode/junk"
planted_detected=0
if find "$fixture_pkg" \( -type f -o -type l \) 2>/dev/null | grep -Eq "$ai_known"; then planted_detected=1; fi
[ "$planted_detected" = 1 ] \
    || { echo "Planted AI-path fixture escaped the negative scan" >&2; exit 1; }

# ── Fresh-machine pair ──────────────────────────────────────────────────────────
# Hermetic chsh exercise: step_zsh extracted from setup.sh and run
# against a fixture HOME with stubbed make/git/chsh and a faked getent,
# proving the confirm path, the failed-attempt-still-confirms path, the
# mismatch path, and the SKIP_CHSH skip.
zsh_shim="$fixture/bin"
mkdir -p "$zsh_shim" "$fixture/.oh-my-zsh"
cat > "$zsh_shim/zsh" <<'EOF'
#!/bin/sh
echo "$0"
EOF
chmod +x "$zsh_shim/zsh"
cat > "$zsh_shim/getent" <<'EOF'
#!/bin/sh
[ -n "$GETENT_MARKER" ] && : > "$GETENT_MARKER"
printf 'fixture:x:1000:1000::/home/fixture:%s\n' "$FAKE_LOGIN_SHELL"
EOF
chmod +x "$zsh_shim/getent"
step_zsh_src="$(sed -n '/^step_zsh() {/,/^}/p' bootstrap/setup.sh)"
[ -n "$step_zsh_src" ] || { echo "step_zsh extraction failed" >&2; exit 1; }

run_hermetic_zsh() {
    local chsh_rc="$1" fake_shell="$2" skip="${3:-0}" divergent_shell="${4:-}"
    zsh_rc=0
    rm -f "$fixture/chsh-called" "$fixture/getent-called"
    (
        export HOME="$fixture" FAKE_LOGIN_SHELL="$fake_shell" GETENT_MARKER="$fixture/getent-called"
        export PATH="$zsh_shim:$PATH"
        export SKIP_CHSH="$skip"
        export DOTFILES_DIR="$fixture"
        if [ -n "$divergent_shell" ]; then export SHELL="$divergent_shell"; else unset SHELL; fi
        make() { :; }
        git_clone_or_pull() { :; }
        chsh() { : > "$fixture/chsh-called"; return "$chsh_rc"; }
        eval "$step_zsh_src"
        step_zsh
    ) > "$fixture/zsh-out.log" 2>&1 || zsh_rc=$?
}

run_hermetic_zsh 0 "$zsh_shim/zsh"
[ "$zsh_rc" = 0 ] || { echo "chsh confirm path failed (rc $zsh_rc)" >&2; cat "$fixture/zsh-out.log" >&2; exit 1; }
grep -Fq "Confirmed: the login shell is $zsh_shim/zsh" "$fixture/zsh-out.log"
grep -Fq 'log out and back in' "$fixture/zsh-out.log"
grep -Fq 'tmux kill-server' "$fixture/zsh-out.log"
[ -f "$fixture/chsh-called" ] || { echo "chsh attempt never fired on a divergent session" >&2; exit 1; }
[ -f "$fixture/getent-called" ] || { echo "the chsh readback never ran" >&2; exit 1; }

run_hermetic_zsh 1 "$zsh_shim/zsh" 0 /bin/bash
[ "$zsh_rc" = 0 ] || { echo "a failed chsh attempt with the passwd entry already zsh must still confirm (rc $zsh_rc)" >&2; cat "$fixture/zsh-out.log" >&2; exit 1; }
grep -Fq 'chsh attempt failed' "$fixture/zsh-out.log"
grep -Fq 'Confirmed: the login shell is' "$fixture/zsh-out.log"

run_hermetic_zsh 0 /bin/bash
[ "$zsh_rc" != 0 ] || { echo "a passwd mismatch must fail the step" >&2; cat "$fixture/zsh-out.log" >&2; exit 1; }
grep -Fq 'ERROR: the login shell is /bin/bash' "$fixture/zsh-out.log"
grep -Fq 'chsh -s' "$fixture/zsh-out.log"
grep -Fq 'password' "$fixture/zsh-out.log"

run_hermetic_zsh 0 "$zsh_shim/zsh" 1
[ "$zsh_rc" = 0 ] || { echo "SKIP_CHSH=1 must skip the chsh block cleanly (rc $zsh_rc)" >&2; cat "$fixture/zsh-out.log" >&2; exit 1; }
[ ! -f "$fixture/chsh-called" ] || { echo "SKIP_CHSH=1 still ran chsh" >&2; exit 1; }
[ ! -f "$fixture/getent-called" ] || { echo "SKIP_CHSH=1 still read the passwd entry" >&2; exit 1; }

# tmux passwd resolution: no SHELL reference remains in any
# default-shell/default-command line, and each option carries its own
# passwd-resolving run-shell line (the nested tmux call targets the
# starting server through the TMUX socket variable).
tmux_conf="$(cat tmux/.tmux.conf)"
for opt in default-shell default-command; do
    grep -Fq "run-shell 'tmux set-option -g $opt \"\$(getent passwd \"\$(id -un)\" | cut -d: -f7)\"'" <<<"$tmux_conf" \
        || { echo "tmux.conf: $opt is not passwd-resolved through run-shell" >&2; exit 1; }
done
if grep -E 'default-(shell|command)' <<<"$tmux_conf" | grep -q 'SHELL'; then
    echo "tmux.conf still reads SHELL for default-shell/default-command" >&2; exit 1
fi

# Any-age-server proof on a real server (loud skip where tmux is
# absent): a server started with a divergent SHELL environment must
# resolve both options from the passwd database. The proof config is the
# repo config with the plugin loader and continuum restore neutralized,
# so the proof server loads no plugins and restores nothing.
if command -v tmux >/dev/null 2>&1; then
    passwd_shell="$(getent passwd "$(id -un)" | cut -d: -f7)"
    [ -n "$passwd_shell" ] || { echo "the passwd readback for the tmux proof is empty" >&2; exit 1; }
    proof_conf="$fixture/tmux-proof.conf"
    sed -e 's|^run .~/.tmux/plugins/tpm/tpm.|# tpm skipped for the proof server|' \
        -e "s|^set -g @continuum-restore 'on'|set -g @continuum-restore 'off'|" \
        tmux/.tmux.conf > "$proof_conf"
    proof_socket="split-test-proof-$$"
    env SHELL=/bin/false timeout 60 tmux -L "$proof_socket" -f "$proof_conf" new-session -d -s proof \
        || { echo "the tmux proof server failed to start" >&2; exit 1; }
    resolved_shell="$(timeout 30 tmux -L "$proof_socket" show-options -gv default-shell)"
    resolved_command="$(timeout 30 tmux -L "$proof_socket" show-options -gv default-command)"
    timeout 30 tmux -L "$proof_socket" kill-server 2>/dev/null || true
    [ "$resolved_shell" = "$passwd_shell" ] \
        || { echo "tmux any-age proof: default-shell resolved '$resolved_shell', expected the passwd entry '$passwd_shell'" >&2; exit 1; }
    [ "$resolved_command" = "$passwd_shell" ] \
        || { echo "tmux any-age proof: default-command resolved '$resolved_command', expected the passwd entry '$passwd_shell'" >&2; exit 1; }
    echo "tmux any-age proof: a divergent-SHELL server resolved $passwd_shell"
else
    echo "SKIP: tmux not installed; the any-age-server proof did not run" >&2
fi

echo "Bootstrap phase checks passed."
