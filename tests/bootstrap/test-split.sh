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
ai="$(bash bootstrap/setup.sh --ai --plan </dev/null)"
container_ai="$(SKIP_CHSH=1 bash bootstrap/setup.sh --ai --plan </dev/null)"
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

# Declaration bridge: the plans' surface previews must match the Makefile
# declarations exactly, so behavior and tests move together on a change.
base_pkgs="$(bridge BASE_PACKAGES)"
ai_pkgs="$(bridge AI_PACKAGES)"
grep -Fxq "PLAN: base stow packages: $base_pkgs" <<<"$base"
grep -Fxq "PLAN: ai stow packages: $ai_pkgs" <<<"$ai"
grep -Fxq "PLAN: tool opencode steps: $(bridge TOOL_OPENCODE_STEPS)" <<<"$ai"
grep -Fxq "PLAN: tool claude steps: $(bridge TOOL_CLAUDE_STEPS)" <<<"$ai"
grep -Fxq "PLAN: tool pi steps: $(bridge TOOL_PI_STEPS)" <<<"$ai"

# Base-completion gate previews: a stamped fixture passes on the stamp, a
# manually stowed fixture passes on the fallback, and an empty fixture
# previews the refusal. All hermetic (plan mode never runs steps).
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture" "$fixture_fallback" "$fixture_stamped"' EXIT
fixture_fallback="$fixture-fallback"
fixture_stamped="$fixture-stamped"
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

# test-links scoping: with the AI markers absent the completeness walk
# covers exactly the base packages; with them present, the full set.
[ "$(make -s print-TEST_LINK_PACKAGES AI_DEPLOYED=)" = "$base_pkgs" ]
[ "$(make -s print-TEST_LINK_PACKAGES AI_DEPLOYED=1)" = "$(make -s print-STOW_PACKAGES)" ]

# clean-stow-base removes exactly the base packages' deployed paths and
# never an AI path.
base_clean="$(make -n clean-stow-base)"
for path in .zshrc .tmux.conf .local/bin/tmux-sessionizer .local/bin/tmux-windowizer .config/isort/config.toml; do
    grep -Fq -- "$path" <<<"$base_clean"
done
if grep -Eq 'oc-continue|pi-continue|task-metrics|/tasks' <<<"$base_clean"; then
    echo "clean-stow-base removes AI helper paths; they belong to the AI phase" >&2; exit 1
fi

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
make -n verify > "$fixture/verify-plan.txt"; grep -Fq 'docker image inspect base_dev:ai' "$fixture/verify-plan.txt"

# check-bootstrap joins the host and container aggregates.
make -n test > "$fixture/test-plan.txt"; grep -Fq 'bash tests/bootstrap/test-split.sh' "$fixture/test-plan.txt"
make -n verify-inner > "$fixture/verify-inner-plan.txt"; grep -Fq 'bash tests/bootstrap/test-split.sh' "$fixture/verify-inner-plan.txt"

# Negative gate: no file shipped by a base package may be AI-known. The
# helpers live in the agents package, so this holds structurally; the scan
# fails loudly if an AI artifact ever re-enters a base package.
ai_known='(^|/)(\.agents|\.claude|\.pi|\.config/opencode)(/|$)|(^|/)(oc-continue|pi-continue|task-metrics|tasks)(/|$)'
for pkg in $base_pkgs; do
    if find "$pkg" \( -type f -o -type l \) 2>/dev/null | grep -Eq "$ai_known"; then
        echo "Base package $pkg contains AI-known paths:" >&2
        find "$pkg" \( -type f -o -type l \) | grep -E "$ai_known" >&2
        exit 1
    fi
done
echo "Bootstrap phase checks passed."
