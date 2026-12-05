# Dotfiles

Personal configuration files managed with [GNU Stow](https://www.gnu.org/software/stow/).

## Quick Start

```bash
# Clone and bootstrap the base development environment
mkdir -p ~/dev
git clone https://github.com/ThoDHa/dotfiles.git ~/dev/.dotfiles
cd ~/dev/.dotfiles
make bootstrap

# Optional: add AI tools and configs (only on machines that need them)
# make bootstrap-ai

# Restart shell when done
exec zsh
```

**Alternative:** If you just want to symlink configs without installing tools:

```bash
git clone https://github.com/ThoDHa/dotfiles.git ~/dev/.dotfiles
cd ~/dev/.dotfiles
make stow-base
```

## Structure

The stow packages mirror the target structure in `$HOME`; every other
directory stays repo-only:

```
dotfiles/
├── shell/              # Zsh configuration
│   └── .zshrc          # -> ~/.zshrc
├── tmux/               # Tmux configuration
│   ├── .tmux.conf      # -> ~/.tmux.conf
│   └── .local/bin/     # -> ~/.local/bin
│       ├── tmux-sessionizer
│       └── tmux-windowizer
├── isort/              # Python isort config
│   └── .config/isort/
│       └── config.toml # -> ~/.config/isort/config.toml
├── opencode/           # OpenCode AI config
│   └── .config/opencode/
│       ├── agents/     # Agent definitions (manager and fleet)
│       ├── opencode.json
│       ├── rules/      # RFC 2119 specification files
│       └── cli.json
├── claudecode/         # Claude Code settings
│   └── .claude/        # -> ~/.claude (stowed only when claude is installed)
├── agents/             # Shared agent skills and helper scripts
│   ├── .agents/skills/
│   │   ├── browser-testing/SKILL.md
│   │   ├── debugging/SKILL.md
│   │   ├── delegation/SKILL.md
│   │   ├── documentation-standards/SKILL.md
│   │   ├── git-protocol/SKILL.md
│   │   ├── simplify-review/SKILL.md
│   │   └── task-files/SKILL.md
│   └── .local/bin/     # -> ~/.local/bin (AI phase only)
│       ├── oc-continue
│       ├── pi-continue
│       ├── task-metrics
│       └── tasks       # -> the tasks store's bin/tasks (relative symlink)
├── bootstrap/          # Setup scripts (not stowed)
│   ├── setup.sh        # Desktop (Debian/Ubuntu) bootstrap
│   ├── patches/        # tmux source patches applied by setup.sh
│   └── Dockerfile
├── reference/          # Template configs (not stowed)
│   ├── markdownlint.json
│   ├── PowerToys/
│   └── windows_terminal_settings.json
├── docs/               # Human reference documentation (not stowed)
│   └── task-files-reference.md
├── tests/              # Host-side tests (make test)
├── lib/                # Shared generator library for the rules compilers (not stowed)
├── pi/                 # pi agent design note and generators (not stowed)
│   ├── DESIGN.md
│   ├── generate-agents-md.sh
│   └── generate-pi-agents.sh
├── Makefile
└── README.md
```

Task-access contract: the fleet's per-role CLI-only verb map lives at [`tests/fixtures/task-access/verb-map.md`](tests/fixtures/task-access/verb-map.md).

## Commands

| Command | Description |
|---------|-------------|
| `make bootstrap` | Install/update base tools and configs, no AI installers |
| `make bootstrap-ai` | Compose AI tool installs; interactive selection, gated on the base stamp (`TOOLS="pi claude"` composes the named tools explicitly, no prompts) |
| `make install-opencode` / `install-claude` / `install-pi` | Install one AI tool with its config prerequisites, gated on the base stamp |
| `make stow-base` | Link the three whole base packages (shell, tmux, isort); never AI content |
| `make check-bootstrap` | Check isolation of the two bootstrap phases |
| `make install` | Symlink all stow packages |
| `make stow` | Symlink ALL applicable packages at once (the whole deployment; phase-scoped alternatives: `make stow-base`, `make bootstrap-ai`) |
| `make status` | Read-only live-state report: base stamp, AI markers, tool presence, per-package link resolution, phase-aware completeness (the completeness walk probes STOW_TARGET, which defaults to HOME) |
| `make restow` | Update symlinks (unstow + stow) |
| `make test` | Run all test suites |
| `make help` | Full command list |

`make help` is the canonical command list: it documents every target
(per-package stow forms such as `make stow-shell`, the sync and readopt
targets, and each test suite); this table keeps only the highlights.

**Container Usage:** Run `make build` and `make run` for the base image. `make build-ai` builds the base image first, then layers the AI phase as a second stage over it (`FROM base_dev:latest`), so the two images share layers and the base bootstrap runs once; the AI stage selects opencode and claude explicitly through `--tools`, never the prompt default. A raw `docker build` of the second stage without the base image present fails in docker's own pull error, so `make build-ai` is the supported entry point. Use `make run-ai` for the AI-enabled image. pi remains host-only. `make verify` needs the AI image and fails with a pointer to `make build-ai` when it is absent.

## Packages

| Package | Target | Description |
|---------|--------|-------------|
| `shell` | `~/.zshrc` | Zsh config with oh-my-zsh, FZF, and aliases |
| `tmux` | `~/.tmux.conf`, `~/.local/bin/` | Tmux config with TPM plugins, rose-pine theme, and panes on the login shell resolved from the passwd database at server start, plus tmux-sessionizer and tmux-windowizer |
| `isort` | `~/.config/isort/` | Python import sorter config |
| `opencode` | `~/.config/opencode/` | OpenCode AI rules; stowed only when `opencode` is installed |
| `claudecode` | `~/.claude/` | Claude Code settings, the shared AGENTS.md link (CLAUDE.md -> ~/.pi/agent/AGENTS.md), and skills link; stowed only when `claude` is installed |
| `agents` | `~/.agents/skills/`, `~/.local/bin/` | Shared agent skills (used by opencode, Claude Code, pi) plus the helper scripts (oc-continue, pi-continue, task-metrics, the tasks CLI) |

The tracked `claudecode/.claude/CLAUDE.md` link resolves relative to the in-package location, so the checkout must sit exactly two directory levels below `$HOME` (as `~/dev/.dotfiles` does); once the pi side is deployed, `make stow-claudecode` fails its post-stow check at any other depth. The AI bootstrap deploys Claude Code after the pi step when both are selected. If pi is not present, `make test-links` remains the backstop.

## Bootstrap

`make bootstrap` runs `bootstrap/setup.sh` in base mode. It installs the following without prompting for or installing any agent:

- System packages (git, curl, zsh, ripgrep, etc.)
- oh-my-zsh with plugins (syntax highlighting, autosuggestions, completions)
- fzf (fuzzy finder)
- tmux built from source with the local patches in `bootstrap/patches/`
  (duplicate device-attribute replies from some terminals leak into panes
  on stock builds), plus TPM and plugin installation
- NeoVim (latest version via AppImage)
- NeoVim configuration from [ThoDHa/nvim](https://github.com/ThoDHa/nvim)
- NVM with Node.js LTS
- eza and Docker

The base phase is provably AI-free by two gates. The boundary is structural: the AI helpers and configs live in the AI-phase packages, so `stow-base` cannot deploy them without an AI package appearing in its declared set. And the verifier refuses an AI artifact in the base end state whenever the machine shows no AI markers, so a fresh `make bootstrap` on a clean machine ends verifiably AI-free. A green base run writes `~/.local/state/dotfiles/bootstrap-base-done`; every AI install entry point (`make bootstrap-ai`, `make install-opencode`, `make install-claude`, `make install-pi`) hard-fails without that stamp, honoring a `~/.zshrc` symlink resolving into a dotfiles checkout as manual-stow evidence so hand-stowed machines are not falsely rejected. A marker-free machine that already carries a foreign `~/.config/opencode` or `~/.claude` fails this negative gate with that path named even though every base step succeeded; the flow is self-healing: the manual-stow evidence keeps the AI entry points usable, and once `make bootstrap-ai` deploys the repo AI layer the markers are present and base re-runs skip the gate.

`make bootstrap-ai` composes the per-tool installs after the base setup (run it after `make bootstrap`). `TOOLS="pi claude"` composes exactly the named per-tool flows in one run with no prompts; an explicitly empty `TOOLS` refuses with the valid names. Without `TOOLS`, a terminal run asks which tools to install, and a non-interactive run defaults to no at every prompt (it selects nothing; pass `TOOLS` for scripted runs). Container runs (`SKIP_CHSH=1`) prompt the same way, with host-only pi forced off. Each tool also installs alone, with its stow and config prerequisites carried in its own steps:

- `make install-opencode`: the AI stow with the opencode package (the stow pre-deploys the config for the v2 migration; the context-manager plugin clones into `~/.config/opencode/opencode-context-manager/`), the v2 installer, the migration reconcile
- `make install-claude`: the AI stow, the installer, and the claudecode config stow after installation
- `make install-pi` (host-only): the AI stow, the npm install (`@earendil-works/pi-coding-agent`) under NVM, the `~/.pi/agent` clone from [ThoDHa/pi](https://github.com/ThoDHa/pi), and the config sync

Installer scripts fetch the latest upstream version on each run (oh-my-zsh
master, the latest installer URLs, the latest font release).

OpenCode and Claude Code are optional: the script asks whether to install
(or update) each one, and `make stow` only links their config packages when
the tool is present (override with `FORCE_OPENCODE=1` / `FORCE_CLAUDECODE=1`).
Non-interactive AI runs select nothing unless `TOOLS` names the tools.
Regular bootstrap never prompts for agents and leaves previously installed AI tools and data alone. The existing full `make stow` / `make install` targets retain their historical behavior.

pi is prompted with the other optional tools (`WANT_PI`) and is host-only:
containers skip it.

**pi (coding agent):**
- Needs Node >= 22.19 (the NVM step above satisfies it); npm installs
  land in the active Node version's bin, so after switching Node
  versions, re-run `make bootstrap-ai` or install with
  `npm install -g --ignore-scripts @earendil-works/pi-coding-agent`
- The config repo ignores everything until allowlisted (whitelist
  `.gitignore`), and a pre-commit guard (`core.hooksPath .githooks`,
  activated by bootstrap) rejects `auth.json` and `sessions/` paths as a
  second layer
- Session history lives outside the repo: the shell exports
  `PI_CODING_AGENT_SESSION_DIR="$HOME/.local/share/pi/sessions"`
- pi consumes the shared skills corpus at `~/.agents/skills` natively, no
  configuration needed
- Updates feed-compare against
  [the pi.dev feed](https://pi.dev/api/latest-version) and reinstall
  pinned to the feed version

Both phases can be run multiple times. Preview their step lists without installing anything with `./bootstrap/setup.sh --plan` and `./bootstrap/setup.sh --ai --plan`; the previews also list each phase's stow packages and each tool's step functions, read live from the Makefile.

The phase surfaces are declared once, as Make variables in the Makefile (`BASE_PACKAGES`, `AI_PACKAGES` (the agents package only), `AI_HELPERS` (derived from `agents/.local/bin`), `BASE_STAMP`, the per-tool package names, and the `TOOL_*_STEPS` step lists); `make print-BASE_PACKAGES` (the print bridge) exposes any of them, and setup.sh and `make check-bootstrap` consume the same declarations, so a surface change moves behavior and its checks together. `make status` reads the same declarations plus the live deployment state.

The base phase clones the separate Neovim configuration unchanged; its existing OpenCode plugin must be gated or removed in that repository for an entirely AI-free editor.

## Reference Templates

The `reference/` directory contains configuration templates that you copy to projects or systems as needed:

**Project Templates:**
```bash
# Copy markdownlint config to a project
cp ~/dev/.dotfiles/reference/markdownlint.json ~/my-project/.markdownlint.json
```

## Windows Configuration

Copy Windows configurations manually when needed:

**PowerToys:**
```powershell
# Close PowerToys application first
# Then copy settings:
Copy-Item "reference\PowerToys\*" "$env:LOCALAPPDATA\Microsoft\PowerToys\" -Recurse -Force
```

**Windows Terminal:**
```powershell
Copy-Item "reference\windows_terminal_settings.json" "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
```

**Notes:**
- Close PowerToys before copying settings  
- Windows Terminal will auto-reload the configuration
- Backup existing configs if you want to preserve them

## Troubleshooting

**Helper-link migration (pre-agents-package layouts):** on machines whose
`~/.local/bin` still holds helper links pointing into the old shell-package
layout, a plain stow aborts with `existing target is not owned by stow:
.local/bin/tasks` (the links dangle at the old checkout path, so stow refuses
to replace them). The migration removes the stale helper links, then stows:

```bash
rm ~/.local/bin/oc-continue ~/.local/bin/pi-continue \
   ~/.local/bin/task-metrics ~/.local/bin/tasks
make stow
```

**Stow conflicts:**
```bash
# If stow complains about existing files/directories
make clean-stow  # Remove all conflicting files
make stow        # Create fresh symlinks
```

**Bootstrap issues:**
- **Permission denied**: Run bootstrap with appropriate permissions for system packages
- **NeoVim plugins don't install**: Open nvim manually after bootstrap. Lazy will prompt to install plugins  
- **Zsh not default shell**: the bootstrap reads the passwd entry back after chsh and prints the confirmed state with the guidance; on a mismatch it fails with the manual fix (`chsh -s "$(command -v zsh)"`, which prompts for your password). Once confirmed, log out and back in and restart any running tmux server (`tmux kill-server`): a server captures its starting session's shell once, so a server started before the change serves the old shell to every pane until restarted. tmux servers started after the change resolve the login shell from the passwd database at server start, so the stale window stays closed
- **pi config not cloned**: Bootstrap skips the `~/.pi/agent` clone when that directory already holds non-git content; adopt it into a git clone manually
- **pi updates blocked**: A dirty `~/.pi/agent` clone blocks updates until committed or stashed

## Dependencies

The bootstrap script installs all required dependencies, but for reference:

**Shell configuration expects:**
- [oh-my-zsh](https://ohmyz.sh/)
- [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting)
- [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions)
- [zsh-completions](https://github.com/zsh-users/zsh-completions)
- [fzf](https://github.com/junegunn/fzf)

**Tmux configuration expects:**
- [TPM](https://github.com/tmux-plugins/tpm) (Tmux Plugin Manager)

**NeoVim configuration:**
- Managed in separate repository: [ThoDHa/nvim](https://github.com/ThoDHa/nvim)

**pi configuration:**
- Managed in separate repository: [ThoDHa/pi](https://github.com/ThoDHa/pi)
