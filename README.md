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
│   ├── .zshrc          # -> ~/.zshrc
│   └── .local/bin/     # -> ~/.local/bin
│       ├── oc-continue
│       ├── pi-continue
│       ├── task-metrics
│       └── tasks       # -> the tasks store's bin/tasks (relative symlink)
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
├── agents/             # Shared agent skills (opencode, Claude Code, pi)
│   └── .agents/skills/
│       ├── browser-testing/SKILL.md
│       ├── debugging/SKILL.md
│       ├── delegation/SKILL.md
│       ├── documentation-standards/SKILL.md
│       ├── git-protocol/SKILL.md
│       ├── simplify-review/SKILL.md
│       └── task-files/SKILL.md    # -> the tasks store's skills/task-files/SKILL.md (relative symlink)
├── bootstrap/          # Setup scripts (not stowed)
│   ├── setup.sh        # Desktop (Debian/Ubuntu) bootstrap
│   ├── patches/        # tmux source patches applied by setup.sh
│   └── Dockerfile
├── reference/          # Template configs (not stowed)
│   ├── markdownlint.json
│   ├── PowerToys/
│   └── windows_terminal_settings.json
├── tests/              # Host-side tests (make test)
├── lib/                # Shared generator library for the rules compilers (not stowed)
├── pi/                 # pi agent design note and generators (not stowed)
│   ├── DESIGN.md
│   ├── generate-agents-md.sh
│   └── generate-pi-agents.sh
├── Makefile
└── README.md
```

Task-access contract: the fleet's per-role CLI-only verb map lives in the
tasks store at docs/task-access/verb-map.md (its executable form alongside
it as role-verbs.sh); the repo paths tests/fixtures/task-access/verb-map.md
and role-verbs.sh are relative symlinks into the store, resolving at the
main checkout.

## Commands

| Command | Description |
|---------|-------------|
| `make bootstrap` | Install/update base tools and configs, no AI installers |
| `make bootstrap-ai` | Add/update selected AI tools and shared agent configs after base bootstrap |
| `make stow-base` | Link base configs only, excluding agent helper scripts |
| `make check-bootstrap` | Check isolation of the two bootstrap phases |
| `make install` | Symlink all stow packages |
| `make stow` | Symlink stow packages (skips opencode/claudecode when the tool is not installed) |
| `make restow` | Update symlinks (unstow + stow) |
| `make test` | Run all test suites |
| `make help` | Full command list |

`make help` is the canonical command list: it documents every target
(per-package stow forms such as `make stow-shell`, the sync and readopt
targets, and each test suite); this table keeps only the highlights.

**Container Usage:** Run `make build` and `make run` for the base image. Use `make build-ai` and `make run-ai` for the separate AI-enabled image. pi remains host-only. Build the AI image before running `make verify`.

## Packages

| Package | Target | Description |
|---------|--------|-------------|
| `shell` | `~/.zshrc`, `~/.local/bin/` | Zsh config with oh-my-zsh, FZF, aliases, plus the oc-continue and pi-continue runners and the tasks CLI |
| `tmux` | `~/.tmux.conf`, `~/.local/bin/` | Tmux config with TPM plugins, rose-pine theme, plus tmux-sessionizer and tmux-windowizer |
| `isort` | `~/.config/isort/` | Python import sorter config |
| `opencode` | `~/.config/opencode/` | OpenCode AI rules; stowed only when `opencode` is installed |
| `claudecode` | `~/.claude/` | Claude Code settings, the shared AGENTS.md link (CLAUDE.md -> ~/.pi/agent/AGENTS.md), and skills link; stowed only when `claude` is installed |
| `agents` | `~/.agents/skills/` | Shared agent skills (used by opencode, Claude Code, pi) |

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

`make bootstrap-ai` runs the same script with `--ai`, installing only the optional agent layer. Run it after the base setup. It offers:

- OpenCode / Claude Code installs
  (the OpenCode install clones the context-manager plugin into
  `~/.config/opencode/opencode-context-manager/`)
- optional pi coding agent (`@earendil-works/pi-coding-agent`) via npm
  under NVM (prompted, host-only), with its configuration cloned from
  [ThoDHa/pi](https://github.com/ThoDHa/pi) into `~/.pi/agent` (same
  pattern as the nvim config)

Installer scripts fetch the latest upstream version on each run (oh-my-zsh
master, the latest installer URLs, the latest font release).

OpenCode and Claude Code are optional: the script asks whether to install
(or update) each one, and `make stow` only links their config packages when
the tool is present (override with `FORCE_OPENCODE=1` / `FORCE_CLAUDECODE=1`).
Non-interactive AI runs select the tools by default. Regular bootstrap never prompts for agents and leaves previously installed AI tools and data alone. The existing full `make stow` / `make install` targets retain their historical behavior.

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

Both phases can be run multiple times. Preview their step lists without installing anything with `./bootstrap/setup.sh --plan` and `./bootstrap/setup.sh --ai --plan`.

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

**Stow conflicts:**
```bash
# If stow complains about existing files/directories
make clean-stow  # Remove all conflicting files
make stow        # Create fresh symlinks
```

**Bootstrap issues:**
- **Permission denied**: Run bootstrap with appropriate permissions for system packages
- **NeoVim plugins don't install**: Open nvim manually after bootstrap. Lazy will prompt to install plugins  
- **Zsh not default shell**: Log out and back in, or run `exec zsh`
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
