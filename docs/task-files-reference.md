# Task-Files Reference

Plain human documentation for the task-files protocol: the store geometry, the formats and templates, the naming convention, the ID tables, the lifecycle states, and the `tasks` CLI surface. This file is not part of any LLM loading path: no harness discovery mechanism reads it and it is not stowed; it exists for the user and the protocol record. The normative owners of what is documented here are the [task-files skill](../agents/.agents/skills/task-files/SKILL.md), which carries the behavioral protocol, and the `tasks` CLI, which enforces the mechanics; each section below cites its owner. Where this file and an owner disagree, the owner governs.

## The Store

Normative owner: the skill's [Board Access Rides the Tasks CLI](../agents/.agents/skills/task-files/SKILL.md#board-access-rides-the-tasks-cli) mandate. The layout exists so implementations understand the system, not so they can navigate it by hand.

### Required Structure

Boards live in one central store rather than in project workspaces: the store root is `$TASKS_DEV_ROOT/tasks` (default `/home/khave/dev/tasks`), a dedicated git repository holding one store slice per project:

```
<dev-root>/tasks/                     # the store: its own repository
└── <project>/                        # one slice per project (e.g. tasks/dotfiles for this repo)
    ├── dashboard.md                  # Jira-style dashboard board
    ├── description.txt               # The project's one-line description (written by `tasks projects --describe`)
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

`tasks init` lays out `dashboard.md`, `current/`, and `archive/` at the top of a project slice, and `reports/` appears with the first report deposit (see [Reports Namespace](../agents/.agents/skills/task-files/SKILL.md#reports-namespace)); task files and reports never sit loose at the slice top: every individual task file lives in `current/` or `archive/`, and verbatim agent reports live under `reports/`. When a task is moved to the dashboard's Archive table through `tasks archive`, its file MUST be moved from `current/` into `archive/`; its reports never move. The slice is dedicated to task tracking; other artifacts (for example `.opencode/no-verify.log`) live in their own project trees, never inside the store.

### Project-to-Store Mapping

The mapping between a project and its store slice is explicit and structural; derivation survives as the final fallback:

- **Project side.** A `.tasksrc` config file in the project root is the project's machine-local tasks configuration (gitignored, never committed): a strict flat key-value format where one `project: <name>` line names the project's store slice (blank lines and `#` comments allowed; the name is one flat store-slice name, the first character a letter or digit and the rest letters, digits, dots, dashes, or underscores); unknown keys are tolerated forward with a warning, never fatal, and the old `namespace:` key still binds as a deprecated alias and warns. The CLI reads the nearest config walking up from the invocation cwd, so one config covers every cwd inside the project and a nested project's own config shadows its parent's.
- **Store side.** The store holds one structural slice per project at `$TASKS_DEV_ROOT/tasks/<project>`: a slice exists when its directory carries `current/`, and that structural existence is what board resolution and the lint's reachability grounding enumerate. A slice's ground is sought through the dev-root correspondence, `$TASKS_DEV_ROOT/<name>` or `$TASKS_DEV_ROOT/.<name>` (the dot-strip inverse, admitted when a git work tree); that correspondence grounds the lint's reachability consult, and a slice that grounds nowhere skips the pass with a named note. No registry records project paths: the former project registry, a name-to-path mapping file at the store root, is retired.
- **Derivation.** An unpinned project maps to `$TASKS_DEV_ROOT/tasks/<project>` where `<project>` is the topmost directory under the dev root with any leading dot stripped (`/home/khave/dev/.dotfiles` maps to `tasks/dotfiles`); a cwd outside the dev root falls back to the git repository root and its basename.
- **Legacy local.** A per-project `.tasks/` directory left by the pre-store `tasks init` layout no longer resolves: the legacy local-board search is retired, and the directory survives only as inert residue no board operation serves.

Resolution precedence: flag (`--dir` or `--project`; the two competing board selectors refuse together), then `TASKS_DIR`, then the `.tasksrc` config naming its project, then an existing derived slice: the chain stands alone, and a chain that resolves nothing dies with the named no-board error (local board directories are never resolved; an explicitly pinned directory stays reachable as the board it names). Every board verb parses the selector beside `--dir`; the inventory's per-verb flag tokens are representative rather than exhaustive. `--project NAME` is the explicit project pin: from any cwd it resolves the named slice at `$TASKS_DEV_ROOT/tasks/<name>` through structural slice existence (the slice directory carrying `current/`), overriding the cwd chain and beating a `TASKS_DIR` export, and an unknown name fails closed with the named refusal enumerating the store's structurally existing projects, creating nothing. A `.tasksrc` pin naming a slice that does not exist suppresses derived guessing rather than silently creating one. Only `tasks init` creates a slice, claiming the slice a `.tasksrc` project pin names and the derived slice of a project under the dev root, with `--project NAME` naming that slice directly.

### The Store Is Its Own Repository

The store is a dedicated git repository and board history is tracked there as ordinary files. No project-level gitignore decision exists because project workspaces carry no board directory; tracking, committing, and pushing board state are store-repository concerns under the same git discipline as any other repository.

## File Naming Convention

Normative owner: the `tasks` CLI; `tasks new` scaffolds task-file names to this pattern.

| Component | Requirement |
|-----------|-------------|
| Pattern | `PREFIX-N-YYYYMMDD-HHMM-task-description.md` |
| Task ID | Verbatim Task ID in its canonical case (e.g. `AUTH-1`), so `ID` references and tab completion resolve directly to the file |
| Date/Time | 24-hour format, local time |
| Description | Kebab-case, 3-5 words maximum |
| Example | `AUTH-1-20241222-0710-api-auth-refactor.md` |

The kebab-case rule governs the **description component of the filename** only; the Task ID component keeps its canonical uppercase form. The task's human-readable **descriptive name** (the `# Task: [Descriptive Name]` title and prose references) MUST use headline / AP-style title case: capitalize the first and last word and every noun, pronoun, verb, adjective, and adverb; lowercase only articles, coordinating conjunctions, and prepositions of three letters or fewer when mid-title. The dashboard's Task cell link text is the ID-prefixed form `ID: Descriptive Name` (see [Master Index Requirements](#master-index-requirements)); only its descriptive-name component follows this title-case rule. Example: filename `AUTH-1-20241222-0710-api-auth-refactor.md`, descriptive name `Refactor the API Auth Flow`, Task cell `AUTH-1: Refactor the API Auth Flow`.

## Reports Namespace Layout

Normative owner: the skill's [Reports Namespace](../agents/.agents/skills/task-files/SKILL.md#reports-namespace) section, which carries the behavioral rules (permanence, never-move-on-archive, the report-body contract); this section documents the layout those rules bind.

Verbatim agent reports live as files under the board's `reports/` directory in the store slice, deposited through `tasks report`, not inline in task files:

```
<store-slice>/reports/<taskfile-basename>/<NN>-<slug>.md
```

| Component | Requirement |
|-----------|-------------|
| `<taskfile-basename>` | The task file's full filename including the `.md` extension (e.g. `AUTH-1-20241222-0710-api-auth-refactor.md`); keying by the full filename is collision-proof across tasks sharing a description |
| `NN` | Report sequence number within the task, zero-padded to two digits (`01`, `02`), assigned in deposit order |
| `<slug>` | Kebab-case slug naming the report's content (e.g. `recon`, `final-report`) |

### Report File Template

Normative owner: the skill's report-body contract; `tasks report` deposits the file and writes no other section of it.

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

## Master Index Requirements

Normative owner: `tasks render`, the only writer of the dashboard; the skill's board-access mandate bars hand edits.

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
- In Progress: `Progress` MUST be only a completion percentage (`10%`, `45%`), never a summary or status phrase. The at-a-glance summary lives in the task file's [Latest Update field](../agents/.agents/skills/task-files/SKILL.md#latest-update-field).
- Completed/Archive: `Duration` MUST be only an elapsed time value (`3h 20m`, `2d 4h`, `45m`) or `N/A`. It is the wall-clock span from the first Work Log entry anchor to the last, the exact span the CLI derives at closure, and it includes Blocked periods and idle waits; only the anchors bound it. Never a date, description, or placeholder like `-` or `TBD`.

### Index Maintenance

The master index and individual task files MUST remain synchronized at all times: a modification is complete ONLY when the dashboard reflects it. The synchronization is mechanical, not a manual duty: every CLI write verb that writes a task file or the dashboard renders the dashboard in the same locked operation, so a write of that class that exits 0 has already updated the board, and `tasks render` is the dashboard's only writer (hand edits are barred; see [Master Index Requirements](#master-index-requirements)). The table states the invariants each write preserves:

| When This Happens | The CLI Write Verbs Preserve This Invariant |
|-------------------|---------------------------------------------|
| New task file created (`tasks new`) | The dashboard gains the entry in the matching lane in the same render |
| Task status changes (`tasks set`, `tasks close`) | The task moves between dashboard lanes with the header change in the same render |
| Task file modified (any write verb) | The "Updated" column carries the refreshed header timestamp in the same render |
| Work progresses (`tasks set Progress=N%`) | The In Progress row's progress percentage updates in the same render |
| Task completed (`tasks close`) | The row moves to Completed with the CLI-stamped "Completed" and "Duration" values |
| Task blocked (`tasks set`) or cancelled (`tasks close --cancelled`) | The row moves to Blocked/Cancelled; the reason is recorded in the task file (never the dashboard) |
| Any task file write | The dashboard's "Last updated" footer reflects the newest **Updated** stamp in the same render |

No hand step completes any row: the render-only discipline holds in single-session and concurrent operation alike, and the board lock that [Concurrency and Multi-Session Safety](../agents/.agents/skills/task-files/SKILL.md#concurrency-and-multi-session-safety) governs is what makes the same-render guarantee hold when sessions share the board.

## The Global Dashboard

Normative owner: the `tasks` CLI; `tasks --help` is the authority on both global verbs. The skill's [Board Access Rides the Tasks CLI](../agents/.agents/skills/task-files/SKILL.md#board-access-rides-the-tasks-cli) mandate names the read verb as the sanctioned store-root read.

The global dashboard is the store root's own derived `dashboard.md`, one attention view aggregated from every slice's dashboard, rebuilt only by the `tasks` CLI and never hand-edited; the file's own provenance note says as much. The reserved-name rule beneath it is the CLI's board-location contract: the store root never resolves as a board, every resolution shape (an explicit `--dir` or `--project`, an exported `TASKS_DIR`, init's create mode) refuses it by name, and the refusal points at the two store-wide views, `tasks render --global` and `tasks dashboard --global`.

The parent renders, in order: the title with an auto-generated provenance note; the summary table of the five signal counts (High-priority not started, Blocked, Stalled, Aging, Unowned debris), each count linking to its signal view; the per-project index line naming every slice with a relative link to its own `dashboard.md`; and the five signal views, the only task-row surfaces in the file (a project's full lanes live in its own dashboard, reached through the index). A reserved sixth signal, the pending link sets row and view ([Cross-Board Links](#cross-board-links)), joins the file only while a set pends. Every signal row carries its Project column, and every task link is parent-relative (the `<project>/current/<file>.md` and `<project>/archive/<file>.md` forms), so every link in the file resolves from the store root. The views: High-priority not started lists Triage and Ready rows at Priority High, merged into one table; Blocked carries each row's Status Reason verbatim, oldest Created first; Stalled aggregates the stuck scan's H1-H3 flags per board under the same `TASKS_STUCK_*` seams the single-board stuck verb honors (defaults when unset) and prints the H4 exclusion note (the metrics ledger attributes tokens to bare task IDs with no board qualifier, so cross-board token sums would mis-attribute); Aging lists open tasks whose Updated is older than the threshold, oldest first, with an active claim on an aged task counted here, never as debris; Unowned debris lists the doctor's STALE_CLAIM structural classes and claim-TTL-expired claim sidecars on non-terminal tasks, class-distinct. A derived footer carries the newest Updated stamp across all boards.

Every write verb that renders a slice of the store rebuilds the parent within the same invocation, so the standing parent is as-of its last successful write; a failed rebuild degrades to a warning while the child write's exit stays honest, and the last-good parent survives until the next successful write. The store repository's default make target runs the same sweep children-first with the parent last, so the parent's per-project links resolve in the sweep's final state. Repairs: `tasks render --global` rebuilds the standing file under the store-root lock as one idempotent full rebuild (identical inputs, configuration, and evaluation time produce identical output), and the store Makefile's `global-dashboard` target runs it as a parent-only re-render.

The read verb `tasks dashboard --global [--json] [--aging-days N]` is read-only (no lock, no write) and never serves the standing file: it assembles fresh in memory at invocation, so a stale, missing, or corrupted standing file never degrades a read. `--json` emits the schema_version 1 `global_dashboard` envelope: a generated stamp, a `projects` array of per-project index entries (each project's name and its `dashboard.md` link), and the five signals with counts and rows, every row carrying its project attribution; the conditional `pending_link_sets` member ([Cross-Board Links](#cross-board-links)) joins under the same nonzero condition as its row and view. `--global` refuses `--dir` and `--project`, and an exported `TASKS_DIR` scopes no `--global` invocation. The aging threshold follows the stuck scan's seam convention: `--aging-days N` overrides the `TASKS_AGING_DAYS` environment value, which overrides the 14-day default, and a malformed value is refused.

## Cross-Board Links

Normative owner: the `tasks` CLI, which owns the verb, the gates, and the read surfaces; the skill's [Cross-Reference Convention](../agents/.agents/skills/task-files/SKILL.md#cross-reference-convention) owns the behavioral rule for when a link may exist.

A link set couples open work across boards: related tasks on different project slices that close together. Every member's task file carries a `**Linked:**` field line in the body, bound only before the `## Work Log` heading exactly like the dependency field forms, holding space-separated `project/TASK-ID` tokens naming the other members. The token grammar is project-qualified (the project segment matches the flat store-slice name charset, the ID segment the task-ID shape), so a link token never collides with a bare dependency token: the two grammars stay disjoint by surface and by shape.

`tasks link <taskfile> <project/TASK-ID>...` is the sanctioned declaration writer: every member's file gains the field naming the other members, written symmetrically in one slice-ordered multi-board operation under the involved boards' locks, with a Work Log entry and a Latest Update refresh per member. Every validation precedes any write, all-or-nothing: unknown project, unknown task ID, self-link, duplicate or malformed token, terminal or archived target, and the `--project`/`--dir` competition refuse together before any member is touched. A declaration is absolute: declaring again from a member replaces that member's field (extending a set rides the edit channel), and unlinking rides the edit channel too, the field being body prose every consumer parses regardless of writer.

The closure gate couples the set: a member's completion close refuses while any linked sibling is non-terminal (archived siblings resolve by header status, so a Cancelled sibling satisfies), `--force` closes anyway and records the override in the Work Log, and `--cancelled` bypasses the gate entirely (cancellation is the unilateral exit). `tasks archive` refuses a member whose linked siblings are non-terminal, with no `--force` escape, so a force-closed member's residue stays visible on `current/` until its set resolves; the remedies are closing or cancelling the siblings, or unlinking through the edit channel. `tasks close <taskfile> --with-linked` is the joint close, the sanctioned answer to the symmetric gate's deadlock: it resolves the symmetric connected component reachable from the named member's field (transitive; already-terminal members are skipped, while the named member's own already-Completed refusal stays), prechecks every member's own closure gates and claim state all-or-nothing (one failing member refuses the set with no member closed; the link class itself is discharged, since closing together is what discharges it), then closes each pending member on its own board in slice order with full closure stamping. A mid-sequence write failure can still leave earlier members closed; the pending-set signal below surfaces the residue.

The read surfaces: the doctor counts two link classes among its twelve, MISSING_MEMBER (a link token on the Linked surface naming no board file, the MISSING_DEP mirror: live In Progress and Blocked declarers fire, Ready and Triage declarers are grandfathered under `--all`) and LINK_ASYMMETRY (a resolved far side that does not name the declarer back, ungrandfathered at every lane because the defect leaves the set half-declared, and inert on non-slice declarers, where no own project/ID identity exists). The frontier renders per-task link state without gating Runnable (links gate closure, not starting): `linked: project/ID (status)` notes beside waiting/unknown in the human view with unknown markers for unresolvable tokens, and an additive `linked` JSON array carrying project, id, status, and a `resolved` flag (`resolved:false` with an empty status for a token naming no board file); the `edges` array stays dependency-only. The bounded `show --project` projection lists the resolved members under its Linked heading, with a doctor-enumeration pointer for unresolved tokens. The global dashboard renders pending sets as its reserved signal: the `Pending link sets` Summary row and view appear only while a set pends (a set is pending while any member is non-terminal, and unknown members keep their set pending), the view carrying per-set member rows with Project attribution, member statuses, and unknown-member markers; the `pending_link_sets` JSON member joins under the same nonzero condition, and at zero pending sets the parent renders exactly as before and the member is absent.

## Concurrency Machinery

Normative owner: the `tasks` CLI write verbs; the skill's [Concurrency and Multi-Session Safety](../agents/.agents/skills/task-files/SKILL.md#concurrency-and-multi-session-safety) section carries the behavioral core these mechanisms enforce.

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

### The Tasks CLI Verb Inventory

Normative owner: the `tasks` CLI itself; `tasks --help` is the authoritative inventory. The skill's board-access mandate scopes every board operation to these verbs.

In this environment the tool is the `tasks` command (on `PATH` at `~/.local/bin/tasks`):

- `tasks init [--dir DIR] [--project NAME]` scaffolds the board (dashboard, `current/`, `archive/`) at its resolved location; unpinned init inside a project under the dev root initializes the project's central-store slice at `$TASKS_DEV_ROOT/tasks/<project>`, named by the project's `.tasksrc` pin or the derivation, with `--project NAME` naming that slice directly, and no local directory is created beside the project; when nothing resolves, init refuses with the named no-board error instead of scaffolding anything (the legacy local-board scaffold is retired)
- `tasks render` rebuilds `dashboard.md` under a `flock` on the board's lock file (`.lock` in the store slice); the derived `Last updated` is the newest **Updated** timestamp among tasks, not wall-clock time
- `tasks claim <taskfile>` / `tasks release <taskfile>` perform the `O_EXCL` claim (writing **Owner**) and its reverse, then render
- `tasks set <taskfile> Key=Value...` updates canonical header fields (refreshing **Updated**) and renders; unknown keys are rejected with exit 1 before any write, an empty value (`Key=`) deletes the field instead of writing an empty line (except `Updated=`, which refreshes the timestamp rather than deleting the field the dashboard depends on), and **Status Reason** is coupled to **Status**: a Blocked/Cancelled status requires a non-empty reason (same call or already on the file), leaving those states drops it automatically, and a non-empty reason paired with any other status is refused; the CLI-owned header fields take no direct writes (**Created**, **Updated**, **Completed**, **Duration**, and **Latest Update** are stamped only by the CLI's own operations, **Owner** is claim-owned through `tasks claim` / `tasks release`, and terminal closure refuses with a redirect: **Status=Completed** must go through `tasks close` and **Status=Cancelled** through `tasks close --cancelled`), so neither terminal status carries hand-derived closure data
- `tasks close <taskfile> [--cancelled] [--force] [--with-linked]` performs the terminal closure in one locked write, then renders: plain close sets **Status: Completed**, **Completed** from the CLI clock, the elapsed **Duration** derived from the Work Log anchors (`N/A` when they cannot produce a span), and **Updated**, dropping **Status Reason** and releasing any claim (a terminal task owns nothing: **Owner** is cleared and the sidecar dropped), and refusing the closure before any write when the Success Criteria carry unticked boxes, a criterion whose evidence pointer in either recognized form names a target missing under the board's `reports/` namespace or escaping it through a `..` path segment without a documented `(exception: ...)` on the same line, or a child task declared on a dedicated dependency surface is still open; a Success Criteria line marked `- ~ [ ] ` is a **superseded annotation** that counts as resolved for the gate while staying visibly unfulfilled, so a close that passes on ~-marked criteria records them in its Work Log entry as superseded and the `--force` override note carries the superseded list alongside the overridden findings, and the dedicated dependency surfaces are the `## Dependencies` section, the template's `**Dependencies:**` field lines, and explicit `**Child tasks:**` declaration lines, so prose citations in Work Log entries, risk notes, and report digests never block closure (`--force` closes past the gate and records the override in the Work Log); `--cancelled` sets **Status: Cancelled** with the same **Duration** and **Updated** stamps but no **Completed** field, keeping the **Status Reason** already on file and refusing the closure before any write when the file carries no non-empty **Status Reason** (the header contract ties the reason to Blocked/Cancelled; set the reason while Blocked and it survives the closure); `--with-linked` closes the whole linked set instead of one task, prechecked all-or-nothing (see [Cross-Board Links](#cross-board-links))
- `tasks stamp <taskfile>` re-stamps an already-Completed task's closure (**Completed**, **Duration**, **Updated**) from the CLI clock and Work Log anchors, then renders; `--repair` inspects each stamped timeline field (**Updated**, **Duration**, **Completed**, **Latest Update**) against its canonical shape and re-stamps only the malformed ones, on any task, re-stamping **Completed** from the clock on a Completed file and deleting it on an open one, the sanctioned repair for a malformed CLI-owned header field no other CLI write can fix
- `tasks archive <taskfile>` moves a terminal (Completed or Cancelled) task file from `current/` into `archive/` under the board lock, dropping any claim sidecar, then renders; non-terminal tasks are refused, and the link gate refuses a task whose linked siblings are non-terminal (see [Cross-Board Links](#cross-board-links))
- `tasks link <taskfile> <project/TASK-ID>...` declares a cross-board link set: every member's file gains the symmetric **Linked:** field in one slice-ordered multi-board write under the involved boards' locks, with a Work Log entry and a Latest Update refresh per member, every validation (unknown project, unknown task ID, self-link, duplicate or malformed token, terminal or archived target) preceding any write; unlinking rides the edit channel (see [Cross-Board Links](#cross-board-links))
- `tasks new --name <Name>` creates a task file with canonical header fields in the resolved board (the project's store slice for mapped projects), assigns the Task ID itself (the prefix derived from the board name; see [Task ID Format](#task-id-format)), prints the assigned ID and the created path, then renders; `--status` accepts only Triage or Ready (deeper states are lifecycle positions reachable through set and close, and a test board pinning the clock seam may create them for fixtures); `--id` and `--force` are removed: the ID is never caller-chosen
- `tasks edit <taskfile> --section <heading> [--append] [<file>|-]` replaces or appends a section body (the lines from its heading to the next same-or-higher-level heading) from a file or stdin, creates a missing template-defined section at its canonical template position when one is named, refreshes **Updated** and renders, all as one serialized operation under the same lock; body lines may carry headings strictly deeper than the section's own level (the template's `### Decision Log` inside `## Technical Approach`, `### Task` entries inside `## Task Breakdown`), while same-or-higher-level headings are refused; this is the manager's channel for body prose (see [Serialized Task-File Body Edits](../agents/.agents/skills/task-files/SKILL.md#serialized-task-file-body-edits) and [Agent Write Path](../agents/.agents/skills/task-files/SKILL.md#agent-write-path))
- `tasks log <taskfile> [--from <worker>] "<message>"` appends a Work Log entry whose heading is `### <timestamp>: <from>: <first line>`, refreshing **Updated** and rendering, all as one serialized operation under the same lock; dispatched agents pass `--from` with their agent identifier to record interim progress (see [Agent Write Path](../agents/.agents/skills/task-files/SKILL.md#agent-write-path))
- `tasks report <taskfile> --slug <slug> [--from <worker>] --digest "<line>" [<file>|-]` deposits a report file under the board's `reports/` directory in the store slice and appends its link+digest Work Log entry, refreshing header fields and rendering, all as one serialized operation under the same lock; dispatched agents pass `--from` with their agent identifier to deposit their final report (see [Agent Write Path](../agents/.agents/skills/task-files/SKILL.md#agent-write-path))
- `tasks show <taskfile> [--tail N] [--json] [--section <heading>] [--raw]` prints header fields, Latest Update, and the last N Work Log entries (default 10); `--json` prints the full structured snapshot, `--section` prints one section's canonical body, and `--raw` prints the whole file byte-exact, the escape hatch when no projection fits; strictly read-only: no lock, no render, no header refresh
- `tasks show <taskfile> --project [--entries N] [--bytes N] [--role <name>] [--json]` is the bounded default re-read: the seven-element projection (verbatim header block plus the live-claim Restrictions line, Objective digest, open and superseded Success Criteria verbatim, decision titles and dates, the latest three Work Log entries capped at 512 bytes each, degrading to 384 under ceiling pressure with the newest entry always surviving, the last three report digest lines, open dependency lines, and the linked members) at a 4 KB target and an 8 KB ceiling with every elision marked and naming its escape hatch; restriction-bearing content survives every bound, `--entries`/`--bytes`/`--role` override the CLI-owned bounds (worker default; scout compact), and `--json` carries the same content as a schema_version 1 record; strictly read-only
- `tasks list [--dir DIR] [--project NAME] [--json] [--live] [--lane NAME] [--limit N] [--offset N]` is the read-only board listing in dashboard lane order; `--live` selects the live working set (non-archived, Status neither Completed nor Cancelled, the doctor/frontier/stuck predicate), `--lane` filters one lane, `--limit`/`--offset` page the sorted set, and `--json` emits the schema_version 1 payload with logical fields and owner and claim restrictions included
- `tasks reports <taskfile> [--json] [--include-body] [--limit N] [--offset N]` is the read-only report index for one task with Work Log provenance (stamp, from, digest); `--include-body` adds report bodies (`--json` only) and `--limit`/`--offset` page by sequence
- `tasks export [--dir DIR] [--project NAME] [--format jsonl] [--include-reports]` is the lossless JSONL export of the board's task files, reports added by `--include-reports`: raw content plus a `final_newline` flag reconstruct every file byte-exactly
- `tasks lint [--dir DIR] [--project NAME] [--verbose]` is the read-only board lint (sections, header shape, reason coupling, dead report links, checkbox drift, claim/archive hygiene, commit reachability); it exits 1 on hard findings and `--verbose` lists every advisory
- `tasks doctor [--dir DIR] [--project NAME] [--json] [--all]` runs the read-only diagnostics for the twelve stable problem-code classes (DUPLICATE_ID, FILE_NAMING, STATUS_REASON, STALE_CLAIM, MISSING_DEP, DEP_CYCLE, MISSING_MEMBER, LINK_ASYMMETRY, DEAD_REPORT_LINK, DASHBOARD_DIVERGENCE, PARENT_DIVERGENCE, ORIGIN_UNRESOLVABLE), grandfathered to fire only on the live working set; `--all` also lists the grandfathered findings under a `GRANDFATHERED` marker with their own count, and the verb always exits 0 (lint enforces)
- `tasks frontier [--dir DIR] [--project NAME] [--json]` computes the read-only dependency-ready frontier and graph over the shared dependency-token scan: a live Ready task whose resolvable dependencies are all terminal is Runnable (derived, reported beside the declared status), linked members render per task without gating Runnable (links gate closure, not starting), and `--json` emits the schema_version 1 payload (tasks plus the from->to dep edges)
- `tasks claims [--dir DIR] [--project NAME] [--json]` is the read-only claim sweep for recovery: every sidecar with owner, generation, created stamp, and state (fresh, expired, legacy, orphan, terminal) plus a summary; the manager's staleness report
- `tasks events [--dir DIR] [--project NAME] [--json] [--class recovery|audit|cost] [--type T] [--task REL] [--limit N]` reads the append-only typed event ledger, the claim lifecycle (claim.acquired, released, expired, recovered, migrated) and attempt provenance (attempt.started, completed with the pass/fail/not-run/error/cancelled taxonomy); invalid records fail the read with `EVENT_CORRUPT`
- `tasks stuck [--dir DIR] [--project NAME] [--logged-events N] [--stall-minutes N] [--repeat-identical N] [--unchanged-failure N] [--h3-horizon-minutes N] [--token-budget N] [--metrics-ledger PATH]` runs the read-only stuck scan, flag and evidence only (no lock, no render, no header refresh): H1 no-checkpoint-progress, H2 repeated-identical-recorded-actions, and H3 unchanged-failure-retries over the task files plus the typed event ledger, H4 tokens-without-state-change over the invocation ledger the `TASKS_STUCK_METRICS_LEDGER` seam names, extracted and rolled up by `task-metrics`, inactive with a printed note when the seam is unset or the ledger is absent; every `TASKS_STUCK_*` threshold carries an env override with a one-shot flag mirror (flag > env > default, defaults calibrated and documented in usage), missing layers degrade with printed notes, exits 0 with or without flags and 1 on hard errors only (the doctor's contract), and a flag escalates to a one-shot scout investigation by manager convention, never an automatic action
- `tasks projects [--json] [--limit N] [--offset N]` is the store-level project discovery read from any cwd with no board resolution (the store root resolves from `TASKS_DEV_ROOT` alone; `--dir`, `--project`, and an exported `TASKS_DIR` scope no invocation): it lists every structurally existing project (the slice directories carrying `current/`, the same structural rule board resolution and the lint consult enumerate), one row per project with its name, its store path, and the one-line description read from the slice's `description.txt`; `--json` emits the schema_version 1 `projects` envelope with `project_row` entries and `--limit`/`--offset` paging, and `tasks projects --describe <project> "<text>"` sets or replaces that one-line description under the target slice's board lock (unknown or malformed project names, empty text, and embedded newlines are refused; no task file, no dashboard, no render)

## Task File Template

Normative owner: `tasks new` writes this template's four-section initial scaffold (Objective, Success Criteria, Work Log, Execution Log, with prefilled stubs) and `tasks edit` enforces the full section registry, creating a named-but-missing section at its canonical slot; the behavioral rules for the content the sections carry live in the skill's Task File Structure sections.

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

### Task [PREFIX-N]: [Name]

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

## Task ID Format

Normative owner: the skill's Task ID Format rule; breakdown entries cite real system-assigned IDs.

Every task ID is flat: `PREFIX-N`, with `N` sequential per prefix and no zero-padding (`AUTH-1`, `AUTH-2`, `API-14`). The prefix derives from the project (board) name, uppercased and sanitized to letters, and is uniform per board ([Prefix Derivation](#prefix-derivation)). Creation is the only minting surface: `tasks new` allocates the board prefix's next number and prints the assigned ID; the ID is the system's output, never a request.

| Concept | Example | Note |
|---------|---------|------|
| Flat per-board sequence | `TASKS-36`, `TASKS-37` | Sequential numbers in one uniform per-board series |
| Parent-child pair | `TASKS-36` declares `TASKS-37` | Both IDs stay flat; the relation lives on `TASKS-36`'s dependency surface (a `**Child tasks:** TASKS-37` line), not in the IDs |

Placeholder labels (`A`, `B`, `C`, `Task 1`, `Task 2`) or dot-and-letter suffixes (`AUTH-1.A`) MUST NOT substitute for a Task ID. Every task and subtask, including closure-spawned work and child task files, MUST cite a real system-assigned Task ID and carry a descriptive name; breakdown entries never compose IDs, because creation mints them.

**Grandfathered IDs.** Boards that predate the flat contract keep their older shapes: hierarchical IDs (`ORCH-4-6-8`, `TASKS-1-3`) and topical prefixes (`LRU-`). Every read and write verb resolves those shapes unchanged; only `tasks new` mints IDs, and it mints flat ones. Because the ID series derives from the board name at creation, renaming a board starts a new series and its old series stays grandfathered (the board-name-stability assumption).

### Prefix Derivation

The prefix is not chosen: `tasks new` derives it from the project (board) name, uppercased and sanitized to letters, and every ID a board mints carries the same prefix.

| Project name | Derived prefix |
|--------------|----------------|
| `tasks` | `TASKS-` |
| `dotfiles` | `DOTFILES-` |
| `pi` | `PI-` |

Topical and custom prefixes (for example `AUTH-`, `LRU-`) exist only as grandfathered shapes on existing boards; new creation is uniform, and grouping tasks by topic is the dashboard's job, not the prefix's.

## Task Lifecycle States

Normative owner: the skill's triage-to-ready and completion sections own the behavioral transitions; `tasks set` performs the non-terminal transitions, `tasks close` and `tasks close --cancelled` the terminal ones (Completed and Cancelled), and `tasks claim`, `tasks release`, and `tasks archive` perform none, writing the Owner field or moving a terminal task's file without a Status change.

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
| Work begins on a Ready task | Ready → In Progress | `tasks set` writes the Status change and the row moves to the In Progress lane in the same render |
| A coordination (parent) task begins executing a Ready child (directly or via dispatch) | child: Ready → In Progress | the manager runs `tasks set` on the child and its row moves to the In Progress lane in the same render |
| Task becomes blocked | In Progress → Blocked | `tasks set` moves the row to the Blocked/Cancelled lane in the same render; the Status Reason is recorded in the task file, never the dashboard |
| Blocked task can proceed | Blocked → Ready or In Progress | `tasks set` moves the row back to the matching lane in the same render |
| All acceptance criteria met and Simplify and Review Loop converged | In Progress → Completed | `tasks close` stamps Status, Completed, and Duration; the row moves to the Completed lane in the same render |
| Task no longer needed | Any state → Cancelled | `tasks close --cancelled` moves the row to the Blocked/Cancelled lane in the same render; the Status Reason is recorded in the task file, never the dashboard |
