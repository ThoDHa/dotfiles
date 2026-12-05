CURRENT_DIR := $(notdir $(CURDIR))
CONTAINER   := base_dev

# The tasks store repo: the real tasks CLI, harness, and suites live there
# since MOVE-3-1; the repo-side entries are relative symlinks pointing at
# this fixed deployment path, and the container verify mounts it read-only
# so those links resolve in-container.
TASKS_STORE := /home/khave/dev/tasks

# Stow packages (Linux dotfiles)
STOW_PACKAGES_ALL := shell tmux isort agents opencode claudecode
STOW_TARGET   := $(HOME)

# ── Bootstrap phase declarations ─────────────────────────────────────────────
# The authoritative bootstrap phase surfaces: what each phase deploys and
# what each per-tool AI install runs. setup.sh and tests/bootstrap/
# test-split.sh consume these through the print-% bridge below
# (`make print-<NAME>`), so a declaration change moves behavior and its
# pins together. Step sequencing inside setup.sh is deliberately not
# declared here: the declarations own the phase surfaces, setup.sh owns
# the interleaved step logic (NVM reloads, WANT_* selection).
BASE_PACKAGES := shell tmux isort

# The AI phase stows the agents package only. shell in the AI stow set was
# a vestige of the pre-split layout: a no-op on stamp-admitted machines
# (the base phase already deployed it) and a wrong-phase failure on
# clobbered ones (stow aborts at a foreign ~/.zshrc inside the AI phase,
# and the remediation, clean-stow-base-shell, belongs to the base phase).
# The manual-stow fallback loses nothing by the drop: its admission
# signature is a ~/.zshrc symlink resolving into a shell package, so
# every fallback-admitted machine carries the shell deployment by
# definition.
AI_PACKAGES := agents

# The base-completion stamp: setup.sh writes it on a green base run and
# gates every AI entry point on it; the status target reads the same
# declaration rather than restating the path.
BASE_STAMP := $(HOME)/.local/state/dotfiles/bootstrap-base-done

# The AI helper names, derived from the agents package itself: the single
# home of the helper-name surface. setup.sh's marker probe, the base-verify
# AI-free loops, test-split.sh's scans, and the AI_DEPLOYED probe below
# read this derivation (directly or through the print bridge), so a helper
# added under agents/.local/bin moves every consumer at once.
AI_HELPERS := $(notdir $(wildcard agents/.local/bin/*))

# Per-tool AI surfaces: the stow package carrying the tool's config, and
# the setup.sh step functions each install target runs, in execution
# order. install-opencode forces the opencode package into the AI stow;
# claudecode stows after installation (step_claude_stow), inside the
# step list like every other prerequisite.
OPENCODE_PACKAGE := opencode
CLAUDECODE_PACKAGE := claudecode
TOOL_OPENCODE_STEPS := step_stow_opencode step_opencode step_context_manager
TOOL_CLAUDE_STEPS := step_stow_claude step_claude step_claude_stow
TOOL_PI_STEPS := step_stow_pi step_pi step_sync_pi

# Print bridge: echo any variable's value to shell consumers
# (`make print-BASE_PACKAGES`), the single channel setup.sh and the
# split test read the declarations through.
print-%:
	@echo '$($*)'

# Optional tool packages are stowed only when the tool is installed. If PATH
# cannot resolve opencode but the canonical ~/.opencode/bin/opencode exists
# (non-interactive shells may lack that dir on PATH), PATH is extended first
# so detection and every recipe resolve the same binary.
# FORCE_OPENCODE=1 / FORCE_CLAUDECODE=1 override detection; bootstrap uses
# these to stow config before its tool install steps have run.
ifeq ($(shell command -v opencode >/dev/null 2>&1 && echo 1),)
ifneq ($(wildcard $(HOME)/.opencode/bin/opencode),)
PATH := $(HOME)/.opencode/bin$(if $(PATH),:$(PATH))
endif
endif
OPENCODE_PRESENT  := $(shell command -v opencode >/dev/null 2>&1 && echo 1)
CLAUDE_PRESENT    := $(shell command -v claude >/dev/null 2>&1 || test -x "$(HOME)/.local/bin/claude" && echo 1)
OPENCODE_STOW     := $(if $(or $(FORCE_OPENCODE),$(OPENCODE_PRESENT)),opencode)
CLAUDECODE_STOW   := $(if $(or $(FORCE_CLAUDECODE),$(CLAUDE_PRESENT)),claudecode)
STOW_PACKAGES     := shell tmux isort agents $(OPENCODE_STOW) $(CLAUDECODE_STOW)
SKIPPED_PACKAGES  := $(filter-out $(STOW_PACKAGES),$(STOW_PACKAGES_ALL))
PI_PRESENT        := $(shell command -v pi >/dev/null 2>&1 && echo 1)

# Rules target path (after stow): used by tests
OPENCODE_RULES := $(STOW_TARGET)/.config/opencode/rules

# Top-level opencode config files that must stay symlinks: external tools
# overwrite them in place, which silently breaks stow without failing
# existence-only deployment checks
OPENCODE_CONFIG := $(STOW_TARGET)/.config/opencode

# pi agent generator (compiled from the opencode fleet agents)
PI_AGENTS_GENERATOR := $(CURDIR)/pi/generate-pi-agents.sh

# pi AGENTS.md generator (compiled from the opencode rules)
AGENTS_MD_GENERATOR := $(CURDIR)/pi/generate-agents-md.sh

.PHONY: all stow unstow restow dry-run status install uninstall run build help bootstrap verify
.PHONY: bootstrap-ai stow-base stow-ai clean-stow-base clean-stow-base-shell restow-base-shell build-ai run-ai check-bootstrap install-opencode install-claude install-pi clean-stow-opencode
.PHONY: clean-stow readopt test test-links test-rules test-task-metrics test-task-access-drift test-task-access-replay test-task-access-tierb test-task-storage-opencode test-task-storage-adversarial test-pi-extractor test-oc-continue test-pi-continue test-pi test-smoke lint-corpus test-gate-wiring check verify-inner
.PHONY: stow-claudecode sync-pi-agents test-pi-agents pin-manager-body sync-agents-md test-agents-md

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

# Announce packages skipped because their tool is not installed
define announce_skips
@for pkg in $(SKIPPED_PACKAGES); do \
    echo "  Skipping $$pkg (tool not installed)"; \
done
endef

# ── Optional-sync macro ───────────────────────────────────────────────────────
# The stow and restow recipes end with the optional tool syncs: run the
# tool's syncs when installed, announce the skip when not. The ifneq
# block selects, at parse time, the branch the tail macro holds, and
# both recipes expand the selected tail via $(call), so every branch's
# recipe lines are defined exactly once.
define pi_sync_run
@$(MAKE) sync-pi-agents
endef

define pi_sync_skip
@echo "Skipping pi agents sync (pi not installed)"
endef

ifneq ($(PI_PRESENT),)
PI_SYNC_TAIL := pi_sync_run
else
PI_SYNC_TAIL := pi_sync_skip
endif

# Base bootstrap never cleans or deploys AI configs: the base boundary is
# the package tree itself (BASE_PACKAGES are stowed whole, so an AI helper
# living under a base package is a visible anomaly, not a filtered entry).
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

# AI bootstrap deploys shared helpers and skills; Claude Code is stowed
# after installation. OpenCode config is pre-stowed for its migration.
# The pi sync tail matches make stow / make restow parity (refreshing AI
# links on a pi machine syncs the pi agents too).
stow-ai:
	$(call stow_all,$(AI_PACKAGES) $(if $(filter 1,$(FORCE_OPENCODE)),$(OPENCODE_PACKAGE)),--no-folding,Stow)
	$(call $(PI_SYNC_TAIL))

# Stow all applicable packages to home directory
stow:
	@echo "Stowing packages to $(STOW_TARGET)..."
	$(call announce_skips)
	$(call stow_all,$(STOW_PACKAGES),--no-folding,Stow)
	@echo "Done! All packages stowed."
	$(call $(PI_SYNC_TAIL))

# Unstow all packages (full list, so configs of uninstalled tools are removed)
unstow:
	@echo "Unstowing packages from $(STOW_TARGET)..."
	$(call stow_all,$(STOW_PACKAGES_ALL),-D,Unstow)
	@echo "Done! All packages unstowed."

# Restow (unstow everything, then stow only applicable packages)
restow:
	@echo "Restowing packages to $(STOW_TARGET)..."
	@for pkg in $(SKIPPED_PACKAGES); do \
        echo "  Dropping links for $$pkg (tool not installed)"; \
    done
	$(call stow_all,$(STOW_PACKAGES_ALL),-D,Unstow)
	$(call announce_skips)
	$(call stow_all,$(STOW_PACKAGES),--no-folding,Stow)
	$(call $(PI_SYNC_TAIL))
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
	$(call announce_skips)
	@for pkg in $(STOW_PACKAGES); do \
		printf '\n=== %s ===\n' "$$pkg"; \
		stow -n -v --no-folding -t $(STOW_TARGET) $$pkg 2>&1 || true; \
	done

# ── Live-state status ─────────────────────────────────────────────────────────
# Read-only report of the machine's actual deployment state: the base
# phase evidence (the stamp or the manual-stow fallback), the AI markers
# through the AI_HELPERS derivation, per-tool presence, per-package link
# resolution across every stow package, and the phase-aware completeness
# verdict test-links scopes. HOME is overridable on the command line so
# fixtures can pin the scoping shapes. Nothing writes: the recipe only
# reads state, and the link-resolution walk honors the same stow ignore
# lists as the test-links completeness check.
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
	@echo "  AI markers:"
	@if [ -e "$(HOME)/.agents" ]; then \
		echo "    ~/.agents tree: present"; \
	else \
		echo "    ~/.agents tree: absent"; \
	fi
	@for h in $(AI_HELPERS); do \
		if [ -e "$(HOME)/.local/bin/$$h" ]; then \
			echo "    helper $$h: deployed"; \
		else \
			echo "    helper $$h: not deployed"; \
		fi; \
	done
	@echo "  Tools:"
	@for t in opencode claude pi; do \
		if command -v $$t >/dev/null 2>&1; then \
			echo "    $$t: present"; \
		else \
			echo "    $$t: absent"; \
		fi; \
	done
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
	if [ -n "$(AI_DEPLOYED)" ]; then \
		echo "    AI phase deployed; completeness scope: $(STOW_PACKAGES)"; \
		scope="$(STOW_PACKAGES)"; \
	else \
		echo "    base-only machine; completeness scope: $(BASE_PACKAGES)"; \
		scope="$(BASE_PACKAGES)"; \
	fi; \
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

# Remove the opencode-owned deployment paths external tools clobber in
# place (the stow-owned links the opencode v2 migration rename-replaces;
# only these paths, so unmanaged runtime data under ~/.config/opencode
# survives). Shared by clean-stow and by the AI phase's container repair,
# which must not cross the phase boundary by running the full clean-stow.
clean-stow-opencode:
	@if [ -L $(STOW_TARGET)/.config/opencode ]; then \
		rm -f $(STOW_TARGET)/.config/opencode; \
	else \
		rm -f $(STOW_TARGET)/.config/opencode/opencode.json \
			$(STOW_TARGET)/.config/opencode/cli.json \
			$(STOW_TARGET)/.config/opencode/rules/* \
			$(STOW_TARGET)/.config/opencode/agents/*; \
	fi

# Clean up files that external tools are known to clobber before stowing.
# Each entry is intentional. Do not remove without understanding the conflict:
#   .zshrc: overwritten by oh-my-zsh --unattended installer
#   .tmux.conf: may exist from a prior manual tmux setup
#   tmux-sessionizer/windowizer: may exist from a prior manual install
#   isort config: may exist from a prior isort install
#   .config/opencode/{opencode.json,cli.json,rules/*,agents/*}: stow-owned
#     links that external tools overwrite in place (clean-stow-opencode)
#   .claude/{...}: targeted removal (~/.claude also holds runtime data)
#   .agents: whole tree is stow-owned; drops links to a moved repo
#   DESIGN/GATEWAY/PII-SAFE.md: legacy links from before these docs were ignored
clean-stow: clean-stow-opencode
	@echo "Cleaning up conflicting files for stowing..."
	@rm -f \
		$(STOW_TARGET)/.zshrc \
		$(STOW_TARGET)/.tmux.conf \
		$(STOW_TARGET)/.local/bin/tmux-sessionizer \
		$(STOW_TARGET)/.local/bin/tmux-windowizer \
		$(STOW_TARGET)/.config/isort/config.toml \
		$(STOW_TARGET)/.claude/settings.json \
		$(STOW_TARGET)/.claude/.gitignore \
		$(STOW_TARGET)/DESIGN.md \
		$(STOW_TARGET)/GATEWAY.md \
		$(STOW_TARGET)/PII-SAFE.md
	@rm -rf $(STOW_TARGET)/.agents
	@echo "Done! Conflicting files removed. Run 'make stow' to create fresh symlinks."

# Repo-side runtime-rewritten opencode configs and the canned commit
# messages for readopt
OPENCODE_JSON     := opencode/.config/opencode/opencode.json
OPENCODE_CLI_JSON := opencode/.config/opencode/cli.json
READOPT_MSG       := chore: readopt opencode.json after runtime rewrite
READOPT_CLI_MSG   := chore: readopt cli.json after runtime rewrite

# Re-adopt the runtime-rewritten opencode configs (opencode.json and
# cli.json) after the running opencode process rewrites either: the
# rewrite is a rename-replace, which swaps the stow symlink for a
# real file and silently breaks the deployment. Adopt restores the link
# and pulls any drift into the repo copy. Drift is committed for exactly
# the one rewritten file (per-file pathspec commit, so an unrelated
# staged change can never ride along and one file's rewrite cannot
# sweep the other into its commit); with no drift, nothing is
# committed. Both branches end by warning about any residual adopted
# drift left uncommitted elsewhere in the package. Meant for the main
# checkout, which owns the live deployment; from any other checkout,
# stow aborts with its not-owned error by design.
readopt:
	@echo "Re-adopting runtime-rewritten opencode configs from $(STOW_TARGET)..."
	stow --adopt --no-folding -v -t $(STOW_TARGET) opencode
	@for pair in "$(OPENCODE_JSON)|$(READOPT_MSG)" \
		"$(OPENCODE_CLI_JSON)|$(READOPT_CLI_MSG)"; do \
		file=$${pair%%|*}; \
		msg=$${pair#*|}; \
		drift=$$(git status --porcelain -- "$$file") || \
		{ echo "ERROR: git status failed for $$file; cannot check readopt drift" >&2; exit 1; }; \
		if [ -n "$$drift" ]; then \
			git commit -m "$$msg" -- "$$file" || exit $$?; \
		else \
			echo "No drift found in $$file: it matches the repo copy."; \
		fi; \
	done; \
	residual=$$(git status --porcelain -- opencode/) || \
	{ echo "ERROR: git status failed for opencode/; cannot check for adopted drift" >&2; exit 1; }; \
	if [ -n "$$residual" ]; then \
		echo "WARNING: adopted drift outside the one-file commit contract (left uncommitted):"; \
		echo "$$residual"; \
	fi

# ── Claude Code Configuration ─────────────────────────────────────────────────

# Stow the claudecode package (settings, shared AGENTS.md link, skills link).
stow-claudecode:
	@echo "Stowing claudecode..."
	stow -v --no-folding -t $(STOW_TARGET) $(CLAUDECODE_PACKAGE)
	@if [ -d $(STOW_TARGET)/.pi/agent ]; then \
		readlink -f $(STOW_TARGET)/.claude/CLAUDE.md >/dev/null || \
			{ echo "FAIL: deployed ~/.claude/CLAUDE.md cannot resolve; the checkout must sit exactly two directory levels below $$HOME (as ~/dev/.dotfiles does)" && exit 1; }; \
	else echo "Skipping depth check: ~/.pi/agent not deployed yet (bootstrap stows Claude Code before pi setup)"; fi
	@echo "Done! Claude Code configuration stowed."

# Compile ~/.pi/agent/agents from the opencode fleet agents (single source
# of truth; the pi frontmatter is constructed from each source's filename
# (the agent name), "# pi:" directive, description, and body).
sync-pi-agents:
	@echo "Syncing pi agents from the opencode fleet..."
	@test -f $(PI_AGENTS_GENERATOR) || (echo "ERROR: Generator script not found at $(PI_AGENTS_GENERATOR)" && exit 1)
	@$(PI_AGENTS_GENERATOR)
	@echo "Done! pi agents compiled from the opencode fleet."

# Generate ~/.pi/agent/AGENTS.md from the opencode rules
sync-agents-md:
	@echo "Syncing pi AGENTS.md with opencode rules..."
	@test -f $(AGENTS_MD_GENERATOR) || (echo "ERROR: Generator script not found at $(AGENTS_MD_GENERATOR)" && exit 1)
	@$(AGENTS_MD_GENERATOR)
	@echo "Done! pi now shares opencode configuration."

# Base bootstrap; AI setup is a separate, additive phase. The per-tool
# targets each run one tool's declared step sequence and carry the same
# base-completion gate as bootstrap-ai, so solo runs are safe and
# self-sufficient.
bootstrap:
	@./bootstrap/setup.sh

# AI bootstrap; TOOLS="pi claude" composes the named per-tool flows in
# one setup.sh run with no prompts. An explicitly empty TOOLS refuses at
# setup.sh's argument check instead of silently falling back to the
# prompt flow; omit TOOLS for the interactive selection, whose
# non-interactive default is no at every prompt.
bootstrap-ai:
	@./bootstrap/setup.sh --ai$(if $(filter command line environment,$(origin TOOLS)), --tools='$(TOOLS)')

install-opencode:
	@./bootstrap/setup.sh --ai --tool=opencode

install-claude:
	@./bootstrap/setup.sh --ai --tool=claude

install-pi:
	@./bootstrap/setup.sh --ai --tool=pi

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

# The AI image layers the AI phase over the tagged base image, so the
# base build runs first and the two images share layers. A raw docker
# build of the second stage without the base image present fails in
# docker's own pull error; make build-ai is the supported entry point.
build-ai: build
	docker build -t $(CONTAINER):ai --no-cache -f bootstrap/Dockerfile .

run-ai:
	docker run -it --rm -v .:/root/$(CURRENT_DIR) -w /root/$(CURRENT_DIR) $(CONTAINER):ai

# Designated scratch for verifier dispatches: the only host path a verify
# container may write. Unique per make invocation so concurrent verifier
# dispatches never share a scratch dir; evaluated once at parse time so
# the mkdir and the docker mount bind the same directory. Override to
# relocate the family.
ifeq ($(origin FLEET_VERIFY_SCRATCH),undefined)
FLEET_VERIFY_SCRATCH := /tmp/llm/fleet-verify-$(shell date +%s%N)
endif

# A linked worktree's .git file points at the main .git by absolute path, so
# git inside the container resolves only when the common dir exists at that
# same path. A main checkout carries .git inside the repo mount and needs no
# extra mount.
GIT_COMMON_DIR := $(shell git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
ifeq ($(GIT_COMMON_DIR),$(CURDIR)/.git)
DOCKER_WORKTREE_GIT_MOUNT :=
else ifneq ($(GIT_COMMON_DIR),)
DOCKER_WORKTREE_GIT_MOUNT := -v $(GIT_COMMON_DIR):$(GIT_COMMON_DIR):ro
else
DOCKER_WORKTREE_GIT_MOUNT :=
endif

# Containerized verification entry for verifier subagent dispatches. The
# payload runs inside base_dev: the repo mounts read-only, the network is
# off, and writes are bounded to the designated scratch, so recipe code
# cannot mutate the repo or the host and cannot reach remote endpoints.
# The suite's exit code survives both cleanups: the in-container trailing
# rm removes the run's root-owned scratch files, which the host user could
# not delete, and the host-side wrapper then rmdirs the run's scratch dir,
# which succeeds only when that cleanup emptied it, so remnants stay
# behind. The verifier's permission-layer allowlist stays as
# defense-in-depth.
verify:
	@docker image inspect $(CONTAINER):ai >/dev/null 2>&1 \
		|| { echo "ERROR: image $(CONTAINER):ai not found; run 'make build-ai' first" >&2; exit 1; }
	@mkdir -p $(FLEET_VERIFY_SCRATCH)
	@echo "Running the container verification suite (repo read-only, network off)..."
	docker run --rm --network none -v $(CURDIR):/root/dotfiles:ro -v $(TASKS_STORE):/root/tasks:ro $(DOCKER_WORKTREE_GIT_MOUNT) -v $(FLEET_VERIFY_SCRATCH):/scratch -e TMPDIR=/scratch -w /root/dotfiles $(CONTAINER):ai sh -c 'make verify-inner; rc=$$?; rm -rf /scratch/* /scratch/.[!.]* /scratch/..?* 2>/dev/null; exit $$rc'; status=$$?; rmdir $(FLEET_VERIFY_SCRATCH) 2>/dev/null; exit $$status

# ── Testing ───────────────────────────────────────────────────────────────────

# Discover expected rules and skills from the source directories automatically
EXPECTED_RULES := $(notdir $(wildcard opencode/.config/opencode/rules/*.md))
EXPECTED_SKILLS := $(foreach d,$(wildcard agents/.agents/skills/*),$(notdir $(d)))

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

# Corpus gates that ride every suite target (the 10-3 gate-list gap):
# a landing gate list can cherry-pick suites and skip the corpus
# checks (10-3 never ran lint-corpus; advisor.md landed 99 lines
# against the 95 budget), so the gates travel as prerequisites of
# every suite target a gate list can name instead of only these
# aggregates. Make runs a prerequisite once per invocation, so a full
# make test pays the gates once. The census checks (INVENTORY counts
# and membership) ride inside lint-corpus; the sync checks are the
# two test-sync suites. The gate targets themselves stay
# prerequisite-free so the graph stays acyclic: a gate list naming any
# test target then meets all three gates, because a target that is not
# a gate carries them and a target that is one is a gate. The wiring
# pin is test-gate-wiring.
CORPUS_GATES := lint-corpus test-agents-md test-pi-agents

# Test deployment completeness, symlinks, and opencode rules loading
test: lint-corpus test-gate-wiring test-smoke test-links check-bootstrap test-rules test-task-metrics test-pi-extractor test-oc-continue test-pi-continue test-agents-md test-pi-agents test-pi test-task-storage-opencode test-task-storage-adversarial
	@echo ""
	@echo "All tests passed!"

# Full check flow: the complete test suite
check: test

# In-container suite behind make verify: the repo content checks, which
# need no network and no host deployment state. The host deployment checks
# (test-links, test-rules) stay host-only in test. The task-storage suites
# run their degradation contract (ISOLATION_ALLOW_DEGRADED=1: the
# container has no bwrap, no node, and no opencode), so enforced labels
# come only from full-mode host runs. The prerequisite chain
# is the per-suite exit-gating loop itself: each suite target runs its own
# runner script and make stops at the first nonzero exit, so no aggregate
# exit code can mask an individual suite failure (the coding standards'
# Test Suite Invocation rule).
verify-inner: export ISOLATION_ALLOW_DEGRADED := 1
verify-inner: lint-corpus test-gate-wiring test-smoke check-bootstrap test-task-metrics test-task-access-drift test-task-access-replay test-task-access-tierb test-pi-extractor test-oc-continue test-pi-continue test-agents-md test-pi-agents test-pi test-task-storage-opencode test-task-storage-adversarial
	@echo ""
	@echo "Running the tasks-store suites through the container mount..."
	@bash /root/tasks/tests/tasks/test-tasks.sh
	@bash /root/tasks/tests/tasks/test-tasks-hazard.sh
	@echo ""
	@echo "Container verification suite passed!"

# AI deployment markers: an agents tree or any deployed helper link (the
# AI_HELPERS derivation) means the machine opted into the AI phase at
# some point. When both are absent, test-links scopes the completeness
# walk to exactly the packages stow-base deploys, so a base-only machine
# passes its own verifier; otherwise the full walk runs. Overridable on
# the command line so the split test can pin both branches.
AI_DEPLOYED := $(shell [ -e "$(HOME)/.agents" ] && echo 1 || for h in $(AI_HELPERS); do if [ -e "$(HOME)/.local/bin/$$h" ]; then echo 1; break; fi; done)
TEST_LINK_PACKAGES := $(if $(AI_DEPLOYED),$(STOW_PACKAGES),$(BASE_PACKAGES))

# Test deployment completeness and that all expected symlinks exist
test-links: $(CORPUS_GATES)
	$(call check_deploy_completeness,$(TEST_LINK_PACKAGES))
	@echo "Testing opencode symlinks..."
ifneq ($(OPENCODE_PRESENT),)
	@echo "  Checking rules directory exists..."
	@test -d $(OPENCODE_RULES) || (echo "FAIL: $(OPENCODE_RULES) directory missing" && exit 1)
	@echo "  Checking rules files..."
	@for file in $(EXPECTED_RULES); do \
		test -L $(OPENCODE_RULES)/$$file || { echo "FAIL: $$file symlink missing"; exit 1; }; \
		echo "    $$file OK"; \
	done
	@echo "  Checking opencode config symlinks..."
	@for file in opencode.json cli.json; do \
		test -L $(OPENCODE_CONFIG)/$$file || { echo "FAIL: $$file symlink missing"; exit 1; }; \
		echo "    $$file OK"; \
	done
	@echo "  Checking opencode plugin deployment..."
	@test -L $(OPENCODE_CONFIG)/plugin/task-storage-guard.ts || { echo "FAIL: task-storage-guard.ts plugin symlink missing (run 'make stow')"; exit 1; }
	@resolved=$$(readlink -f $(OPENCODE_CONFIG)/plugin/task-storage-guard.ts) && test -f "$$resolved" || { echo "FAIL: task-storage-guard.ts plugin symlink does not resolve to a real file (dangling)"; exit 1; }
	@echo "    task-storage-guard.ts OK"
else
	@echo "  Skipping opencode checks (opencode not installed)"
endif
	@echo "  Checking skills..."
	@for skill in $(EXPECTED_SKILLS); do \
		test -f $(STOW_TARGET)/.agents/skills/$$skill/SKILL.md || { echo "FAIL: $$skill skill missing"; exit 1; }; \
		echo "    $$skill OK"; \
	done
ifneq ($(CLAUDE_PRESENT),)
	@test -d $(STOW_TARGET)/.claude/skills || (echo "FAIL: ~/.claude/skills link missing" && exit 1)
	@echo "    ~/.claude/skills OK"
else
	@echo "  Skipping claudecode checks (claude not installed)"
endif
	@echo "  Checking shared AGENTS.md link..."
	@if [ -e $(STOW_TARGET)/.claude/CLAUDE.md ] || [ -L $(STOW_TARGET)/.claude/CLAUDE.md ]; then \
		actual=$$(readlink -f $(STOW_TARGET)/.claude/CLAUDE.md) || \
			{ echo "FAIL: ~/.claude/CLAUDE.md cannot resolve (dangling link or wrong checkout depth)" && exit 1; }; \
		expected=$$(readlink -f $(STOW_TARGET)/.pi/agent/AGENTS.md) || \
			{ echo "FAIL: ~/.pi/agent/AGENTS.md missing; run 'make sync-agents-md'" && exit 1; }; \
		if [ "$$actual" != "$$expected" ]; then \
			echo "FAIL: ~/.claude/CLAUDE.md resolves to $$actual, expected $$expected"; \
			exit 1; \
		fi; \
		echo "    ~/.claude/CLAUDE.md -> ~/.pi/agent/AGENTS.md OK"; \
	else \
		echo "    Skipping ~/.claude/CLAUDE.md (not deployed)"; \
	fi
	@echo "Symlink tests passed!"

# Test that opencode loads all rules files correctly
test-rules: $(CORPUS_GATES)
	@echo "Testing opencode rules loading..."
ifneq ($(OPENCODE_PRESENT),)
	@echo "  Running opencode to verify rules are loaded..."
	@set -e; \
	gateway_url=$$(python3 -c "import json; print(json.load(open('opencode/.config/opencode/opencode.json'))['providers']['thoai-local']['settings']['baseURL'])" 2>/dev/null) || \
		{ echo "FAIL: cannot extract thoai-local baseURL from opencode/.config/opencode/opencode.json"; exit 1; }; \
	case "$$gateway_url" in \
		http://*|https://*) ;; \
		*) echo "FAIL: could not extract model gateway baseURL from opencode.json"; exit 1 ;; \
	esac; \
	if ! command -v curl >/dev/null 2>&1; then \
		echo "  Skipping opencode rules check (curl unavailable to probe model gateway)"; \
		exit 0; \
	fi; \
	if ! curl -s -o /dev/null --connect-timeout 5 --max-time 10 "$$gateway_url"; then \
		echo "  Skipping opencode rules check (model gateway $$gateway_url unreachable)"; \
		exit 0; \
	fi; \
	echo "  Model gateway $$gateway_url reachable, running pinned model test..."; \
	opencode run --auto --model thoai-local/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF:Q4_K_M "List the rules files you have loaded and the skills available to you. Just names, one per line." 2>&1 | \
		tee /tmp/llm-rules-test.txt >/dev/null; \
	grep -qiE "(^|[^[:alpha:]])core\.md|coding-standards|execution-standards" /tmp/llm-rules-test.txt || \
		(echo "FAIL: Rules files not detected in response (expected coding-standards.md, core.md, or execution-standards.md). Output:" && cat /tmp/llm-rules-test.txt && exit 1); \
	grep -qiE "delegation|git-protocol|task-files" /tmp/llm-rules-test.txt || \
		(echo "FAIL: Skills not detected in response (expected delegation, git-protocol, or task-files). Output:" && cat /tmp/llm-rules-test.txt && exit 1); \
	echo "  Rules loading confirmed!"; \
	echo "Rules test passed!"
else
	@echo "  Skipping rules test (opencode not installed)"
endif

# Mechanical corpus lint: dashes, links, headings, INVENTORY sync, budgets
lint-corpus:
	@echo "Linting the corpus..."
	@bash tests/corpus/lint-corpus.sh

# Wiring pin for the corpus gates (the 10-3 gate-list gap): proves
# every suite target a landing gate list can name executes the full
# corpus gate set, so a gate-list omission still meets the gates.
test-gate-wiring: $(CORPUS_GATES)
	@echo "Testing the corpus gate wiring pin..."
	@bash tests/corpus/test-gate-wiring.sh

# Smoke-harness validate mode: hermetic scenario shape, registry, fixture,
# and grader checks for the manager routing smoke set (no model calls;
# the live runner tests/smoke/run-smoke.sh is explicit-invocation only).
test-smoke: $(CORPUS_GATES)
	@echo "Testing the smoke harness instrument..."
	@bash tests/smoke/run-smoke.sh --validate

# The tasks board tool suites live in the tasks store since MOVE-3-1;
# their gates are that repo's Makefile targets, and the dotfiles-side
# binary and harness resolve through the repo-side relative symlinks.
# Those links resolve only at the main checkout (the depths are
# main-tree-relative), so from a linked worktree the repo paths dangle
# by design and the store-side verification runs from the main tree or
# in-container through the verify store mount.

# Task-access drift check (ORCH-4-9-1, Tier A): green on the empty
# migrated-surfaces list at landing, red on every planted failure fixture;
# ORCH-4-9-2 and ORCH-4-9-3 extend the list per migration stage.
test-task-access-drift: $(CORPUS_GATES)
	@echo "Testing task-access drift check..."
	@bash tests/task-access/test-drift.sh

# Command-sufficiency replay (ORCH-4-9-1, Tier A): each role's authorized
# command set replayed against a seeded TASKS_DIR fixture board under PATH
# shims refusing direct .tasks arguments.
test-task-access-replay: $(CORPUS_GATES)
	@echo "Testing task-access command-sufficiency replay..."
	@bash tests/task-access/test-replay.sh

# The opencode task-storage enforcement suite (ORCH-4-10-3; ORCH-4-10-4
# wired it into make test and verify-inner). Sections 1-4 are hermetic
# service units; the e2e section drives real opencode sessions (LLM
# calls on the fleet worker model) and is announced as skipped under
# ISOLATION_ALLOW_DEGRADED=1 when opencode is missing, failing loudly
# otherwise.
test-task-storage-opencode: export PATH := $(CURDIR)/agents/.local/bin:$(PATH)
test-task-storage-opencode: $(CORPUS_GATES)
	@echo "Testing opencode task-storage enforcement..."
	@bash tests/task-storage-isolation/test-opencode-enforcement.sh

# The adversarial bypass suite (ORCH-4-10-4), opencode column: the
# landed BrokerService through the real bridge client. The pi column
# moved with the extensions to ThoDHa/pi (PIRELOC-1) and runs there.
# With ISOLATION_ALLOW_DEGRADED=1 the bwrap-dependent sections announce
# as skipped and the suite gates on what ran.
test-task-storage-adversarial: export PATH := $(CURDIR)/agents/.local/bin:$(PATH)
test-task-storage-adversarial: $(CORPUS_GATES)
	@echo "Testing the task-storage adversarial bypass suite..."
	@bash tests/task-storage-isolation/run-adversarial.sh

# Tier-B fixture harness skeleton (ORCH-4-9-1): per-role dispatch configs
# validated by an ordered-rule evaluator plus the transcript audit; the
# representative executions themselves are ORCH-4-9-4's.
test-task-access-tierb: $(CORPUS_GATES)
	@echo "Testing task-access Tier-B fixture skeleton..."
	@bash tests/task-access/test-tier-b.sh

# Test the oc-continue runner (budgets, retention, follow, flag contract)
test-oc-continue: $(CORPUS_GATES)
	@echo "Testing oc-continue runner..."
	@bash tests/oc-continue/test-oc-continue.sh

# Test the pi-continue runner (quota-riding supervisor: attach-only
# sessions, marker protocol, hermetic fake pi)
test-pi-continue: $(CORPUS_GATES)
	@echo "Testing pi-continue runner..."
	@bash tests/pi-continue/test-pi-continue.sh

# Test the versioned metrics ledger contract (schema, validator, fixtures)
test-task-metrics: $(CORPUS_GATES)
	@echo "Testing task-metrics ledger contract..."
	@bash tests/task-metrics/test-task-metrics.sh

# Test the pi extractor (task-metrics pi) against the hermetic fixture store
# and the ledger validator
test-pi-extractor: $(CORPUS_GATES)
	@echo "Testing task-metrics pi extractor..."
	@bash tests/task-metrics/test-pi-extractor.sh

# Test that the generated pi AGENTS.md matches a fresh generation of the rules
test-agents-md:
	@echo "Testing pi AGENTS.md sync (~/.pi/agent/AGENTS.md vs opencode rules)..."
	@bash tests/agents-md/test-sync.sh

# Test that the generated pi agents match a fresh compilation of the fleet
test-pi-agents:
	@echo "Testing pi agents sync (generated files vs opencode fleet)..."
	@bash tests/pi-agents/test-sync.sh

# Fleet manager source and its digest pin (see pin-manager-body; the digest
# must match the single digest home tests/lib/body-digest.sh)
FLEET_MANAGER_MD := opencode/.config/opencode/agents/manager.md
MANAGER_BODY_PIN := tests/pi-agents/manager-body.sha256

# Regenerate the manager body digest pin through the single digest home
# (tests/lib/body-digest.sh, shared with the sync suites). Refuses to
# write a vacuous pin: a missing fleet manager.md, a digest pipeline that
# produced nothing, or an empty body (an unclosed frontmatter extracts no
# lines, and empty input hashes to the well-known empty digest) each fail
# loudly instead of pinning, which would leave the sync guard dying
# vacuously after the next re-pin.
pin-manager-body:
	@test -f $(FLEET_MANAGER_MD) || { echo "ERROR: $(FLEET_MANAGER_MD) not found; nothing to pin" >&2; exit 1; }; \
	digest=$$(bash tests/lib/body-digest.sh $(FLEET_MANAGER_MD)) || \
		{ echo "ERROR: hashing the $(FLEET_MANAGER_MD) body failed" >&2; exit 1; }; \
	[ -n "$$digest" ] || { echo "ERROR: body extraction from $(FLEET_MANAGER_MD) produced no digest" >&2; exit 1; }; \
	empty_digest=$$(printf '' | sha256sum | cut -d' ' -f1) || \
		{ echo "ERROR: computing the empty-input reference digest failed" >&2; exit 1; }; \
	if [ "$$digest" = "$$empty_digest" ]; then \
		echo "ERROR: $(FLEET_MANAGER_MD) body is empty (digest $$digest matches empty input);" >&2; \
		echo "  the frontmatter is probably missing or never closes with a second ---. Fix the file, then rerun." >&2; \
		exit 1; \
	fi; \
	printf '# sha256 of the fleet manager body (everything below the frontmatter closing ---); refresh: make pin-manager-body\n' > $(MANAGER_BODY_PIN); \
	printf '%s\n' "$$digest" >> $(MANAGER_BODY_PIN); \
	echo "Pinned the $(FLEET_MANAGER_MD) body digest to $(MANAGER_BODY_PIN)"

# Test the pi integration contract: setup.sh's pi functions and gates,
# the .zshrc session-dir export, and the seed config repo's whitelist
# and pre-commit secrets guard against a local fixture replica. Hermetic:
# the feed and the pi binary are faked on PATH, and the ThoDHa/pi origin
# is probed only when the network is reachable, so the suite runs green
# network-off (verify-inner) with the origin section announced as skipped.
test-pi: $(CORPUS_GATES)
	@echo "Testing the pi integration contract..."
	@bash tests/pi/test-pi.sh

# Help
help:
	@echo "Dotfiles Management"
	@echo "==================="
	@echo ""
	@echo "Setup Commands:"
	@echo "  make install     - Symlink all configs"
	@echo "  make bootstrap   - Base development environment (no AI installs)"
	@echo "  make bootstrap-ai - Add/update AI tools and configs (TOOLS=\"pi claude\" selects tools explicitly, no prompts)"
	@echo "  make status      - Report the live deployment state (base stamp, AI markers, tools, package links)"
	@echo "  make install-opencode - Install opencode + config (base stamp required)"
	@echo "  make install-claude   - Install Claude Code + config (base stamp required)"
	@echo "  make install-pi       - Install the pi coding agent (base stamp required)"
	@echo "  make stow-base   - Link only base configs"
	@echo "  make print-VAR   - Print a bootstrap phase declaration (e.g. make print-BASE_PACKAGES)"
	@echo "  make check-bootstrap - Check bootstrap phase isolation"
	@echo "  make uninstall   - Remove all symlinks"
	@echo ""
	@echo "Stow Commands:"
	@echo "  make stow        - Symlink ALL applicable packages at once (the whole deployment; phase-scoped alternatives: make stow-base, make bootstrap-ai)"
	@echo "  make unstow      - Remove stow symlinks"
	@echo "  make restow      - Update symlinks (unstow + stow)"
	@echo "  make dry-run     - Preview what would be stowed"
	@echo "  make clean-stow  - Remove conflicting files before stowing"
	@echo "  make readopt     - Re-adopt opencode.json/cli.json after a runtime rewrite"
	@echo "  make stow-PKG    - Stow a single package   (e.g., make stow-shell)"
	@echo "  make unstow-PKG  - Unstow a single package (e.g., make unstow-shell)"
	@echo "  make restow-PKG  - Restow a single package (e.g., make restow-shell)"
	@echo ""
	@echo "Claude Code Configuration:"
	@echo "  make stow-claudecode    - Stow claudecode package (settings, shared AGENTS.md link, skills)"
	@echo "  make unstow-claudecode  - Unstow claudecode package"
	@echo ""
	@echo "pi Agents:"
	@echo "  make sync-pi-agents     - Compile ~/.pi/agent/agents from the opencode fleet"
	@echo "  make sync-agents-md     - Generate ~/.pi/agent/AGENTS.md from the opencode rules"
	@echo "  make pin-manager-body   - Regenerate the manager body digest pin (rejects missing or empty body)"
	@echo ""
	@echo "Testing:"
	@echo "  make test        - Run all tests (corpus lint + symlinks + rules + tasks + oc-continue + pi-continue + pi)"
	@echo "  make check       - Alias for make test"
	@echo "  make lint-corpus - Mechanical corpus lint (dashes, links, INVENTORY sync)"
	@echo "  make test-gate-wiring - Prove every suite target carries the corpus gates (wiring pin)"
	@echo "  make verify      - Container verification suite (verifier dispatches)"
	@echo "  make test-links  - Verify stow deployment completeness and symlinks"
	@echo "  make test-rules  - Verify opencode loads all rules files"
	@echo "  make test-oc-continue - Verify the oc-continue runner"
	@echo "  make test-pi-continue - Verify the pi-continue runner (quota-riding supervisor)"
	@echo "  make test-agents-md - Verify ~/.pi/agent/AGENTS.md matches a fresh generation of the opencode rules"
	@echo "  make test-pi-agents - Verify ~/.pi/agent/agents matches a fresh compilation of the fleet"
	@echo "  make test-pi     - Verify the pi integration contract (feed parsers, gates, seed repo guard)"
	@echo "  make test-smoke  - Validate the smoke harness instrument (scenarios, registry, grader self-test)"
	@echo "  make test-task-storage-opencode - Verify the opencode task-storage enforcement suite"
	@echo "  make test-task-storage-adversarial - Verify the adversarial bypass suite (opencode column)"
	@echo ""
	@echo "Available stow packages: $(STOW_PACKAGES_ALL)"
	@echo "opencode/claudecode are stowed only when the tool is installed"
	@echo "(override with FORCE_OPENCODE=1 / FORCE_CLAUDECODE=1)"
	@echo ""
	@echo "Docker Commands:"
	@echo "  make build       - Build the dev container"
	@echo "  make run         - Run the dev container"
	@echo "  make build-ai    - Build the AI image over the base image (runs make build first)"
	@echo "  make run-ai      - Run the AI-enabled dev container"
