# Dotfiles

Personal configuration files managed with [GNU Stow](https://www.gnu.org/software/stow/).

## Quick Start

```bash
# Clone and bootstrap the base development environment
mkdir -p ~/dev
git clone https://github.com/ThoDHa/dotfiles.git ~/dev/.dotfiles
cd ~/dev/.dotfiles
make bootstrap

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
├── bootstrap/          # Setup scripts (not stowed)
│   ├── setup.sh        # Desktop (Debian/Ubuntu) bootstrap
│   ├── patches/        # tmux source patches applied by setup.sh
│   └── Dockerfile
├── reference/          # Template configs (not stowed)
│   ├── markdownlint.json
│   ├── PowerToys/
│   └── windows_terminal_settings.json
├── tests/              # Host-side tests (make test)
├── Makefile
└── README.md
```

## Commands

| Command | Description |
|---------|-------------|
| `make bootstrap` | Install/update base tools and configs |
| `make stow-base` | Link the three whole base packages (shell, tmux, isort) |
| `make check-bootstrap` | Check the bootstrap phase's structural invariants |
| `make install` | Symlink all stow packages |
| `make stow` | Symlink the base packages |
| `make status` | Read-only live-state report: base stamp, per-package link resolution, completeness (the completeness walk probes STOW_TARGET, which defaults to HOME) |
| `make restow` | Update symlinks (unstow + stow) |
| `make test` | Run all test suites |
| `make help` | Full command list |

`make help` is the canonical command list: it documents every target
(per-package stow forms such as `make stow-shell` and each test suite);
this table keeps only the highlights.

**Container Usage:** Run `make build` and `make run` for the base image.
The Dockerfile carries exactly one stage: the base bootstrap.

## Packages

| Package | Target | Description |
|---------|--------|-------------|
| `shell` | `~/.zshrc` | Zsh config with oh-my-zsh, FZF, and aliases |
| `tmux` | `~/.tmux.conf`, `~/.local/bin/` | Tmux config with TPM plugins, rose-pine theme, and panes on the login shell resolved from the passwd database at server start, plus tmux-sessionizer and tmux-windowizer |
| `isort` | `~/.config/isort/` | Python import sorter config |

## Bootstrap

`make bootstrap` runs `bootstrap/setup.sh`. It installs the following
without prompting for or installing any agent:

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

The base phase is structurally AI-free: it stows exactly the three whole
base packages, and the bootstrap check's negative gate fails if an AI
deployment surface ever re-enters a base package.

Installer scripts fetch the latest upstream version on each run (oh-my-zsh
master, the latest installer URLs, the latest font release).

Preview the step list without installing anything with
`./bootstrap/setup.sh --plan`; the preview lists the phase's stow
packages, read live from the Makefile.

The phase surface is declared once, as Make variables in the Makefile
(`BASE_PACKAGES`, `BASE_STAMP`); `make print-BASE_PACKAGES` (the print
bridge) exposes any of them, and setup.sh and `make check-bootstrap`
consume the same declarations, so a surface change moves behavior and its
checks together. `make status` reads the same declarations plus the live
deployment state.

The base phase clones the separate Neovim configuration unchanged.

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
- **Zsh not default shell**: the bootstrap reads the passwd entry back after chsh and prints the confirmed state with the guidance; on a mismatch it fails with the manual fix (`chsh -s "$(command -v zsh)"`, which prompts for your password). Once confirmed, log out and back in and restart any running tmux server (`tmux kill-server`): a server captures its starting session's shell once, so a server started before the change serves the old shell to every pane until restarted. tmux servers started after the change resolve the login shell from the passwd database at server start, so the stale window stays closed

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
