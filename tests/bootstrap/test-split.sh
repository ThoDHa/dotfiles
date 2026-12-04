#!/usr/bin/env bash
# Hermetic bootstrap plan checks: no package installs, no network, no stow.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
bash -n bootstrap/setup.sh
base="$(bash bootstrap/setup.sh --plan </dev/null)"
ai="$(bash bootstrap/setup.sh --ai --plan </dev/null)"
container_ai="$(SKIP_CHSH=1 bash bootstrap/setup.sh --ai --plan </dev/null)"
for step in "Stow dotfiles" "System packages" "NeoVim Python provider" "Zsh + oh-my-zsh" "fzf" "Tmux + TPM" "NVM + Node.js" "NeoVim" "eza" "Docker" "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$base"
done
if grep -Eq '^PLAN: (AI dotfiles|OpenCode|Context manager plugin|Claude Code|pi )' <<<"$base"; then
    echo "Base plan contains AI steps" >&2; exit 1
fi
for step in "AI dotfiles" "OpenCode" "Context manager plugin" "Claude Code" "Claude Code config" "pi coding agent" "pi config sync" "Verification"; do
    grep -Fxq "PLAN: $step" <<<"$ai"
done
if grep -Eq '^PLAN: (Stow dotfiles|System packages|NeoVim|Zsh|fzf|Tmux|NVM|eza|Docker)' <<<"$ai"; then
    echo "AI plan repeats base setup" >&2; exit 1
fi
if grep -Eq '^PLAN: pi ' <<<"$container_ai"; then
    echo "Container plan contains host-only pi" >&2; exit 1
fi
make -n bootstrap | grep -Fxq './bootstrap/setup.sh'
make -n bootstrap-ai | grep -Fxq './bootstrap/setup.sh --ai'
base_stow="$(make -n stow-base clean-stow-base)"
grep -Fq 'shell tmux isort' <<<"$base_stow"
grep -Fq -- "--ignore='(^|/)(oc-continue|pi-continue|task-metrics|tasks)\$'" <<<"$base_stow"
if grep -Eq '\.agents|\.claude|\.config/opencode' <<<"$base_stow"; then
    echo "Base stow touches AI configurations" >&2; exit 1
fi
echo "Bootstrap phase checks passed."
