CURRENT_DIR := $(notdir $(CURDIR))
CONTAINER   := base_dev

# Stow packages (Linux dotfiles): the base environment only. The AI
# bootstraps and verifies the base development environment alone,
# writing the base-completion stamp external tooling may consume.
STOW_PACKAGES_ALL := shell tmux isort
STOW_PACKAGES     := $(STOW_PACKAGES_ALL)
STOW_TARGET   := $(HOME)

# ── Bootstrap phase declarations ─────────────────────────────────────────────
# The authoritative bootstrap phase surface: what the base phase deploys.
# setup.sh and tests/bootstrap/test-split.sh consume these through the
# print-% bridge below (`make print-<NAME>`), so a declaration change
# moves behavior and its pins together. Step sequencing inside setup.sh
# is deliberately not declared here: the declarations own the phase
# surface, setup.sh owns the interleaved step logic (NVM reloads).
BASE_PACKAGES := shell tmux isort

# The base-completion stamp: setup.sh writes it on a green base run and
# the status target reads the same declaration rather than restating the
# path.
BASE_STAMP := $(HOME)/.local/state/dotfiles/bootstrap-base-done

# Print bridge: echo any variable's value to shell consumers
# (`make print-BASE_PACKAGES`), the single channel setup.sh and the
# split test read the declarations through.
print-%:
	@echo '$($*)'

.PHONY: all stow unstow restow dry-run status install uninstall run build help bootstrap
.PHONY: stow-base restow-base-shell clean-stow-base clean-stow-base-shell check-bootstrap test test-links

# Default target
all: help

# ── Loop macro ────────────────────────────────────────────────────────────────
# $(call stow_all, PKGS, STOW_FLAGS, VERB): iterate PKGS with given flags
define stow_all
@for pkg in $(1); do \
    echo "  $(3)ing $$pkg..."; \
    stow -v $(2) -t $(STOW_TARGET) $$pkg || exit 1; \
done
endef

# Base bootstrap never cleans or deploys anything but the base packages:
# the base boundary is the package tree itself (BASE_PACKAGES are stowed
# whole, so anything else living under a base package is a visible
# anomaly, not a filtered entry).
stow-base:
	$(call stow_all,$(BASE_PACKAGES),--no-folding,Stow)

restow-base-shell:
	stow -v --no-folding -R -t $(STOW_TARGET) shell

clean-stow-base-shell:
	@rm -f "$(STOW_TARGET)/.zshrc"

clean-stow-base: clean-stow-base-shell
	@rm -f "$(STOW_TARGET)/.tmux.conf" \
		"$(STOW_TARGET)/.local/bin/tmux-sessionizer" \
		"$(STOW_TARGET)/.local/bin/tmux-windowizer" \
		"$(STOW_TARGET)/.config/isort/config.toml"

# Stow all packages to home directory
stow:
	@echo "Stowing packages to $(STOW_TARGET)..."
	$(call stow_all,$(STOW_PACKAGES),--no-folding,Stow)
	@echo "Done! All packages stowed."

# Unstow all packages (full list, so every managed link is removed)
unstow:
	@echo "Unstowing packages from $(STOW_TARGET)..."
	$(call stow_all,$(STOW_PACKAGES_ALL),-D,Unstow)
	@echo "Done! All packages unstowed."

# Restow (unstow everything, then stow)
restow:
	@echo "Restowing packages to $(STOW_TARGET)..."
	$(call stow_all,$(STOW_PACKAGES_ALL),-D,Unstow)
	$(call stow_all,$(STOW_PACKAGES),--no-folding,Stow)
	@echo "Done! All packages restowed."

# Stow / unstow / restow individual packages
stow-%:
	@echo "Stowing $*..."
	stow -v --no-folding -t $(STOW_TARGET) $*

unstow-%:
	@echo "Unstowing $*..."
	stow -v -D -t $(STOW_TARGET) $*

restow-%:
	@echo "Restowing $*..."
	stow -v --no-folding -R -t $(STOW_TARGET) $*

# Dry run - preview what would be stowed
dry-run:
	@echo "Dry run - showing what would be stowed..."
	@for pkg in $(STOW_PACKAGES); do \
		printf '\n=== %s ===\n' "$$pkg"; \
		stow -n -v --no-folding -t $(STOW_TARGET) $$pkg 2>&1 || true; \
	done

# ── Live-state status ─────────────────────────────────────────────────────────
# Read-only report of the machine's actual deployment state: the base
# phase evidence (the stamp or the manual-stow fallback), per-package link
# resolution across every stow package, and the completeness verdict
# scoped to the base packages. HOME is overridable on the command line so
# fixtures can pin the shapes. Nothing writes: the recipe only reads
# state, and the link-resolution walk honors the same stow ignore lists
# as the test-links completeness check.
status:
	@echo "Dotfiles deployment status (read-only; HOME=$(HOME)):"
	@echo "  Base phase:"
	@if [ -f "$(BASE_STAMP)" ]; then \
		echo "    stamp: present"; \
	else \
		echo "    stamp: absent"; \
	fi
	@if [ -L "$(HOME)/.zshrc" ]; then \
		resolved="$$(readlink -f "$(HOME)/.zshrc" 2>/dev/null)" || resolved=""; \
		case "$$resolved" in */shell/.zshrc) echo "    manual-stow fallback: deployed (~/.zshrc resolves into a shell package)";; *) echo "    manual-stow fallback: absent";; esac; \
	else \
		echo "    manual-stow fallback: absent"; \
	fi
	@results=""; \
	$(call deploy_completeness_walk,$(STOW_PACKAGES_ALL),report); \
	echo "  Package links:"; \
	for entry in $$results; do \
		pkg=$${entry%%=*}; counts=$${entry#*=}; missing=$${counts%%/*}; total=$${counts#*/}; \
		if [ "$$total" -eq 0 ]; then \
			echo "    $$pkg: no deployable files found"; \
		elif [ "$$missing" -eq 0 ]; then \
			echo "    $$pkg: complete ($$total/$$total resolve)"; \
		elif [ "$$missing" -eq "$$total" ]; then \
			echo "    $$pkg: not deployed (0/$$total resolve)"; \
		else \
			echo "    $$pkg: partial ($$((total - missing))/$$total resolve, $$missing missing)"; \
		fi; \
	done; \
	echo "  Verdict:"; \
	echo "    base-only machine; completeness scope: $(BASE_PACKAGES)"; \
	scope="$(BASE_PACKAGES)"; \
	incomplete=""; \
	for entry in $$results; do \
		pkg=$${entry%%=*}; counts=$${entry#*=}; missing=$${counts%%/*}; \
		case " $$scope " in *" $$pkg "*) [ "$$missing" -gt 0 ] && incomplete="$$incomplete $$pkg";; esac; \
	done; \
	if [ -z "$$incomplete" ]; then \
		echo "    completeness: complete"; \
	else \
		echo "    completeness: incomplete ($$incomplete missing from deployment; run 'make stow' or 'make restow')"; \
	fi

# Clean up files that external tools are known to clobber before stowing.
# Each entry is intentional. Do not remove without understanding the conflict:
#   .zshrc: overwritten by oh-my-zsh --unattended installer
#   .tmux.conf: may exist from a prior manual tmux setup
#   tmux-sessionizer/windowizer: may exist from a prior manual install
#   isort config: may exist from a prior isort install
clean-stow: clean-stow-base
	@echo "Done! Conflicting files removed. Run 'make stow' to create fresh symlinks."

# Base bootstrap.
bootstrap:
	@./bootstrap/setup.sh

check-bootstrap:
	@bash tests/bootstrap/test-split.sh

# Aliases
install: stow
uninstall: unstow

# Docker commands
run:
	docker run -it --rm -v .:/root/$(CURRENT_DIR) -w /root/$(CURRENT_DIR) $(CONTAINER):latest

build:
	docker build -t $(CONTAINER):latest --target base --no-cache -f bootstrap/Dockerfile .

# ── Testing ───────────────────────────────────────────────────────────────────

# Validate stow package structure (no deployment, just structure)
validate:
	@echo "Validating stow packages..."
	@for pkg in $(STOW_PACKAGES); do \
		if [ ! -d "$$pkg" ]; then \
			echo "FAIL: package directory '$$pkg' missing"; \
			exit 1; \
		fi; \
		if [ -z "$$(find $$pkg -type f -o -type l 2>/dev/null | head -1)" ]; then \
			echo "FAIL: package '$$pkg' is empty"; \
			exit 1; \
		fi; \
		echo "  $$pkg: OK ($$(find $$pkg -type f | wc -l) files)"; \
	done
	@echo "Package validation passed."


# GNU stow's built-in default ignore list (man stow, "Ignore Lists") plus
# .stow-local-ignore control files: stow never deploys these, so the
# deployment completeness walk must skip them too. The trailing (/|$) makes
# a match cover the whole subtree beneath an ignored directory, not just the
# directory entry itself.
STOW_DEFAULT_IGNORE_REGEX := (^|/)(\.stow-local-ignore|CVS|RCS|SCCS|\.git|\.gitignore|\.gitmodules|\.gitattributes|\.cvsignore|\.cvsrc|\.svn|\.arch-ids|\{arch\}|=BUILD|=DEPS|=CHECKIN|=template|\.bzr|\.bzrignore|\.hg|\.hgignore|_darcs)(/|$$)

# The shared deployment-completeness walk: one implementation of stow's
# per-package ignore semantics serving both consumers, the status walk
# and check_deploy_completeness, so the two targets cannot disagree.
# Per package it checks the directory, assembles the local ignore list
# through the sed and paste transform, composes ignore_re from
# STOW_DEFAULT_IGNORE_REGEX plus the package's local ignores, validates
# the assembled regex unconditionally (an invalid regex is a hard
# failure in both modes, so neither consumer can false-green it),
# captures the filtered relative paths in a single find pass; report
# mode derives both counts from that captured list (POSIX sh scopes
# while-in-pipeline counters to a subshell, so the list is captured
# rather than recounted on the filesystem), and fail mode iterates it
# for the missing-path probe. MODE carries exactly the
# consumers' divergence: 'fail' exits 1 on the first missing path with
# the remediation hint, the test-links contract; 'report' accumulates
# pkg=missing/total into the caller's results variable and continues,
# the status contract, whose missing-directory note is part of that
# report. Package paths are quoted uniformly; the glued redirects and
# the command-substitution capture keep the make -n status dry-run free
# of write commands and redirect sequences, and the split test's
# read-only pins strip the dry-run's double-quoted literals before
# scanning, so fail-mode message wording (the diagnosis prose) stays
# outside the pins.
# $(call deploy_completeness_walk, PACKAGES, MODE)
define deploy_completeness_walk
for pkg in $(1); do \
    if [ ! -d "$$pkg" ]; then \
        if [ '$(2)' = 'fail' ]; then \
            echo "FAIL: package directory '$$pkg' missing from the repo"; \
            exit 1; \
        fi; \
        echo "    $$pkg: package directory missing from the repo"; \
        continue; \
    fi; \
    local_ignores=''; \
    if [ -f "$$pkg/.stow-local-ignore" ]; then \
        local_ignores=$$(sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$$/d' "$$pkg/.stow-local-ignore" | paste -sd '|' -); \
    fi; \
    ignore_re="$(STOW_DEFAULT_IGNORE_REGEX)$${local_ignores:+|$$local_ignores}"; \
    echo '' | grep -E "$$ignore_re" >/dev/null 2>&1; \
    if [ $$? -gt 1 ]; then \
        echo "FAIL: invalid ignore regex for $$pkg: $$ignore_re" && exit 1; \
    fi; \
    walk_list=$$(find "$$pkg" \( -type f -o -type l \) | sed "s|^$$pkg/||" | grep -Ev "$$ignore_re"); \
    if [ '$(2)' = 'fail' ]; then \
        if [ -n "$$walk_list" ]; then \
            printf '%s\n' "$$walk_list" | while IFS= read -r rel; do \
                deployed="$(STOW_TARGET)/$$rel"; \
                if [ ! -e "$$deployed" ] && [ ! -L "$$deployed" ]; then \
                    echo "FAIL: $$deployed missing from deployment (repo: $$pkg/$$rel; stale stow links)"; \
                    echo "      Run 'make stow' or 'make restow' to deploy it."; \
                    exit 1; \
                fi; \
            done || exit 1; \
        fi; \
        echo "    $$pkg OK"; \
    else \
        total=0; \
        if [ -n "$$walk_list" ]; then \
            total=$$(printf '%s\n' "$$walk_list" | wc -l); \
        fi; \
        missing=0; \
        if [ -n "$$walk_list" ]; then \
            missing=$$(printf '%s\n' "$$walk_list" | while IFS= read -r rel; do \
                { [ -e "$(STOW_TARGET)/$$rel" ] || [ -L "$(STOW_TARGET)/$$rel" ]; } || printf '%s\n' "$$rel"; \
            done | wc -l); \
        fi; \
        results="$$results $$pkg=$$missing/$$total"; \
    fi; \
done
endef

# Check deployment completeness: every file stow would deploy from the
# stowed packages must exist under the stow target. Repo-to-target
# direction only, so pre-existing unmanaged files at the target never
# fail this check. The fail-mode entry point over the shared walk
# above; the banner and the per-package OK lines are this consumer's
# surface, the walk owns the semantics.
# $(call check_deploy_completeness, PACKAGES)
define check_deploy_completeness
@echo "  Checking deployment completeness..."; \
$(call deploy_completeness_walk,$(1),fail)
endef

# Test deployment completeness: the base packages stowed whole, every
# deployable path resolving under the target.
test-links:
	$(call check_deploy_completeness,$(STOW_PACKAGES))
	@echo "Symlink tests passed!"

# Deployment completeness (local only — requires stowed packages)
check-deploy: test-links

# The reduced test surface: the bootstrap phase checks
test: check-bootstrap validate
	@echo ""
	@echo "All tests passed!"
	@echo "Deployment completeness: run 'make check-deploy' locally"

check: test

# Help
help:
	@echo "Dotfiles Management"
	@echo "==================="
	@echo ""
	@echo "Setup Commands:"
	@echo "  make install     - Symlink all configs"
	@echo "  make bootstrap   - Base development environment"
	@echo "  make status      - Report the live deployment state (base stamp, package links)"
	@echo "  make stow-base   - Link only base configs"
	@echo "  make print-VAR   - Print a bootstrap phase declaration (e.g. make print-BASE_PACKAGES)"
	@echo "  make check-bootstrap - Check bootstrap phase isolation"
	@echo "  make uninstall   - Remove all symlinks"
	@echo ""
	@echo "Stow Commands:"
	@echo "  make stow        - Symlink the base packages"
	@echo "  make unstow      - Remove stow symlinks"
	@echo "  make restow      - Update symlinks (unstow + stow)"
	@echo "  make dry-run     - Preview what would be stowed"
	@echo "  make clean-stow  - Remove conflicting files before stowing"
	@echo "  make stow-PKG    - Stow a single package   (e.g., make stow-shell)"
	@echo "  make unstow-PKG  - Unstow a single package (e.g., make unstow-shell)"
	@echo "  make restow-PKG  - Restow a single package (e.g., make restow-shell)"
	@echo ""
	@echo "Testing:"
	@echo "  make test        - Run all tests (bootstrap phase checks + deployment completeness)"
	@echo "  make check       - Alias for make test"
	@echo "  make test-links  - Verify stow deployment completeness"
	@echo ""
	@echo "Available stow packages: $(STOW_PACKAGES_ALL)"
	@echo ""
	@echo "Docker Commands:"
	@echo "  make build       - Build the dev container"
	@echo "  make run         - Run the dev container"
