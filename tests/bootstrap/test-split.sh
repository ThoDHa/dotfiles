#!/usr/bin/env bash
# Hermetic bootstrap checks: no package installs, no network, no stow.
# Plan shape, the Makefile declaration bridge, the structural base/AI
# boundary, the base-completion gate, the per-tool wiring, and the
# phase-surface pins all live here.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
bash -n bootstrap/setup.sh

# Read a bootstrap phase declaration from the Makefile through the print
# bridge: the same channel setup.sh's plan preview consumes.
bridge() { make -s --no-print-directory "print-$1"; }

base="$(bash bootstrap/setup.sh --plan </dev/null)"
# The AI plan pins ride the explicit --tools selection: the named
# per-tool flows compose in one run, no prompts. ai_default pins the
# prompt-default flip separately: plain --ai in plan mode selects
# nothing, because prompt_yes_no's non-interactive default is no at all
# three tool prompts.
ai="$(bash bootstrap/setup.sh --ai --tools="opencode claude pi" --plan </dev/null)"
ai_default="$(bash bootstrap/setup.sh --ai --plan </dev/null)"
container_ai="$(SKIP_CHSH=1 bash bootstrap/setup.sh --ai --tools="opencode claude" --plan </dev/null)"
tool_pi="$(bash bootstrap/setup.sh --ai --tool=pi --plan </dev/null)"

for step in "Stow dotfiles" "System packages" "NeoVim Python provider" "Zsh + oh-my-zsh" "fzf" "Tmux + TPM" "NVM + Node.js" "NeoVim" "eza" "Docker" "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$base"
done
if grep -Eq '^PLAN: (step_|tool |ai stow|base gate|AI dotfiles|OpenCode|Context manager plugin|Claude Code|pi )' <<<"$base"; then
    echo "Base plan contains AI surfaces" >&2; exit 1
fi
for step in step_stow_opencode step_opencode step_context_manager \
            step_stow_claude step_claude step_claude_stow \
            step_stow_pi step_pi step_sync_pi "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$ai"
done
if grep -Eq '^PLAN: (Stow dotfiles|System packages|NeoVim|Zsh|fzf|Tmux|NVM|eza|Docker)' <<<"$ai"; then
    echo "AI plan repeats base setup" >&2; exit 1
fi
for step in step_stow_opencode step_opencode step_context_manager \
            step_stow_claude step_claude step_claude_stow "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$container_ai"
done
if grep -Eq '^PLAN: (step_stow_pi|step_pi|step_sync_pi)' <<<"$container_ai"; then
    echo "Container plan contains host-only pi" >&2; exit 1
fi
for step in step_stow_pi step_pi step_sync_pi "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$tool_pi"
done
if grep -Eq '^PLAN: step_(opencode|context_manager|claude)' <<<"$tool_pi"; then
    echo "Per-tool plan leaks other tools' steps" >&2; exit 1
fi

# The non-interactive prompt default is no (fail-safe): plain --ai with
# no --tools selects nothing.
if grep -Eq '^PLAN: step_' <<<"$ai_default"; then
    echo "Plain --ai plan still selects tool steps; the non-interactive default must stay no" >&2; exit 1
fi

# TOOLS composes exactly the named per-tool flows in one run.
tools_pc="$(bash bootstrap/setup.sh --ai --tools="pi claude" --plan </dev/null)"
for step in step_stow_pi step_pi step_sync_pi step_stow_claude step_claude step_claude_stow "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$tools_pc"
done
if grep -Eq '^PLAN: step_(stow_opencode|opencode|context_manager)' <<<"$tools_pc"; then
    echo "TOOLS selection leaked unselected tools' steps" >&2; exit 1
fi

# Refusals: an explicitly empty --tools and unknown names both exit 2
# with the valid names listed, at argument-check time (hermetic).
if bash bootstrap/setup.sh --ai --tools= </dev/null >/dev/null 2>&1; then
    echo "An explicitly empty --tools must refuse" >&2; exit 1
fi
if bash bootstrap/setup.sh --ai --tools="pi pi" </dev/null >/dev/null 2>&1; then
    echo "A duplicate --tools name must refuse" >&2; exit 1
fi
tools_refusal="$(bash bootstrap/setup.sh --ai --tools="pi bogus" </dev/null 2>&1)" \
    && { echo "An unknown --tools name must refuse" >&2; exit 1; }
grep -Fq 'bogus' <<<"$tools_refusal"
grep -Fq 'opencode claude pi' <<<"$tools_refusal"

# Declaration bridge: the plans' surface previews must match the Makefile
# declarations exactly, so behavior and tests move together on a change.
base_pkgs="$(bridge BASE_PACKAGES)"
ai_pkgs="$(bridge AI_PACKAGES)"
grep -Fxq "PLAN: base stow packages: $base_pkgs" <<<"$base"
grep -Fxq "PLAN: ai stow packages: $ai_pkgs" <<<"$ai"
grep -Fxq "PLAN: tool opencode steps: $(bridge TOOL_OPENCODE_STEPS)" <<<"$ai"
grep -Fxq "PLAN: tool claude steps: $(bridge TOOL_CLAUDE_STEPS)" <<<"$ai"
grep -Fxq "PLAN: tool pi steps: $(bridge TOOL_PI_STEPS)" <<<"$ai"

# AI_HELPERS derivation: the bridged list must equal the agents package
# contents exactly, and the marker probes must read it, so a helper added
# under agents/.local/bin moves every consumer at once and no
# hand-maintained helper-name list remains outside the package tree.
helpers="$(bridge AI_HELPERS)"
[ -n "$helpers" ] || { echo "AI_HELPERS derivation is empty" >&2; exit 1; }
[ "$(printf '%s\n' $helpers | sort)" = "$(ls agents/.local/bin | sort)" ] \
    || { echo "AI_HELPERS does not match agents/.local/bin contents: $helpers" >&2; exit 1; }

# AI_PACKAGES vestige: the AI stow set is exactly the agents package.
[ "$ai_pkgs" = "agents" ] \
    || { echo "AI_PACKAGES must be exactly agents (the shell vestige stays dropped): $ai_pkgs" >&2; exit 1; }

# Base-completion gate previews: a stamped fixture passes on the stamp, a
# manually stowed fixture passes on the fallback, and an empty fixture
# previews the refusal. All hermetic (plan mode never runs steps).
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture" "$fixture_fallback" "$fixture_stamped" "$fixture_ai"; tmux -L "split-test-proof-$$" kill-server >/dev/null 2>&1 || true' EXIT
fixture_fallback="$fixture-fallback"
fixture_stamped="$fixture-stamped"
fixture_ai="$fixture-ai"
mkdir -p "$fixture_fallback" "$fixture_stamped/.local/state/dotfiles"
ln -s "$(pwd)/shell/.zshrc" "$fixture_fallback/.zshrc"
: > "$fixture_stamped/.local/state/dotfiles/bootstrap-base-done"
gate_plan="$(HOME="$fixture_stamped" bash bootstrap/setup.sh --ai --plan </dev/null)"
grep -Fxq "PLAN: base gate: pass (stamp)" <<<"$gate_plan"
gate_plan="$(HOME="$fixture_fallback" bash bootstrap/setup.sh --ai --plan </dev/null)"
grep -Fxq "PLAN: base gate: pass (manual-stow fallback)" <<<"$gate_plan"
gate_plan="$(HOME="$fixture" bash bootstrap/setup.sh --ai --plan </dev/null)"
grep -Fxq "PLAN: base gate: would refuse (no stamp, no fallback)" <<<"$gate_plan"

# The real refusal: a bare HOME makes every AI entry point hard-fail with
# the missing evidence named, before any step runs.
if HOME="$fixture" bash bootstrap/setup.sh --ai </dev/null >/dev/null 2>"$fixture/refusal.log"; then
    echo "AI install ran without base evidence" >&2; exit 1
fi
grep -Fq 'bootstrap-base-done' "$fixture/refusal.log"

make -n bootstrap | grep -Fxq './bootstrap/setup.sh'
make -n bootstrap-ai | grep -Fxq './bootstrap/setup.sh --ai'
make -n bootstrap-ai TOOLS="pi claude" | grep -Fxq "./bootstrap/setup.sh --ai --tools='pi claude'"
make -n bootstrap-ai TOOLS= | grep -Fxq "./bootstrap/setup.sh --ai --tools=''"
make -n install-opencode | grep -Fxq './bootstrap/setup.sh --ai --tool=opencode'
make -n install-claude | grep -Fxq './bootstrap/setup.sh --ai --tool=claude'
make -n install-pi | grep -Fxq './bootstrap/setup.sh --ai --tool=pi'

# stow-base deploys exactly the declared base set, whole packages, with
# no filtering and no AI configuration path.
base_stow="$(make -n stow-base clean-stow-base)"
for pkg in $base_pkgs; do
    grep -qw "$pkg" <<<"$base_stow"
done
if grep -Eq -- '--ignore' <<<"$base_stow"; then
    echo "Base stow filters entries; the base/AI boundary must stay structural (whole packages)" >&2; exit 1
fi
if grep -Eq '\.agents|\.claude|\.config/opencode' <<<"$base_stow"; then
    echo "Base stow touches AI configurations" >&2; exit 1
fi

# stow-ai deploys exactly the declared AI set (plus opencode when forced)
# with no filter, pinning the AI-phase stow surface to the declaration.
ai_stow="$(make -n stow-ai)"
for pkg in $ai_pkgs; do
    grep -qw "$pkg" <<<"$ai_stow"
done
if grep -Eq -- '--ignore' <<<"$ai_stow"; then
    echo "stow-ai carries a filter; the phase surfaces must stay declared" >&2; exit 1
fi
if grep -qw opencode <<<"$ai_stow"; then
    echo "stow-ai deploys opencode without FORCE_OPENCODE" >&2; exit 1
fi
ai_stow_forced="$(make -n stow-ai FORCE_OPENCODE=1)"
grep -qw "$(bridge OPENCODE_PACKAGE)" <<<"$ai_stow_forced"

# Negative vestige pin: stow-ai must not carry the shell package. The old
# declaration satisfied the positive pin trivially; the drop makes the
# absence the assertion.
if grep -qw shell <<<"$ai_stow"; then
    echo "stow-ai still stows shell; the vestige must stay dropped" >&2; exit 1
fi

# test-links scoping: with the AI markers absent the completeness walk
# covers exactly the base packages; with them present, the full set.
[ "$(make -s print-TEST_LINK_PACKAGES AI_DEPLOYED=)" = "$base_pkgs" ]
[ "$(make -s print-TEST_LINK_PACKAGES AI_DEPLOYED=1)" = "$(make -s print-STOW_PACKAGES)" ]

# AI_DEPLOYED derives from the same helper list: a bare fixture leaves
# the probe empty, a planted helper link flips it, so the marker probe
# follows the package tree instead of a hand-picked name.
[ -z "$(make -s print-AI_DEPLOYED HOME="$fixture")" ] \
    || { echo "AI_DEPLOYED is true on a bare fixture" >&2; exit 1; }
mkdir -p "$fixture_ai/.local/bin"
first_helper="${helpers%% *}"
ln -s "$(pwd)/agents/.local/bin/$first_helper" "$fixture_ai/.local/bin/$first_helper"
[ "$(make -s print-AI_DEPLOYED HOME="$fixture_ai")" = "1" ] \
    || { echo "AI_DEPLOYED missed the planted helper link" >&2; exit 1; }

# clean-stow-base removes exactly the base packages' deployed paths and
# never an AI path.
base_clean="$(make -n clean-stow-base)"
for path in .zshrc .tmux.conf .local/bin/tmux-sessionizer .local/bin/tmux-windowizer .config/isort/config.toml; do
    grep -Fq -- "$path" <<<"$base_clean"
done
if grep -Eq -- '--ignore' <<<"$base_clean"; then
    echo "clean-stow-base carries a filter" >&2; exit 1
fi
for h in $helpers; do
    if grep -qF -- "$h" <<<"$base_clean"; then
        echo "clean-stow-base removes AI helper path $h; helpers belong to the AI phase" >&2; exit 1
    fi
done

# status target: a read-only live-state report. make -n must reveal no
# write commands, and the scoping shapes pin against fixture HOMEs: a
# bare fixture reads base-only and incomplete, the stamped fixture reads
# the stamp, and the AI-markered fixture reads the helper through the
# derivation and the full-set verdict scope.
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
grep -q 'helper .*: not deployed' <<<"$status_bare"
grep -q 'base-only machine' <<<"$status_bare"
grep -q 'completeness: incomplete' <<<"$status_bare"
status_stamped="$(make -s --no-print-directory status HOME="$fixture_stamped")"
grep -q 'stamp: present' <<<"$status_stamped"
status_ai="$(make -s --no-print-directory status HOME="$fixture_ai")"
grep -q 'helper .*: deployed' <<<"$status_ai"
grep -q 'AI phase deployed' <<<"$status_ai"

# Walk parity: the status walk and the test-links completeness check run
# one shared core, so a malformed .stow-local-ignore line must fail both
# targets identically. decoy-bad carries an unmatched parenthesis plus two
# deployable files, passed by absolute path through command-line overrides.
# The test-links calls bypass the two environmentally red corpus gates
# (test-agents-md, test-pi-agents) with -o, mirroring the sanctioned host
# aggregate; the gates are covered in-container and lint-corpus still runs.
# The decoys pin STOW_TARGET rather than HOME: STOW_TARGET is := $(HOME),
# so the deployment target is still the empty fixture, but the corpus
# gate's git trust (the container image's safe.directory in root's
# gitconfig) keeps reading the invoking user's real HOME. Pre-unification,
# status false-greened here (exit 0, "no deployable files found",
# "completeness: complete") while test-links failed; the status side of
# this pin is the defect demonstration.
decoy_bad="$fixture/decoy-bad"
decoy_home="$fixture/decoy-home"
mkdir -p "$decoy_bad" "$decoy_home"
printf '(\n' > "$decoy_bad/.stow-local-ignore"
: > "$decoy_bad/file-a"
: > "$decoy_bad/file-b"
decoy_bad_status_rc=0
decoy_bad_status="$(make -s --no-print-directory status HOME="$decoy_home" \
    STOW_PACKAGES_ALL="$decoy_bad" STOW_PACKAGES="$decoy_bad" AI_DEPLOYED=1 \
    2>/dev/null)" || decoy_bad_status_rc=$?
[ "$decoy_bad_status_rc" != 0 ] \
    || { echo "status false-greens on an invalid package ignore regex" >&2; exit 1; }
grep -Fq 'invalid ignore regex' <<<"$decoy_bad_status"
decoy_bad_tl_rc=0
decoy_bad_tl="$(make -s --no-print-directory -o test-agents-md -o test-pi-agents \
    test-links STOW_TARGET="$decoy_home" \
    TEST_LINK_PACKAGES="$decoy_bad" 2>/dev/null)" || decoy_bad_tl_rc=$?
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
    STOW_PACKAGES_ALL="$decoy_partial" STOW_PACKAGES="$decoy_partial" AI_DEPLOYED=1 \
    2>/dev/null)" || decoy_partial_status_rc=$?
[ "$decoy_partial_status_rc" -eq 0 ] \
    || { echo "status must exit 0 when its report is merely incomplete" >&2; exit 1; }
grep -Fq "$decoy_partial: partial (1/2 resolve, 1 missing)" <<<"$decoy_partial_status"
grep -q 'completeness: incomplete' <<<"$decoy_partial_status"
decoy_partial_tl_rc=0
decoy_partial_tl="$(make -s --no-print-directory -o test-agents-md -o test-pi-agents \
    test-links STOW_TARGET="$decoy_home" \
    TEST_LINK_PACKAGES="$decoy_partial" 2>/dev/null)" || decoy_partial_tl_rc=$?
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

# Image wiring: build-ai builds the base image first (the dependency the
# FROM stage requires), the Dockerfile's second stage layers the AI phase
# over the tagged base image, and verify guards the image instead of
# dying in docker's pull error.
build_ai="$(make -n build-ai)"
grep -Fq 'docker build -t base_dev:latest --target base --no-cache -f bootstrap/Dockerfile .' <<<"$build_ai"
grep -Fq 'docker build -t base_dev:ai --no-cache -f bootstrap/Dockerfile .' <<<"$build_ai"
grep -Fq 'FROM base_dev:latest' bootstrap/Dockerfile
if grep -q 'WITH_AI' bootstrap/Dockerfile; then
    echo "Dockerfile still carries the WITH_AI from-scratch rebuild" >&2; exit 1
fi
# The AI stage selects its tools explicitly: the image never rides the
# prompt default. Execution pin, not a spelling pin: the RUN payload is
# extracted from the AI stage and executed through sh exactly as
# Docker's shell form executes it, so an argv-level defect (a stray
# word from a quoting miss) fails here instead of at make build-ai.
ai_run="$(awk '/^FROM base_dev:latest AS ai/{in_ai=1} in_ai && /^RUN /{sub(/^RUN /, ""); print; exit}' bootstrap/Dockerfile)"
[ -n "$ai_run" ] || { echo "Dockerfile AI stage carries no RUN payload" >&2; exit 1; }
if ! ai_plan="$(HOME="$fixture_stamped" sh -c "$ai_run --plan" </dev/null 2>&1)"; then
    echo "Dockerfile AI stage RUN payload failed to parse or run: $ai_run" >&2
    printf '%s\n' "$ai_plan" >&2
    exit 1
fi
grep -Fq 'PLAN: base gate: pass (stamp)' <<<"$ai_plan" \
    || { echo "AI stage payload did not consume the stamped fixture HOME" >&2; exit 1; }
grep -Fq 'Tools selection: opencode claude (explicit, no prompts)' <<<"$ai_plan" \
    || { echo "AI stage payload did not compose the explicit opencode+claude selection" >&2; exit 1; }
grep -Fxq '  OpenCode:    yes' <<<"$ai_plan" \
    || { echo "AI stage payload did not select opencode" >&2; exit 1; }
grep -Fxq '  Claude Code: yes' <<<"$ai_plan" \
    || { echo "AI stage payload did not select claude" >&2; exit 1; }
grep -Fxq '  pi:          no' <<<"$ai_plan" \
    || { echo "AI stage payload selected the host-only pi flow" >&2; exit 1; }
for step in step_stow_opencode step_opencode step_context_manager \
            step_stow_claude step_claude step_claude_stow "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$ai_plan" \
        || { echo "AI stage payload plan is missing $step" >&2; exit 1; }
done
if grep -Eq '^PLAN: step_(stow_pi|pi|sync_pi)' <<<"$ai_plan"; then
    echo "AI stage payload plan leaked the host-only pi flow" >&2; exit 1
fi
make -n verify > "$fixture/verify-plan.txt"; grep -Fq 'docker image inspect base_dev:ai' "$fixture/verify-plan.txt"

# check-bootstrap joins the host and container aggregates.
make -n test > "$fixture/test-plan.txt"; grep -Fq 'bash tests/bootstrap/test-split.sh' "$fixture/test-plan.txt"
make -n verify-inner > "$fixture/verify-inner-plan.txt"; grep -Fq 'bash tests/bootstrap/test-split.sh' "$fixture/verify-inner-plan.txt"

# Negative gate: no file shipped by a base package may be AI-known. The
# helpers live in the agents package, so this holds structurally; the
# scan's helper alternation derives from the AI_HELPERS bridge read, and
# the scan fails loudly if an AI artifact ever re-enters a base package.
helper_alts=""
for h in $helpers; do helper_alts="$helper_alts${helper_alts:+|}$h"; done
ai_known="(^|/)(\.agents|\.claude|\.pi|\.config/opencode)(/|\$)|(^|/)($helper_alts)(/|\$)"
for pkg in $base_pkgs; do
    if find "$pkg" \( -type f -o -type l \) 2>/dev/null | grep -Eq "$ai_known"; then
        echo "Base package $pkg contains AI-known paths:" >&2
        find "$pkg" \( -type f -o -type l \) | grep -E "$ai_known" >&2
        exit 1
    fi
done

# Planted helper fixture: a helper-named file inside a base-package
# tree must fail the scan, proving the derivation feeds it, so a helper
# name added under agents/.local/bin is covered automatically. The
# fixture is a scratch copy of a base package, so the pin runs under the
# container's read-only repo mount too.
planted="${helpers%% *}"
fixture_pkg="$fixture/base-pkg/shell"
mkdir -p "$fixture_pkg"
cp shell/.zshrc "$fixture_pkg/.zshrc"
: > "$fixture_pkg/$planted"
planted_detected=0
if find "$fixture_pkg" \( -type f -o -type l \) 2>/dev/null | grep -Eq "$ai_known"; then planted_detected=1; fi
[ "$planted_detected" = 1 ] \
    || { echo "Planted helper fixture $fixture_pkg/$planted escaped the negative scan" >&2; exit 1; }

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
