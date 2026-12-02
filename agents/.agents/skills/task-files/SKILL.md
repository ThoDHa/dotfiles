---
name: task-files
description: "Task file protocol covering the central task store, dashboard board, task IDs, child task files, checkpoint slicing, the agent reports namespace, and the tasks CLI. Use ONLY when the user explicitly requests task files, a task board or dashboard, in-depth documentation of work such as full reports, activates Manager Mode (a loading trigger only: the activation never creates task files, it triggers only the Large Task Offer gate), or themselves mentions dashboard.md or the task store. The mere presence of a board (a `.tasksrc` config, a registry entry, or a derivation resolving to a store slice, or a legacy local `.tasks/` directory that `tasks init` no longer creates) in the project or in tool output does NOT activate this skill."
---

> Manager Mode mechanics are defined in the `delegation` skill. Load it when Manager Mode activates.

# Task File Protocol

## Scope

This specification defines requirements for creating and managing task files during complex operations, in both Manager Mode (Delegating) and Manager Mode (Solo).

### Tone and Voice Policy

- All sections follow the `core` rule's Formal Output Standards: professional, formal tone, no character voice.
- Exception: agent-authored content in the report flow records agent output verbatim, regardless of tone: the agent's digest line in its Work Log entry ([Agent Report Entries](#agent-report-entries)) and the linked report file under `reports/` ([Reports Namespace](#reports-namespace)).

---

## Creation Rules

### Creation Triggers

Task files MUST be created ONLY when:

- User explicitly requests task file creation or planning documentation
- User requests in-depth documentation of work performed, findings, or decisions (e.g., "full report", "document your findings", "write up what you found")
- User explicitly confirms task file tracking after being offered for a large task per [Large Task Offer](#large-task-offer)

Casual summary requests ("summarize", "quick recap") do NOT trigger task file creation.

Manager Mode activation is a loading trigger, not a creation trigger: activating it, explicitly or by choosing parallel delegation or worktree execution at the Task Complexity Protocol prompt, loads this protocol and triggers only the offer of task-file tracking per the [Large Task Offer](#large-task-offer) gate, never silent creation, so an activation on a task below the gate's threshold promises no offer; task files are created only on the user's explicit confirmation.

### Creation Prohibition

Task files MUST NOT be created proactively without user request. Standard todo tracking via TodoWrite is sufficient for most operations.

### Board Presence Is Not Activation

A project has a board when its `.tasksrc` config, its registry entry, or its derivation resolves a store slice; the resolving mapping, the slice, or a legacy local `.tasks/` directory (inert residue from prior sessions or other work: `tasks init` scaffolds store slices only) does NOT activate this protocol. Implementations MUST NOT load this skill, create task files, or update the dashboard merely because a board resolves or board artifacts appear in tool output (listings, glob results, context hints). Usage begins ONLY through the explicit triggers in [Creation Triggers](#creation-triggers); absent such a trigger, track work with TodoWrite and leave the mapped board untouched.

### Large Task Offer

When a task generates 4 or more todos, implementations MUST offer task file tracking separately from the execution approach prompt: after the user chooses Sequential, Parallel delegation, or Parallel with worktrees, ask whether to track the work in a task file, and create one ONLY on explicit confirmation. Declining task files does NOT change the chosen execution approach.

---

## Directory Structure

### Required Structure

Boards live in one central store rather than in project workspaces: the store root is `$TASKS_DEV_ROOT/tasks` (default `/home/khave/dev/tasks`), a dedicated git repository holding one flat namespace per project:

```
<dev-root>/tasks/                     # the store: its own repository
├── mapping.yaml                      # flat registry: one "name: /local/project/path" entry per namespace
└── <namespace>/                      # one slice per project (e.g. tasks/dotfiles for this repo)
    ├── dashboard.md                  # Jira-style dashboard board
    ├── current/
    │   └── PREFIX-N-YYYYMMDD-HHMM-task-description.md  # Active and recently completed task files
    ├── reports/
    │   ├── PREFIX-N-YYYYMMDD-HHMM-task-description.md/ # One directory per task file, keyed by the full filename
    │   │   └── NN-<slug>.md                      # Verbatim agent reports
    │   └── research/                             # Reserved subtree for task-file-less research deposits
    │       └── NN-<slug>.md
    └── archive/
        └── PREFIX-N-YYYYMMDD-HHMM-task-description.md  # Archived task files
```

`tasks init` lays out `dashboard.md`, `current/`, and `archive/` at the top of a namespace slice, and `reports/` appears with the first report deposit (see [Reports Namespace](#reports-namespace)); task files and reports never sit loose at the slice top: every individual task file lives in `current/` or `archive/`, and verbatim agent reports live under `reports/`. When a task is moved to the dashboard's Archive table through `tasks archive`, its file MUST be moved from `current/` into `archive/`; its reports never move. The slice is dedicated to task tracking; other artifacts (for example `.opencode/no-verify.log`) live in their own project trees, never inside the store.

### Project-to-Store Mapping

The mapping between a project and its store slice is bidirectional and explicit; derivation and legacy search survive only as fallbacks:

- **Project side.** A `.tasksrc` config file in the project root is the project's machine-local tasks configuration (gitignored, never committed): a strict flat key-value format where one `namespace: <name>` line names the project's namespace (blank lines and `#` comments allowed; the name is one flat store-slice name, letters, digits, dots, dashes, underscores, no leading dot or slash); unknown keys are tolerated forward with a warning, never fatal. The CLI reads the nearest config walking up from the invocation cwd, so one config covers every cwd inside the project and a nested project's own config shadows its parent's.
- **Store side.** The flat `mapping.yaml` registry at the store root records, one `name: /local/project/path` entry per line, where each namespace is linked locally; it is the where-is-it-linked view. When no config resolves, the CLI reverse-lookups the registry by the derived project path.
- **Derivation.** An unmapped project maps to `$TASKS_DEV_ROOT/tasks/<project>` where `<project>` is the topmost directory under the dev root with any leading dot stripped (`/home/khave/dev/.dotfiles` maps to `tasks/dotfiles`); a cwd outside the dev root falls back to the git repository root and its basename.
- **Legacy local.** A per-project `.tasks/` directory left by the pre-store `tasks init` layout no longer resolves: the legacy local-board search is retired, and the directory survives only as inert residue no board operation serves.

Resolution precedence: flag (`--dir`), then `TASKS_DIR`, then the `.tasksrc` config, then the registry reverse lookup, then an existing derived slice: the chain stands alone, and a chain that resolves nothing dies with the named no-board error (local board directories are never resolved; an explicitly pinned directory stays reachable as the board it names). An explicit mapping (config or registry) naming a slice that does not exist suppresses derived guessing rather than silently creating one, and a derived name the registry binds to a different project refuses with a named store-namespace-collision error instead of crossing boards. Only `tasks init` creates a slice, claiming the namespace a config or registry entry names and the derived namespace of a project under the dev root.

### The Store Is Its Own Repository

The store is a dedicated git repository and board history is tracked there as ordinary files. No project-level gitignore decision exists because project workspaces carry no board directory; tracking, committing, and pushing board state are store-repository concerns under the same git discipline as any other repository.

### Board Access Rides the Tasks CLI

All board access rides the `tasks` CLI invoked from the project cwd, in every session and role, the manager included: every board read goes through the CLI read projections (the everyday ones: `tasks show`, `tasks list`, `tasks reports`, `tasks lint`, `tasks doctor`, `tasks claims`, `tasks events`) and every board write through the CLI write verbs (the everyday ones: `tasks new`, `tasks set`, `tasks edit`, `tasks log`, `tasks report`, `tasks claim`, `tasks release`, `tasks archive`); both enumerations are representative rather than exhaustive, and `tasks --help` is the authoritative command inventory. Sessions MUST NOT go looking for the tasks store directory: no `ls`, `find`, glob, or path-guessing against the store root, no inspecting it with `git` or any file tool, and no reading task-storage files directly; a question the projections seem unable to serve routes to a rawer CLI read ([CLI Required and the Raw Escape Hatch](#cli-required-and-the-raw-escape-hatch)), never to the filesystem. The store layout this section documents exists so implementations understand the system, not so they can navigate it by hand: knowing the store root's location authorizes nothing.

The retained carve-outs are exceptions to this mandate, not contradictions: the research-deposit direct write and its retained direct read ([Agent Write Path](#agent-write-path), [CLI Required and the Raw Escape Hatch](#cli-required-and-the-raw-escape-hatch)) reach only the reserved `research/` subtree the CLI cannot serve yet, and the `tasks show --raw` and `tasks reports` escape hatches are CLI reads, outside store-directory access altogether. Store-repository git operations are human-owned, covered by no carve-out: sessions never git-operate the tasks store, no commit, push, or status inspection, and a session needing a store git act routes the request to the user, whose sanction or whose own hands perform it; the CLI performs no git writes, so store git discipline cannot ride a verb.

### File Naming Convention

| Component | Requirement |
|-----------|-------------|
| Pattern | `PREFIX-N-YYYYMMDD-HHMM-task-description.md` |
| Task ID | Verbatim Task ID in its canonical case (e.g. `AUTH-1`, `LRU-4-2`), so `ID` references and tab completion resolve directly to the file |
| Date/Time | 24-hour format, local time |
| Description | Kebab-case, 3-5 words maximum |
| Example | `AUTH-1-20241222-0710-api-auth-refactor.md` |

The kebab-case rule governs the **description component of the filename** only; the Task ID component keeps its canonical uppercase form. The task's human-readable **descriptive name** (the `# Task: [Descriptive Name]` title and prose references) MUST use headline / AP-style title case: capitalize the first and last word and every noun, pronoun, verb, adjective, and adverb; lowercase only articles, coordinating conjunctions, and prepositions of three letters or fewer when mid-title. The dashboard's Task cell link text is the ID-prefixed form `ID: Descriptive Name` (see [Master Index Requirements](#master-index-requirements)); only its descriptive-name component follows this title-case rule. Example: filename `AUTH-1-20241222-0710-api-auth-refactor.md`, descriptive name `Refactor the API Auth Flow`, Task cell `AUTH-1: Refactor the API Auth Flow`.

### Reports Namespace

Verbatim agent reports live as files under the board's `reports/` directory in the store slice, deposited through `tasks report`, not inline in task files:

```
<store-slice>/reports/<taskfile-basename>/<NN>-<slug>.md
```

| Component | Requirement |
|-----------|-------------|
| `<taskfile-basename>` | The task file's full filename including the `.md` extension (e.g. `AUTH-1-20241222-0710-api-auth-refactor.md`); keying by the full filename is collision-proof across tasks sharing a description |
| `NN` | Report sequence number within the task, zero-padded to two digits (`01`, `02`), assigned in deposit order |
| `<slug>` | Kebab-case slug naming the report's content (e.g. `recon`, `final-report`) |

- **Permanent.** Report files are cumulative records that only grow; [Content Preservation](#content-preservation) applies in full, and the ONLY permissible deletion is a user's explicit and specific command.
- **Never move on archive.** Reports are keyed by task filename, not by file location: when a task file moves from `current/` to `archive/`, its reports stay in place. Because `current/`, `archive/`, and `reports/` are siblings, the relative link `../reports/<taskfile-basename>/<NN>-<slug>.md` written in a task file resolves identically from both directories.
- **Exempt from task-file rules.** Report files are not task files: they carry no canonical header fields, are never registered in the dashboard, follow the layout above rather than the [File Naming Convention](#file-naming-convention), and have no lifecycle states. The rules that bind them are the layout, the [Report File Template](#report-file-template), and permanence.
- **Referenced, never inlined.** Task files reference reports only by that relative link plus a digest, per [Agent Report Entries](#agent-report-entries) and [Cross-Reference Convention](#cross-reference-convention); the link is opaque provenance, and the body is read through `tasks reports <taskfile> --include-body --json`, never by opening the linked path.
- **Recon reports.** Exploration agents deposit their findings as a `01-recon` report (slug `recon`) under the parent task's directory via the same command; child tasks then reference that report from their **Files to Review** lists, keeping reconnaissance a shared artifact instead of per-child duplication. When planning fans the breakdown out into parallel children with overlapping territory, depositing this artifact is the default, with the exceptions defined in [Triage to Ready Planning Phase](#triage-to-ready-planning-phase). A **Files to Review** entry naming a report is opaque provenance for humans: its content is read through `tasks reports <taskfile> --include-body --json`, not by opening the linked path.
- **Research deposits.** Research agents dispatched without a task file deposit under the reserved `research/` key, the sole exception to `<taskfile-basename>` keying (collision-proof because the [File Naming Convention](#file-naming-convention) reserves the leading Task ID component, so no task file can be named `research.md`): the file lands at `<store-slice>/reports/research/<NN>-<slug>.md`. `NN` is assigned in deposit order within `research/`, one past the highest existing `NN` and never reused, mirroring the `tasks report` sequence semantics so future CLI support reuses the rule unchanged. The [Report File Template](#report-file-template) applies, with the title's key segment and the **Task:** line naming the research subject in place of the task-file basename. Because `tasks report` requires a resolvable task file, the deposit is a direct file write that MUST NOT overwrite an existing file <!-- task-access-sanctioned: retained direct write until a CLI research-deposit path lands (verb map, deviation table trigger b) -->.

Each report file follows the [Report File Template](#report-file-template).

#### Report File Template

Report files MUST carry the following fixed sections, in this order; additional sections MAY follow them:

```markdown
# Report: [Task ID or task file basename]: [slug]

**From:** [Agent/ally name]
**Date:** YYYY-MM-DD HH:MM
**Task:** [Basename of the task file this report belongs to]

## Findings

[Objective findings: what was examined, observed, measured]

## Decisions

[Choices made during the work and the reasoning; "none" when empty]

## Blocks

[Obstacles, open questions, needs beyond assigned territory; "none" when empty]

## Next

[Recommended or taken next steps; "none" when empty]
```

`Findings` MUST carry substantive content; the other three sections MUST be present even when their content is only "none".

---

## Master Index Requirements

### Master Index Location

The master index MUST be located at the board's `dashboard.md` in the store slice (`<store-slice>/dashboard.md`), rebuilt only by `tasks render`, never hand-edited.

### Master Index Template

```markdown
# Task Board Dashboard

*Jira-style task management board. Auto-updated when task statuses change.*

## Triage

| Task | Priority | Created | Updated |
|------|----------|---------|---------|

## Ready

| Task | Priority | Created | Updated |
|------|----------|---------|---------|

## In Progress

| Task | Progress | Updated | Priority |
|------|----------|---------|----------|
| [AUTH-1: Task Name](./current/AUTH-1-20241222-0710-task-name.md) | 45% | 2024-12-31 19:45 | High |

**Note:** Details of what was done and what remains live in the task file itself, not on the board.

## Blocked/Cancelled

| Task | Status | Created | Updated |
|------|--------|---------|---------|

## Completed

| Task | Completed | Duration |
|------|-----------|----------|

## Archive

| Task | Completed | Duration |
|------|-----------|----------|

---

*Last updated: YYYY-MM-DD HH:MM - Auto-updated when task status changes*
```

Cell rules:

- In every lane, the `Task` cell MUST be a markdown link whose text follows the `ID: Descriptive Name` form: the ID is the filename's leading Task ID component (e.g. `AUTH-1`), and the descriptive name is the task's `# Task:` title, filename-derived when the title is missing, in title case per [File Naming Convention](#file-naming-convention). When the filename carries no leading Task ID component, the text falls back to the bare descriptive name. The target is `./current/<file>.md` while active or `./archive/<file>.md` once archived.
- In Triage, Ready, and Blocked/Cancelled tables, `Created` and `Updated` MUST each hold only a `YYYY-MM-DD HH:MM` timestamp, drawn from the task file's **Created** and **Updated** header fields. `Created` is set once and MUST NOT change; `Updated` moves with every change, so a waiting task's age stays visible. Use `N/A` when no creation timestamp is derivable.
- In Progress: `Progress` MUST be only a completion percentage (`10%`, `45%`), never a summary or status phrase. The at-a-glance summary lives in the task file's [Latest Update field](#latest-update-field).
- Completed/Archive: `Duration` MUST be only an elapsed time value (`3h 20m`, `2d 4h`, `45m`) or `N/A`. It is the wall-clock span from the first Work Log entry anchor to the last, the exact span the CLI derives at closure, and it includes Blocked periods and idle waits; only the anchors bound it. Never a date, description, or placeholder like `-` or `TBD`.

### Index Maintenance

The master index and individual task files MUST remain synchronized at all times: a modification is complete ONLY when the dashboard reflects it, and status changes MUST update both the task file and the dashboard in the same operation.

| When This Happens | You MUST Do This Immediately |
|-------------------|------------------------------|
| New task file created | Add entry to appropriate dashboard table (Triage/Ready/In Progress) |
| Task status changes | Move task between dashboard tables + update task file status |
| Task file modified | Update "Updated" column in dashboard to current timestamp |
| Work progresses | Update progress percentage in dashboard (if In Progress) |
| Task completed | Move to Completed table + populate "Completed" and "Duration" columns |
| Task blocked/cancelled | Move to Blocked/Cancelled table + record the reason prominently in the task file (not the dashboard) |
| Any task file write | Update dashboard "Last updated" timestamp |

These direct edits assume a single writer; when concurrent sessions are possible they are superseded by [Concurrency and Multi-Session Safety](#concurrency-and-multi-session-safety).

---

## Concurrency and Multi-Session Safety

This section applies ONLY when two or more sessions may operate on the same board (one store slice) concurrently through the tasks CLI's serialized write verbs (`tasks render`, `tasks claim`, `tasks edit`); in the single-session case the serialized-edit rules above stand and this section does not apply. When applicable, it governs and supersedes conflicting in-place-edit instructions.

Sessions do not share memory, and every session rewrites `dashboard.md` on each state change, so naive concurrent edits produce lost updates. Two hazards exist: shared-aggregate contention (many sessions writing the single board) and same-task contention (two sessions claiming one task file). Every shared mutable file MUST have exactly one writer at any instant, enforced structurally:

### Derived Dashboard with Serialized Mutation

1. **Task files are the source of truth.** The dashboard MUST be fully reconstructable from the task files' canonical header fields (**Status**, **Priority**, **Progress**, **Created**, **Updated**, **Completed**, **Duration**; location distinguishes Completed from Archive). No state may exist only on the board.
2. **No direct edits.** Sessions MUST NOT edit `dashboard.md` in place; every change is a regeneration from the task files.
3. **Serialized regeneration.** Each regeneration holds the exclusive advisory lock (e.g., `flock` on the board's lock file, `.lock` in the store slice) that every CLI write verb (`tasks render` above all) takes for its read-and-write span, then releases it. Regeneration is an idempotent full rebuild, so concurrent sessions serialize harmlessly. The lock file is a transient artifact, exempt from task-file rules.
4. **Process-held, never agent-held.** The lock MUST be held by the regenerating process for the single rebuild command (milliseconds) and released on process exit, including abnormal exit. Implementations MUST NOT hold the lock across LLM tool calls, model turns, or agent reasoning; an agent-held lock deadlocks other sessions when a session is abandoned.

### Atomic Task Claiming

A session MUST claim a task before beginning work on it, atomically:

- The task file carries an **Owner** header field identifying the holding session (a human-readable mirror, not the gate itself).
- The claim gate MUST be atomic on the local filesystem: `tasks claim` implements it as an exclusive-create (`O_EXCL`) of the board's `current/<taskfile>.claim` sidecar in the store slice, whose contents record the owning session and a fresh generation token. The kernel guarantees exactly one winner; losers observe the claim and MUST NOT proceed (select other work or defer). The winner writes its identifier into **Owner**. The sidecar is a transient artifact, exempt from task-file rules.
- **Session identity.** The sidecar's owner is the calling session's identity: the `TASKS_SESSION` value when set, otherwise the per-process `hostname-pid` fallback. A harness whose every CLI invocation is a fresh process MUST NOT rely on the fallback: each invocation gets a different pid, so no later invocation matches the recorded owner and no heartbeat ever refreshes; `tasks claim` prints a stderr warning naming `TASKS_SESSION` when neither it nor `--owner` is set, and the claim still succeeds. Harness integrations SHOULD export one stable `TASKS_SESSION` per session (an interactive-shell export the session's children inherit is the standard shape), so one session's every invocation shares one owner id and its checkpoints refresh silently, while distinct sessions stay distinct owners.
- **Tokened release and recovery.** Every release arm (`tasks release`, `tasks close`, a terminal `tasks set`) requires the claim's current generation token: a tokenless release refuses even under the recorded owner's identity, because identity strings replay (pid reuse, a duplicated `TASKS_SESSION`). Presenting the token the claim or reclaim printed completes the release from any session, the sanctioned cross-process completion of recovery: a manager reclaims with `tasks reclaim --owner <stable-id>`, then the caller holding the freshly issued token finishes the release or close without sidecar surgery. A stale (pre-reclaim) token refuses on the ABA guard before any identity verdict, and a lost token routes through manager reclaim.
- Ownership MUST be released when the session finishes or is known to have exited (removes the sidecar, clears **Owner**), so abandoned claims do not strand work. Staleness detection MAY reclaim sidecars by timestamp.

### Serialized Task-File Body Edits

The manager's edits to task-file body prose are writer operations like any other and MUST go through `tasks edit <taskfile> --section <heading> [--append] [<file>|-]`, so the edit, the **Updated** refresh, and the dashboard render land as one serialized operation under the same board lock as `log` and `report`. The channel covers the full planning pass without hand edits: a section the [Task File Template](#task-file-template) defines but the file does not yet carry (the fresh-scaffold case, where only Table of Contents, Objective, Success Criteria, Work Log, and Execution Log exist) is created by naming it, landing at its canonical template slot, and the template's nested subsections (`### Decision Log` inside `## Technical Approach`, `### Task PREFIX-N-N` entries inside `## Task Breakdown`) are writable because body headings strictly deeper than the section's own level are accepted; headings at or above that level remain refused as boundary injections. Sections outside the template are still unknown and refused.

Direct edit-tool writes to a task-file body are barred for every writer: body prose reaches the file only through `tasks edit <taskfile> --section <heading> [--append] [<file>|-]`, which serializes the edit, the **Updated** refresh, and the dashboard render under the same board lock as `tasks log` and `tasks report`. The channel covers free-form planning prose (Objective, Success Criteria, Technical Approach, and the like) exactly as it covers every other template section, so the old no-dedicated-channel rationale for direct writes is closed; Work Log appends, report deposits, and canonical header fields keep their own channels (`tasks log`, `tasks report`, `tasks set`). No writer races another writer by hand: a hand write bypasses the lock the channels hold, so the race would be a lost update, and the channels are the only paths.

The planner's planning-section writes ride the same `tasks edit` channel, defined once in the [Agent Write Path](#agent-write-path)'s planner channel, which applies while its own planning dispatch is in flight.

Replace mode reconciles with [Content Preservation](#content-preservation) the same way the [Latest Update field](#latest-update-field) does: the one sanctioned class, its planning-prose bound, and the append-only rule for cumulative sections live there.

### External Tooling Dependency

Concurrent operation requires a mutation tool performing the lock-rebuild-release cycle (`tasks render`) and the atomic claim (`tasks claim`). Until such a tool exists, implementations MUST NOT run multiple sessions concurrently against one board and MUST fall back to single-session operation.

In this environment the tool is the `tasks` command (on `PATH` at `~/.local/bin/tasks`):

- `tasks init` scaffolds the board (dashboard, `current/`, `archive/`) at its resolved location; unpinned init inside a project under the dev root initializes the project's central-store slice at `$TASKS_DEV_ROOT/tasks/<namespace>`, the namespace claimed from the `.tasksrc` config, the registry, or derivation with the collision check applied, and no local directory is created beside the project; when nothing resolves, init refuses with the named no-board error instead of scaffolding anything (the legacy local-board scaffold is retired)
- `tasks render` rebuilds `dashboard.md` under a `flock` on the board's lock file (`.lock` in the store slice); the derived `Last updated` is the newest **Updated** timestamp among tasks, not wall-clock time
- `tasks claim <taskfile>` / `tasks release <taskfile>` perform the `O_EXCL` claim (writing **Owner**) and its reverse, then render
- `tasks set <taskfile> Key=Value...` updates canonical header fields (refreshing **Updated**) and renders; unknown keys are rejected with exit 1 before any write, an empty value (`Key=`) deletes the field instead of writing an empty line (except `Updated=`, which refreshes the timestamp rather than deleting the field the dashboard depends on), and **Status Reason** is coupled to **Status**: a Blocked/Cancelled status requires a non-empty reason (same call or already on the file), leaving those states drops it automatically, and a non-empty reason paired with any other status is refused; the CLI-owned header fields take no direct writes (**Created**, **Updated**, **Completed**, **Duration**, and **Latest Update** are stamped only by the CLI's own operations, **Owner** is claim-owned through `tasks claim` / `tasks release`, and terminal closure refuses with a redirect: **Status=Completed** must go through `tasks close` and **Status=Cancelled** through `tasks close --cancelled`), so neither terminal status carries hand-derived closure data
- `tasks close <taskfile> [--cancelled]` performs the terminal closure in one locked write, then renders: plain close sets **Status: Completed**, **Completed** from the CLI clock, the elapsed **Duration** derived from the Work Log anchors (`N/A` when they cannot produce a span), and **Updated**, dropping **Status Reason** and releasing any claim (a terminal task owns nothing: **Owner** is cleared and the sidecar dropped), and refusing the closure before any write when the Success Criteria carry unticked boxes, a criterion whose evidence pointer in either recognized form names a target missing under the board's `reports/` namespace or escaping it through a `..` path segment without a documented `(exception: ...)` on the same line, or a child task declared on a dedicated dependency surface is still open; a Success Criteria line marked `- ~ [ ] ` is a **superseded annotation** that counts as resolved for the gate while staying visibly unfulfilled, so a close that passes on ~-marked criteria records them in its Work Log entry as superseded and the `--force` override note carries the superseded list alongside the overridden findings, and the dedicated dependency surfaces are the `## Dependencies` section, the template's `**Dependencies:**` field lines, and explicit `**Child tasks:**` declaration lines, so prose citations in Work Log entries, risk notes, and report digests never block closure (`--force` closes past the gate and records the override in the Work Log); `--cancelled` sets **Status: Cancelled** with the same **Duration** and **Updated** stamps but no **Completed** field, keeping the **Status Reason** already on file and refusing the closure before any write when the file carries no non-empty **Status Reason** (the header contract ties the reason to Blocked/Cancelled; set the reason while Blocked and it survives the closure)
- `tasks stamp <taskfile>` re-stamps an already-Completed task's closure (**Completed**, **Duration**, **Updated**) from the CLI clock and Work Log anchors, then renders; `--repair` inspects each stamped timeline field (**Updated**, **Duration**, **Completed**, **Latest Update**) against its canonical shape and re-stamps only the malformed ones, on any task, re-stamping **Completed** from the clock on a Completed file and deleting it on an open one, the sanctioned repair for a malformed CLI-owned header field no other CLI write can fix
- `tasks archive <taskfile>` moves a terminal (Completed or Cancelled) task file from `current/` into `archive/` under the board lock, dropping any claim sidecar, then renders; non-terminal tasks are refused
- `tasks new --id <ID> --name <Name>` creates a task file with canonical header fields in the resolved board (the project's store slice for mapped projects), then renders; `--status` accepts only Triage or Ready (deeper states are lifecycle positions reachable through set/claim/release/close, and a test board pinning the clock seam may create them for fixtures)
- `tasks edit <taskfile> --section <heading> [--append] [<file>|-]` replaces or appends a section body (the lines from its heading to the next same-or-higher-level heading) from a file or stdin, creates a missing template-defined section at its canonical template position when one is named, refreshes **Updated** and renders, all as one serialized operation under the same lock; body lines may carry headings strictly deeper than the section's own level (the template's `### Decision Log` inside `## Technical Approach`, `### Task` entries inside `## Task Breakdown`), while same-or-higher-level headings are refused; this is the manager's channel for body prose (see [Serialized Task-File Body Edits](#serialized-task-file-body-edits) and [Agent Write Path](#agent-write-path))
- `tasks log <taskfile> [--from <worker>] "<message>"` appends a Work Log entry whose heading is `### <timestamp>: <from>: <first line>`, refreshing **Updated** and rendering, all as one serialized operation under the same lock; dispatched agents pass `--from` with their agent identifier to record interim progress (see [Agent Write Path](#agent-write-path))
- `tasks report <taskfile> --slug <slug> [--from <worker>] --digest "<line>" [<file>|-]` deposits a report file under the board's `reports/` directory in the store slice and appends its link+digest Work Log entry, refreshing header fields and rendering, all as one serialized operation under the same lock; dispatched agents pass `--from` with their agent identifier to deposit their final report (see [Agent Write Path](#agent-write-path))
- `tasks show <taskfile> [--tail N] [--json] [--section <heading>] [--raw]` prints header fields, Latest Update, and the last N Work Log entries (default 10); `--json` prints the full structured snapshot, `--section` prints one section's canonical body, and `--raw` prints the whole file byte-exact, the escape hatch when no projection fits; strictly read-only: no lock, no render, no header refresh
- `tasks show <taskfile> --project [--entries N] [--bytes N] [--role <name>] [--json]` is the bounded default re-read: the seven-element projection (verbatim header block plus the live-claim Restrictions line, Objective digest, open and superseded Success Criteria verbatim, decision titles and dates, the latest three Work Log entries capped at 512 bytes each, degrading to 384 under ceiling pressure with the newest entry always surviving, the last three report digest lines, open dependency lines) at a 4 KB target and an 8 KB ceiling with every elision marked and naming its escape hatch; restriction-bearing content survives every bound, `--entries`/`--bytes`/`--role` override the CLI-owned bounds (worker default; scout compact), and `--json` carries the same content as a schema_version 1 record; strictly read-only
- `tasks stuck [--dir DIR] [--logged-events N] [--stall-minutes N] [--repeat-identical N] [--unchanged-failure N] [--h3-horizon-minutes N] [--token-budget N] [--metrics-ledger PATH]` runs the read-only stuck scan, flag and evidence only (no lock, no render, no header refresh): H1 no-checkpoint-progress, H2 repeated-identical-recorded-actions, and H3 unchanged-failure-retries over the task files plus the typed event ledger, H4 tokens-without-state-change over the invocation ledger the `TASKS_STUCK_METRICS_LEDGER` seam names, extracted and rolled up by `task-metrics`, inactive with a printed note when the seam is unset or the ledger is absent; every `TASKS_STUCK_*` threshold carries an env override with a one-shot flag mirror (flag > env > default, defaults calibrated and documented in usage), missing layers degrade with printed notes, exits 0 with or without flags and 1 on hard errors only (the doctor's contract), and a flag escalates to a one-shot scout investigation by manager convention, never an automatic action

Serialization does not weaken [Real-Time Updates](#real-time-updates): write the owning task file as work occurs, then trigger a regeneration at once, under the [no-direct-edits rule](#derived-dashboard-with-serialized-mutation) and the `tasks` verbs above.

---

## Task File Structure

Header timeline fields are CLI-derived or absent; prose sections are free-form.

### Required Sections

Each task file MUST contain: Objective, Success Criteria, Technical Approach (with Decision Log), Risk Assessment, Testing Strategy, TDD Workflow, Task Breakdown, Work Log, Execution Log, subject to the Documentation Scale rules below for small tasks.

### Documentation Scale: Lite Profile

Documentation MUST scale with the task. For a small task, defined as a single unit of work inside a single territory with no dependencies on other units, the planning sections MAY collapse to their substance: Technical Approach, Risk Assessment, Testing Strategy, and TDD Workflow each reduce to a single line carrying the actual decision or finding (for example `Risks: none beyond ordinary regression risk`), and a section with nothing beyond template scaffolding MAY be omitted entirely.

The following remain mandatory for every task under either profile: Objective, Success Criteria in specific and measurable form, Task Breakdown, Work Log, Execution Log, Simplify and Review Loop convergence before completion, the Completion Protocol, the Closure Digest, and Deferred Work Capture at Closure. The profile is chosen during Triage → Ready planning; no separate registration exists, since the file's own depth is the record.

### Cross-Reference Convention

References to sections, other task files, or these specifications MUST cite the target by its heading title as a markdown link (e.g., `[Completion Protocol](#completion-protocol)`), never by section number. This applies to Work Log entries too.

A reference from one task to *another task* MUST exist only when a real structural relationship justifies it, exhaustively: a declared **Dependencies** field, a parent ↔ child task-file link ([Child Task Files](#child-task-files)), or a deferred-work link from a closing task's Final Summary ([Deferred Work Capture at Closure](#deferred-work-capture-at-closure)). Implementations MUST NOT reference another task outside these cases: no "see also" links, no restating another task's content, no cross-links between tasks that merely touch the same area. When in doubt, omit.

Links to report files under the board's `reports/` directory in the store slice are sanctioned without further justification and are opaque provenance, not a reading route: a task's links to its own reports, and a child task's reference to the parent's `01-recon` report, are links to artifacts keyed to the owning task file, in the `../reports/...` relative form required by [Reports Namespace](#reports-namespace), and their bodies are read through `tasks reports <taskfile> --include-body --json`, never by opening the linked path; they are not task-to-task references. The normative path-to-CLI translation: a link of the form `../reports/<basename>/<NN>-<slug>.md` is consumed as `tasks reports <basename> --include-body --json`, where `<basename>` is the owning task file's basename and the `NN`-`<slug>` tail identifies the deposit; the link text is human provenance and is never presented as a servable read. Links to another task's *file* remain restricted exactly as above.

### Latest Update Field

Every task file MUST carry a **Latest Update** field in its header, directly below the status block and above the Table of Contents. It holds a single entry (the most recent notable change), NOT a running list, and MUST contain all three of:

- A timestamp (`YYYY-MM-DD HH:MM`)
- A terse one-line summary of what changed
- A markdown link to the detailed record: by heading title for in-file records (the relevant Work Log entry, Decision Log decision, Progress Log, Failed Approach, or Execution Log milestone), or the `../reports/...` relative link for a deposited report file (see [Reports Namespace](#reports-namespace))

When the detailed record is a deposited report file, the canonical format is the form `tasks report` writes: `[YYYY-MM-DD HH:MM] <digest> ([report](../reports/<taskfile-basename>/<NN>-<slug>.md))`.

It is a live pointer, refreshed in place whenever a more recent notable change occurs. Refreshing it does NOT violate [Content Preservation](#content-preservation): the full cumulative history remains in the log section it links to; only the pointer moves.

### Child Task Files

A Task Breakdown subtask MAY be tracked inline or as a *child task file*: a link to a separately-tracked task file. Child task files nest to any depth, are ordinary task files, and MUST be identified by a proper hierarchical Task ID (`PREFIX-N-N`, see [Task ID Format](#task-id-format), which owns the placeholder prohibition) and a descriptive name.

A child task file MUST be registered in the master index dashboard and move between tables as its own state changes, exactly like a standalone task; implementations MUST NOT track a child solely within its parent's breakdown. The parent entering In Progress does NOT cascade: each child remains in Ready until execution of that child actually begins, at which moment the manager MUST transition it Ready → In Progress. A child MUST reach Completed or Cancelled before the parent may close (see [Completion Protocol](#completion-protocol)). The parent declares its child task files on a dedicated dependency surface (the `## Dependencies` section, a `**Dependencies:**` field line, or a `**Child tasks:**` declaration line); the closure gate reads those surfaces only, so citing a child by ID in prose is never a dependency declaration.

### Coordination Tasks and Work Documentation Ownership

**The child task file owns the work record.** All documentation of the child's work (Work Log, Decision Log, Execution Log, Progress Log, Simplify and Review Loop records) lives in the child, written in real time exactly as for a standalone task.

**The parent task file is a coordination task.** A parent that breaks work across children is an orchestration record: sequencing children by dependency, dispatching and tracking them, and handling conflicts between them (shared-file contention, shared state, integration order, including any worktree isolation used to keep conflicting children parallel, per the `delegation` skill). The parent's Work Log records coordination activity, not the granular per-child work. Implementations MUST NOT duplicate a child's work log into the parent, and MUST NOT record a child's work only in the parent.

### Task File Template

```markdown
# Task: [Descriptive Name]

**Created:** YYYY-MM-DD HH:MM [Set once, never changed; drives dashboard Created column]
**Status:** Triage | Ready | In Progress | Blocked | Cancelled | Completed
**Status Reason:** [Required when Blocked or Cancelled: one line stating why. Omit otherwise.]
**Priority:** High | Medium | Low
**Progress:** [Integer percent with % sign, e.g. 45%. 0% until work begins.]
**Owner:** [Session identifier holding the atomic claim, or empty; managed by the claim tool]
**Checkpoint Gating:** autonomous | sign-off [Required for checkpoint-sliced tasks; omit otherwise. Default: autonomous.]
**Updated:** YYYY-MM-DD HH:MM [Timestamp of the last change; drives dashboard Updated column]
**Completed:** [YYYY-MM-DD HH:MM, set when Status becomes Completed; omit otherwise.]
**Duration:** [Elapsed time from the first to the last Work Log entry, e.g. 3h 20m, or N/A. Set when Completed; omit otherwise.]
**Latest Update:** [YYYY-MM-DD HH:MM] [One-line summary of the most recent notable change] ([detail](#anchor-of-the-detailed-record))

## Table of Contents

- [Objective](#objective)
- [Success Criteria](#success-criteria)
- [Technical Approach](#technical-approach)
- [Risk Assessment](#risk-assessment)
- [Testing Strategy](#testing-strategy)
- [TDD Workflow](#tdd-workflow)
- [Task Breakdown](#task-breakdown)
- [Work Log](#work-log)
- [Execution Log](#execution-log)

---

## Objective

[What we're trying to achieve and why]

**Business Value:** [Why this matters]

## Success Criteria

- [ ] Specific, measurable requirement 1
- [ ] Specific, measurable requirement 2
- [ ] [Criterion carrying a claim verdict: append `(verdict: verified)`, `(verdict: refuted)`, or `(verdict: unverifiable)` to the marker line. A ticked box (`- [x]`) means reviewed-and-established with recorded evidence (a test result, verification report, manual inspection, or design review), not merely code-written. A verdict tag is machine-classified only on Success Criteria marker lines outside a fenced block; fenced example markers count zero. `(verdict: unverifiable)` refuses the closure gate unless the same line also documents `(exception: <why closure is acceptable without recorded evidence>)`, which admits it. An evidence pointer rides the same marker line in two recognized forms, the `(evidence: ../reports/<path>)` tag and the markdown `[text](../reports/<path>)` link form: the closure gate resolves every pointer live at close and refuses when it names a target missing under the board's `reports/` namespace or escaping it through a `..` path segment, unless the same line documents an `(exception: ...)`]
- ~ [ ] [Superseded criterion: replaced by later work; counts as resolved for the closure gate while staying visibly unfulfilled, and the close Work Log entry lists it as superseded]

## Technical Approach

**Strategy:** [High-level approach]

**Architecture Changes:**

- Change 1
- Change 2

**Files to Review:**

*Critical files that must be examined to complete this task; a roadmap for anyone working on it.*

- `src/path/to/critical-file.ts` - [Why this file is important]
- `tests/related-test.spec.js` - [Tests to update or providing context]

### Decision Log

**Decision: [title]** · [YYYY-MM-DD HH:MM]
- **Context:** [What problem or choice prompted this decision]
- **Alternatives + why rejected:** [Option A: rejected because ...]
- **Chosen + rationale:** [Option B: why chosen]

---

## Risk Assessment

### High Risk

- **[Risk name]**
  - *Mitigation:* [Strategy]

### Medium Risk

- **[Risk name]**
  - *Mitigation:* [Strategy]

### Low Risk

- **[Risk name]**
  - *Mitigation:* [Strategy]

## Testing Strategy

### Test Plan Overview

**Testing Approach:** [Overall strategy - unit, integration, e2e, manual, automated]

**Test Types Required:**

| Test Type | Coverage Area | Priority | Notes |
|-----------|---------------|----------|-------|
| Unit Tests | [Specific functions/modules] | High/Medium/Low | [What needs testing] |
| Integration Tests | [System interactions] | High/Medium/Low | [Integration points to verify] |
| End-to-End Tests | [User workflows] | High/Medium/Low | [Critical user paths] |
| Performance Tests | [Performance-critical areas] | High/Medium/Low | [Benchmarks to meet] |

### Test Data Requirements

- [Type of data] - [Volume, characteristics, source]
- [Mock data requirements] - [What needs mocking, why]
- [Real data considerations] - [When real data is needed, privacy concerns]

### Success Criteria for Testing

- [ ] All existing tests continue to pass
- [ ] New functionality has [X]% test coverage
- [ ] Performance benchmarks are met: [specific metrics]

## TDD Workflow

### TDD Execution Protocol

**Mandatory TDD Requirement:** implementations MUST load the `coding-standards` rule's testing requirements, anchored by its Test Planning Requirement, and follow them for every task; tests reflecting expected behavior are written or updated first and verified failing before implementation begins. For tasks producing no testable behavior (documentation-only, configuration-only), the test-production steps are vacuous; record this in the task's Testing Strategy line.

### Simplify and Review Loop

After tests pass, implementations run the Simplify and Review Loop to convergence before completion: the `execution-standards` rule's Completion Requirement owns the trigger, and the `simplify-review` skill defines the loop, so load it for the pass structure, fix semantics, loop control, convergence criteria, and the cap behavior when convergence is not reached.

**Each iteration MUST be recorded in the Work Log:**

```
[Timestamp] Simplify and Review Loop: Iteration [N]
- Simplify pass: [N simplifications found] / [list findings or "none"]
- Simplifications applied: [description or "none"]
- Review pass: [N bugs found] / [list findings or "none"]
- Fixes applied: [description or "none"]
- Tests re-run: [pass/fail result]
- Converged: [yes/no - yes only when the iteration produced no fixes]
```

### TDD Exceptions

Deviations from the TDD workflow MUST be justified in the Work Log, cross-referencing the `coding-standards` rule's Test Planning Requirement and Test Change Intent Verification.

### Ready → In Progress Transition Requirements

Before transitioning to In Progress, the task file MUST have:

- [ ] Test command identified (how to run tests)
- [ ] Test framework documented
- [ ] Test file locations identified
- [ ] Existing test baseline recorded

### Completion Validation

A task cannot be marked Completed unless:

- All tests pass (including newly written tests)
- Test coverage meets or exceeds target percentage (if specified)
- TDD workflow is documented in the Work Log
- No TDD exceptions exist without justification and follow-up plan
- The Simplify and Review Loop has converged, or the cap was reached with findings documented and accepted by the user
- Final verification passed per the `simplify-review` skill (unit/integration tests, or manual verification of intended behavior where coverage is absent)
- Each loop iteration is documented in the Work Log
- Every `[x]` tick carries recorded evidence per the Success Criteria semantics, and no criterion carries `(verdict: unverifiable)` or a dead evidence pointer in either recognized form without a documented `(exception: ...)` on the same line (the closure gate refuses both classes; `--force` overrides are recorded in the Work Log)

## Task Breakdown

### Task [PREFIX-N-N]: [Name]

**Status:** Triage | Ready | In Progress | Blocked | Cancelled | Completed
**Priority:** High | Medium | Low
**Dependencies:** [Other task IDs or "None"]
**Assigned To:** [Agent/Ally name or "Unassigned"]

#### Description

[Detailed description of what needs to be done]

#### Acceptance Criteria

- [ ] Specific requirement 1
- [ ] Specific requirement 2

#### Progress Log

**Progress Log Update Requirement:** for tasks expected to take >5 minutes, implementations MUST add updates during execution, capturing what is being worked on, interim findings, obstacles and their handling, and next immediate steps.

- [Timestamp] Started by [Agent identifier]
- [Timestamp] Update: [Progress checkpoint, added during work]
- [Timestamp] Completed: [Results summary]

---

## Work Log

This section is the task's Jira-style narrative: a chronological comment stream of all work performed, whether by agents/allies or by the manager. Verbatim agent report content lives in linked files under `reports/` ([Reports Namespace](#reports-namespace)); entries reference it by digest and link per [Agent Report Entries](#agent-report-entries). Tone note: Manager entries remain factual and objective; agent-authored content (digest lines and report files) is recorded verbatim per [Tone and Voice Policy](#tone-and-voice-policy). **History-reshape convention:** when integration reshapes history (folds, squashes) and a Work Log entry names a commit hash that is now dangling, that entry is annotated with the superseding hash and one of the drift words (superseded, unreachable, accepted-lost) so push-reconcile skips it; the ORCH-2 incident is the evidence.

### [Timestamp]: [Agent/Ally Name]: [Task ID or "Exploration"]

**Purpose:** [Brief description of what this agent was asked to do]

**Instructions Given:** [The authoritative record of dispatch instructions; written verbatim before the agent is dispatched, per Dispatch by Reference in the `delegation` skill]

```
[Verbatim dispatch instructions]
```

**Report:** [`<NN>-<slug>.md`](../reports/<taskfile-basename>/<NN>-<slug>.md)
**Digest:** [Agent-supplied digest: one factual line]

**Manager Analysis:**

[The manager's independent interpretation of the report and the actions taken; a check on the agent's digest, never a restatement of the report body]

**Follow-up Actions:**

- [Action 1 triggered by this report]

### [Timestamp]: Manager: [Task ID or Activity Description]

**Activity:** [e.g., "bug investigation", "implementation", "code review"]

**Actions Performed:**

- [e.g., "Read file src/auth.ts:1-50", "Applied fix: added null check"]

**Findings:**

[Objective findings - bugs discovered, patterns observed, issues encountered]

**Decisions Made:**

[Significant decisions and reasoning]

**Outcome:**

[e.g., "Bug fixed", "Issue documented"]

**Next Steps:**

[Immediate next actions or pending items]

---

## Execution Log

### Project Timeline

- **YYYY-MM-DD HH:MM** - Task file created
- **YYYY-MM-DD HH:MM** - [Milestone or significant event]
- **Status:** [Current phase]
- **Next Steps:** [Immediate actions]

### Work Summary

| Agent/Ally/Manager | Tasks/Activities | Mode | Status | Key Contributions |
|--------------------|------------------|------|--------|-------------------|
| [Name or "Manager"] | [Task IDs or Activity IDs] | Delegating/Solo | Complete/In Progress | [What they accomplished] |

When operating in Manager Mode (Solo), "Manager" appears as a row tracking personal work execution.

### Failed Approaches

#### Attempt: [What was tried]

*Timestamp: YYYY-MM-DD HH:MM*

**Approach:** [What was attempted]
**Result:** [What happened: error messages, unexpected behavior]
**Why It Failed:** [Root cause analysis]
**Lessons Learned:** [What this taught us]

---

### Final Summary

**Closure Digest:** [At most five lines: what was done, the key decision(s), and links into the details (report deposit paths, Decision Log anchor)]

**Outcome:** [Success/Partial Success/Failed]

**What Was Accomplished:**

- [Accomplishment 1]

**What Was Learned:**

- [Insight 1]

**Remaining Work:** [If any]
```

---

## Task ID Format

Top-level task IDs MUST follow `PREFIX-N` (`N` sequential, no zero-padding: `AUTH-1`, `API-14`). Subtask and child IDs append `-N` segments hierarchically (`PREFIX-N-N`, `PREFIX-N-N-N`); numbering restarts at 1 within each parent.

| Level | ID | Name |
|-------|-----|------|
| Parent | `AUTH-1` | User authentication |
| Subtask | `AUTH-1-1` | Token refresh |
| Subtask | `AUTH-1-2` | Session store |
| Sub-subtask | `AUTH-1-2-1` | Redis adapter |

Placeholder labels (`A`, `B`, `C`, `Task 1`, `Task 2`) or dot-and-letter suffixes (`AUTH-1.A`) MUST NOT substitute for a Task ID. Every task and subtask, including closure-spawned work and child task files, MUST receive a real numeric Task ID and a descriptive name.

### Standard Prefixes

| Prefix | Meaning |
|--------|---------|
| `AUTH` | Authentication-related |
| `API` | API endpoints |
| `UI` | User interface |
| `TEST` | Testing tasks |
| `DOCS` | Documentation |
| `INFRA` | Infrastructure |
| `TASK` | Generic tasks |
| `EXPLORE` | Exploration/discovery |

Custom prefixes MAY be used when they improve clarity.

---

## Task Lifecycle States

| State | Description |
|-------|-------------|
| **Triage** | Quick task file created, needs more information/exploration |
| **Ready** | Fully fleshed out, ready to work on |
| **In Progress** | Actively being worked on |
| **Blocked** | Cannot proceed due to external dependency |
| **Cancelled** | No longer needed |
| **Completed** | Finished successfully, acceptance criteria met |

### Automatic State Transitions

| Trigger Event | Required State Change | Dashboard Action |
|---------------|----------------------|------------------|
| Work begins on a Ready task | Ready → In Progress | Move row to In Progress table |
| A coordination (parent) task begins executing a Ready child (directly or via dispatch) | child: Ready → In Progress | Move the child row to In Progress table |
| Task becomes blocked | In Progress → Blocked | Move to Blocked/Cancelled table; record reason in task file |
| Blocked task can proceed | Blocked → Ready or In Progress | Move back to appropriate table |
| All acceptance criteria met and Simplify and Review Loop converged | In Progress → Completed | Move to Completed table with completion timestamp |
| Task no longer needed | Any state → Cancelled | Move to Blocked/Cancelled table; record reason in task file |

### Triage to Ready Planning Phase

Triage → Ready is the planning and clarification phase: tasks are created in Triage intentionally incomplete, and Triage is NOT a work-ready state but a signal that planning must happen before execution.

During the transition, implementations MUST:

1. **Apply Clarification Protocol** (the `core` rule): ask pointed questions, clarify vague objectives, identify specific success criteria, determine scope boundaries
2. **Conduct Exploration and Reconnaissance:** quick lookups (< 30 seconds, each bounded to a single lookup or command, and a scouting purpose never earns a second: the next lookup or command for the same dispatch's ground truth is delegated exploration) via direct tools (glob, grep, read); proper reconnaissance MUST be thorough, delegated per the `delegation` skill's Direct Execution Exceptions: scout takes question-bounded verbatim lookups feeding an immediate dispatch; planner takes research-grade exploration feeding plans and decisions. Understand existing architecture, identify relevant files, map dependencies
3. **Populate All Task File Sections:** the planning sections named in the [planner channel](#agent-write-path), which carries the canonical list, written through `tasks edit`
4. **Assess and Document Risks:** identify blockers, evaluate complexity, document external dependencies, plan mitigations
5. **Decide Checkpoint Slicing** ([Checkpoint Slicing (MVP Waystations)](#checkpoint-slicing-mvp-waystations)): determine whether the task warrants slicing; if so, structure the breakdown contract-first with mock-bounded slices and an integration checkpoint; raise the gating mode with the user (default: autonomous)
6. **Share Reconnaissance Across Parallel Fan-Out:** when the planned breakdown will fan out into parallel children with overlapping territory, planning MUST either deposit the shared reconnaissance artifact (a `01-recon` report under the parent task via `tasks report --slug recon`, referenced from each child's **Files to Review** and from the dispatches; see [Reports Namespace](#reports-namespace)) or record in the Decision Log why not, naming one of: a single child; territory already mapped; the unknown-contract case where a walking skeleton replaces fan-out per [Checkpoint Slicing (MVP Waystations)](#checkpoint-slicing-mvp-waystations)

A task moves to Ready ONLY when: all clarifying questions are answered; exploration findings are documented; all required sections are populated; the technical approach is defined and validated; risks are identified with mitigations; success criteria are clear and measurable; the breakdown is complete with acceptance criteria; and, if sliced, the slice structure and gating mode are defined.

**A task MUST NOT move to In Progress without first being properly planned in the Triage → Ready phase.**

---

## Checkpoint Slicing (MVP Waystations)

### Purpose

Large tasks SHOULD be decomposed so work reaches verifiable, working states at intermediate points. A **checkpoint** is a slice of the task that, once done, is independently built, tested, reviewed, and demonstrable, letting drift and integration errors surface at slice boundaries instead of at the end. Each checkpoint is realized as a **child task file** with its own hierarchical Task ID, dashboard lifecycle, TDD Workflow, and converged Simplify and Review Loop; no new tracking construct exists.

### When to Use Checkpoint Slicing

Apply when both hold: the task is large enough that a single build-then-verify pass would leave substantial work unverified for a long stretch (as a guide, two or more independently meaningful slices); and the seams between slices have a **definable contract** (interface, schema, or API agreed in advance).

MUST NOT apply when: the task is small enough that one slice is the whole job; or the contract is genuinely unknown (mocking a guessed contract only defers the mismatch). In the unknown-contract case, first build a thin **walking skeleton** (one minimal end-to-end slice through all layers with real components) to establish the contract, then fan out.

### Slicing Doctrine

When slicing applies, the parent's Task Breakdown MUST be structured as:

1. **Contract first.** Before any slice depending on a seam, define that seam as a shared artifact both mock and real implementation MUST honor. It MAY be its own checkpoint child task, but MUST exist before dependent slices begin.
2. **Mock-bounded slices.** Each slice mocks cross-slice dependencies it does not own, coded against the shared contract, and MUST reach a genuinely working, tested state on its own (own tests, own converged loop). Slices with distinct territory MAY run in parallel per the `delegation` skill's boundary isolation.
3. **Integration checkpoint.** A final child task MUST replace mocks with real wiring and test the seams end-to-end, declaring `Dependencies` on the slices it connects so it runs only after they are Completed.

Example decomposition for a feature spanning a web UI and a database:

| Checkpoint | Task ID | Slice | Verified state |
|------------|---------|-------|----------------|
| Contract | `WEB-1-1` | Define the data-access interface | Interface compiles and is agreed |
| Web slice | `WEB-1-2` | Build pages against a mocked data layer | Pages work, tested against the mock |
| Data slice | `WEB-1-3` | Build the real data layer against the interface | Data layer tested in isolation |
| Integration | `WEB-1-4` | Wire pages to the real layer, remove mock | End-to-end flow works, tested |

`WEB-1-2` and `WEB-1-3` share no files and MAY run in parallel; `WEB-1-4` depends on both.

### Checkpoint Gating

Each checkpoint-sliced task MUST record a **gating mode** in the **Checkpoint Gating** header field:

- **autonomous** (default): the manager self-verifies the checkpoint (tests pass, loop converged), records a milestone in the parent's Execution Log timeline, and proceeds without interrupting the user, escalating only on failure or a Significant question (per the `delegation` skill's Question Batching Discipline)
- **sign-off**: reaching a checkpoint is a hard stop; the manager presents the slice overview plus test and review results and waits for user confirmation before the next checkpoint

The mode is chosen during Triage → Ready planning; the manager MUST raise the choice with the user, defaulting to autonomous when there is no preference. Gating never suppresses failure reporting: under either mode, a checkpoint whose tests fail or whose loop cannot converge MUST halt progression and be handled per [Completion Protocol](#completion-protocol).

### Milestone Recording

Under both modes, each reached checkpoint MUST be recorded as a milestone in the parent's Execution Log timeline: which slice completed, its verification result (tests and loop convergence), and under sign-off mode the user's confirmation.

---

## Update Requirements

### Real-Time Updates

For any work done related to a task file, the task file MUST be updated immediately and thoroughly, in real time, as the work occurs: actions, discoveries, decisions, status changes, and progress, with no exceptions. It is strictly prohibited to defer, batch, or omit updates. Task files are living documents updated during execution, not historical records written afterward; failure to update the task file for related work is a critical conformance failure.

- Work Log updated as work happens: progress during agent execution (not only at completion), findings/decisions/actions as the manager works, and report deposits with their Work Log entries appended immediately when a report arrives (see [Agent Report Entries](#agent-report-entries))
- Decision Log updated at the moment significant choices are made
- [Latest Update field](#latest-update-field) refreshed whenever a more recent notable change occurs
- Failed Approaches documented immediately when attempts fail
- Task status updates follow [Index Maintenance](#index-maintenance) synchronization rules

**Dashboard Synchronization:** the dashboard MUST reflect task file changes immediately, through the serialized path of [Concurrency and Multi-Session Safety](#concurrency-and-multi-session-safety) when sessions may share the directory. Users should be able to open a task file at any moment and see current status, not outdated information.

### Agent Report Entries

Dispatched agent reports follow the reports-as-files mechanism:

- The agent deposits its full report through `tasks report` as a file under the board's `reports/` directory in the store slice, following the [Reports Namespace](#reports-namespace) layout and the [Report File Template](#report-file-template).
- When the deposit is made via `tasks report`, the command appends the Work Log entry itself: a heading of the form `### [Timestamp]: [Agent Name]: Report` carrying exactly the agent-supplied digest and the `../reports/...` link, then refreshes the header fields and renders the dashboard.
- When the report is recorded in a manager-written dispatch entry ([Task File Template](#task-file-template)), the **Report:** and **Digest:** fields carry the same two things: the relative link and the digest line, spelled exactly as the `tasks report` command writes them; the link is opaque provenance whose body is read through `tasks reports <taskfile> --include-body --json`.
- **Manager Analysis** is the manager's independent reading of the report and the check on the agent's digest, never a restatement; the [Verbatim Recording Requirement](#verbatim-recording-requirement) owns the no-copy rule.

### Agent Write Path

A dispatched agent's board writes are exactly the tasks CLI channels below (`tasks log` and `tasks report`) plus the retained research-deposit exception (the direct file write into the reserved `research/` namespace per the [Reports Namespace](#reports-namespace)); anything else, any hand write included, is forbidden. The store geometry backs the rule: board files live in the central store outside every project workspace, and the enforcement posture is harness-split. Under opencode, the dispatched fleet agents carry the store-root read and edit denies in their frontmatter permission maps, with the narrow research-subtree allows recorded in the verb map, so direct store access is map-blocked for every dispatched role while the manager stays exempt as the sanctioned maintenance surface. Under pi, no extension denies the store root: the flag-gated task-storage-isolation guard keys `.tasks`-named paths in dispatched json-mode children only, protected-paths covers `.env`, `.git`, and `node_modules` only, and the workspace-fence store extra-root deliberately admits the store so the tasks CLI command lines pass the bash scope pass; direct store access in pi sessions therefore rests on this protocol and the fence scope, with the store git history as the audit trail:

- Interim progress: `tasks log <taskfile> --from <agent-identifier> "<message>"` appends a Work Log entry as one serialized operation under the lock.
- Final report: `tasks report <taskfile> --slug <slug> --from <agent-identifier> --digest "<line>" [<file>|-]` performs the report-file write, the Work Log entry, the header refresh, and the dashboard render as one serialized operation under the lock.
- Agents MUST pass `--from` with their agent identifier on both commands, so every entry attributes itself to its author.
- A dispatched agent's claim and checkpoint calls attribute to the session identity its CLI processes carry (`TASKS_SESSION`): a harness that spawns one fresh process per tool call MUST give the agent a stable per-session value, or no heartbeat refreshes and every checkpoint prints the foreign-owner warning; the identity semantics live in [Atomic Task Claiming](#atomic-task-claiming)'s session-identity rule.
- A reviewer's findings deposit rides the final-report channel unchanged, `tasks report` with `--slug review --from reviewer`: it is report delivery, not a third channel or a new exception, and everything outside that one deposit stays read-only to the reviewer.
- Agents MUST NOT edit task files, header fields, the dashboard, or any other board artifact outside the writes this section defines: task-file writes belong to the manager's `tasks edit` and `tasks set` channels, and dashboard mutations belong to the `tasks` command.
- **Planner channel.** The planner dispatched to plan a Triage task file MAY write exactly the planning sections of that named task file through `tasks edit <taskfile> --section <heading> [--append] [<file>|-]` while its own planning dispatch is in flight: Objective, Success Criteria, Technical Approach, Risk Assessment, Testing Strategy, Task Breakdown, and Decision Log. This is the canonical planning-section list; every other rule referencing planning sections points here instead of restating the list. The channel covers nothing else: header fields, acceptance-criteria checkboxes, Progress, and the dashboard stay manager-owned, no status transition (including Triage → Ready) belongs to the planner, every planner write rides the CLI edit channel's serialized lock and never a direct edit-tool write, and execution-phase writes return to the two channels above.
- **Research-deposit exception.** A research agent dispatched without a task file MAY write its report file directly at the canonical `research/` path under the board's `reports/` directory in the store slice ([Reports Namespace](#reports-namespace)), the one case the two channels cannot serve because `tasks report` requires a resolvable task file; the exception covers that report file alone, under that section's no-overwrite write rule <!-- task-access-sanctioned: retained direct write until a CLI research-deposit path lands (verb map, deviation table trigger b) -->. Every other board write returns to the CLI channels above.
- The manager MAY also call both commands for its own structured deposits; the agent calling `tasks report` for its own report is the normal path.
- Body prose outside the planner channel is the manager's alone, through `tasks edit <taskfile> --section <heading> [--append] [<file>|-]`, serialized under the lock exactly like the channels above; agents MUST NOT call it (see [Serialized Task-File Body Edits](#serialized-task-file-body-edits)).

### CLI Required and the Raw Escape Hatch

The agent write path requires the `tasks` CLI: `tasks log` and `tasks report` are the only interim-progress and final-report channels, and no hand-written substitute exists at any time. The fallback for content the default views do not surface is a rawer CLI read, never a direct file write: `tasks show <taskfile> --raw` prints the whole task file byte-exact when no projection fits, and `tasks reports <taskfile> --include-body --json` carries report bodies. Both reads key on a resolvable task file, so one read carve-out stands symmetric with the write exception: research deposits under the board's `reports/research/` path in the store slice are keyed to no task file, neither read reaches them, and a hand read of that marker-covered class is sanctioned until a CLI research path lands <!-- task-access-sanctioned: retained direct read until a CLI research-deposit path lands (verb map, deviation table trigger b); the first-class research read rides that landing -->. Implementations MUST NOT fall back to writing board files by hand: the channels' serialized lock, header refresh, and dashboard render are the record's integrity, and the retained research-deposit exception ([Agent Write Path](#agent-write-path)) is the sole direct write, reserved for the task-file-less research case the CLI cannot serve yet.

**Heading-delimiter hazard.** The `tasks` CLI's section parsing is heading-delimited, not fence-aware: a line beginning with `#` inside a code fence still matches the `^## ` and `^### ` section delimiters, while a quoted block is inert (its `>` prefix blocks the match). Verbatim content embedded in a task file (quoted dispatch instructions, pasted excerpts) MUST indent every line that begins with `#` so it cannot match a delimiter. An unindented `## ` line inside the Work Log section ends that section early in the parser's eyes: `tasks show` tails stop there, hiding every later entry, and appended entries are inserted above that line instead of at the section's end, so every entry below it drops out of the tail.

### Verbatim Recording Requirement

Agent report content MUST be recorded verbatim in the report file the agent's `tasks report` deposit creates under the board's `reports/` directory in the store slice ([Reports Namespace](#reports-namespace)); the Work Log agent entry carries the link and the agent's digest, never a summary of the body. Implementations MUST NOT copy, summarize or paraphrase agent report content into Work Log entries or elsewhere; full context remains one `tasks reports --include-body` read away for debugging, accountability, and traceability. **Instructions Given** entries stay inline verbatim in the Work Log: they are the authoritative record of dispatch instructions and MUST be appended through `tasks edit <taskfile> --section "Work Log" --append` before the agent is dispatched (see Dispatch by Reference in the `delegation` skill). Manager entries MUST accurately document actions, findings, and outcomes.

### Decision Documentation Requirement

All significant decisions MUST include: alternatives considered, rejection reasoning for each alternative not chosen, and tradeoffs accepted with the chosen approach.

### Completion Protocol

When a task completes, implementations MUST:

1. Confirm all Task Breakdown subtasks (inline or child task files) are Completed or Cancelled
2. Confirm the Simplify and Review Loop has converged
3. Capture all deferred work as new task files per [Deferred Work Capture at Closure](#deferred-work-capture-at-closure)
4. Update task status to "Completed"
5. Check all acceptance criteria boxes
6. Add final progress log entry with summary
7. Complete the Final Summary section
8. Write the Closure Digest at the top of the Final Summary per [Closure Digest](#closure-digest)
9. Update the master index: move to the Completed table, populate "Completed" and "Duration", refresh "Last updated"

### Closure Digest

Every completed task's Final Summary MUST open with a **Closure Digest**: at most five lines stating what was done, the key decision(s), and links into the details (report deposit paths, the Decision Log anchor). The digest is mandatory under both documentation profiles and is sized proportionally to the task; a Lite task MAY close with one or two lines. It caps the skim cost of archived, ever-growing task files: a reader opening a closed task gets the outcome, the key decisions, and pointers into the full record without scrolling the logs.

### Content Preservation

Implementations MUST NEVER delete, clear, or overwrite previously written content in task files. Task files are cumulative records that only grow; use append operations and preserve all existing sections. The dashboard likewise preserves all task references. The ONLY permissible deletion is when a user explicitly and specifically commands it; ambiguous instructions MUST NOT trigger deletion.

As with the [Latest Update field](#latest-update-field), whose in-place refresh does not violate this section because the full record stays in place behind the pointer, section-body replacement through `tasks edit` is sanctioned for exactly one class: planning-prose revision (the planning sections named in the [planner channel](#agent-write-path), which carries the canonical list), with superseded decisions preserved in the Decision Log. Cumulative sections (Work Log, Execution Log, Failed Approaches, and deposited report content) are append-only: they MUST be written only by appending (`tasks log`, `tasks report`, or `tasks edit --append`) and MUST NOT be replaced (see [Serialized Task-File Body Edits](#serialized-task-file-body-edits)). The [Agent Write Path](#agent-write-path)'s planner channel sits inside this sanction, not against it: the planner's `tasks edit` writes reach the same sanctioned planning-prose class, and every other rule in this section applies to them unchanged.

### Deferred Work Capture at Closure

This applies to every task closure, Solo and Delegating. Before a task may be marked Completed, implementations MUST capture every piece of identified-but-undone work: deferred improvements, follow-ups and "nice-to-haves", anything discovered but ruled out of scope, and simpler-solution tradeoffs recorded per the `coding-standards` rule's Simple Solution Documentation.

For each item: create a new task file in Triage state with a proper Task ID and descriptive name per [Task ID Format](#task-id-format); register it in the dashboard; link it from the closing task's Final Summary "Remaining Work" entry.

Deferred work MUST NOT survive closure as prose, a TODO, or a Work Log note: any work that outlives the task becomes its own task file. A task MUST NOT be marked Completed while identified deferred work remains uncaptured. When closing as Cancelled, still-desired work is likewise captured; unwanted work needs no capture.

---

## Question Tracking

This is the file-based bookkeeping for the question policy canonical in the `delegation` skill's Question Batching Discipline; the policy itself is not restated here.

- A **Basic** question (answered autonomously per policy) is recorded in the **Question Log** with its source, the answer, and the rationale justifying answering without interrupting the user.
- A **Significant** question (deferred per policy) is recorded in the **Question Queue** with its source, current state, the task IDs it blocks (or "none yet"), and the user resolution once answered.

### Question States

| State | Meaning |
|-------|---------|
| **Open** | Just raised, not yet classified |
| **Self-Answered** | Basic question resolved by the manager and logged |
| **Queued** | Significant question deferred, work continues around it |
| **Blocking** | Queued question now gates all remaining work |
| **Asked** | Presented to the user, awaiting answer |
| **Resolved** | User answered, resolution recorded |
| **Cancelled** | No longer relevant, reason recorded |

Permitted transitions: `Open → Self-Answered`; `Open → Queued → Blocking → Asked → Resolved`; `Queued → Asked → Resolved`; any non-terminal state `→ Cancelled` with a recorded reason.

### Question Log and Queue Format

The Question Queue MUST be kept current in real time per [Real-Time Updates](#real-time-updates). Every queued question MUST end as either Resolved by the user or explicitly Cancelled with a recorded reason, never silently dropped.

```
Question Log (Basic, self-answered):
- [Timestamp] Q (source: API-1 agent): [question]
  - Answer: [manager answer]
  - Rationale: [why answering autonomously was justified]

Question Queue (Significant):
- [Timestamp] Q (source: API-2 agent): [question]
  - State: Queued | Blocking | Asked | Resolved | Cancelled
  - Blocks: [task IDs, or "none yet"]
  - Resolution: [user answer once Resolved]
```

---

Conformance is canonical in the core rule's [Conformance](../../../../opencode/.config/opencode/rules/core.md#conformance) section.

The critical violations of this specification, each anchored to the section that defines it: failing to keep dashboard and task files synchronized ([Index Maintenance](#index-maintenance)); creating task files without user request ([Creation Prohibition](#creation-prohibition)); summarizing agent report content instead of recording it verbatim in the report file ([Verbatim Recording Requirement](#verbatim-recording-requirement)); a dispatched agent writing any board artifact outside its sanctioned `tasks log` and `tasks report` writes and the retained research-deposit exception ([Agent Write Path](#agent-write-path)); direct store-directory access outside the `tasks` CLI and its retained exceptions ([Board Access Rides the Tasks CLI](#board-access-rides-the-tasks-cli)); marking a task Completed before the Simplify and Review Loop has converged or without documenting each iteration; failing to immediately update the task file for related work; deleting or overwriting previously written content ([Content Preservation](#content-preservation)); fabricating an answer to a Significant question or silently dropping a queued question; closing a task while deferred work remains uncaptured as task files; applying checkpoint slicing without a contract-first step or an integration checkpoint declaring Dependencies; omitting the Checkpoint Gating field or failing to raise the gating choice with the user; editing `dashboard.md` in place, holding an agent-held lock across tool calls, making a direct edit-tool write to a task-file body (the planner's planning-section writes ride the [Agent Write Path](#agent-write-path)'s planner channel instead, per [Serialized Task-File Body Edits](#serialized-task-file-body-edits)), or beginning work without an atomic claim when sessions may share the directory ([Concurrency and Multi-Session Safety](#concurrency-and-multi-session-safety)); omitting the Closure Digest from a completed task's Final Summary ([Closure Digest](#closure-digest)) or planning a parallel fan-out into children with overlapping territory without the shared reconnaissance artifact or its Decision Log exception ([Triage to Ready Planning Phase](#triage-to-ready-planning-phase)).
