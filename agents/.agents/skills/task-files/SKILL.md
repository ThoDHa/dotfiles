---
name: task-files
description: "Task file protocol covering the central task store, dashboard board, task IDs, child task files, checkpoint slicing, the agent reports namespace, and the tasks CLI. Use ONLY when the user explicitly requests task files, a task board or dashboard, in-depth documentation of work such as full reports, activates Manager Mode (a loading trigger only: the activation never creates task files, it triggers only the Large Task Offer gate), or themselves mentions dashboard.md or the task store. The mere presence of a board (a `.tasksrc` config, a derivation resolving to a store slice, or a legacy local `.tasks/` directory that `tasks init` no longer creates) in the project or in tool output does NOT activate this skill."
---

> Manager Mode mechanics are defined in the `delegation` skill. Load it when Manager Mode activates.

# Task File Protocol

## Scope

This specification defines requirements for creating and managing task files during complex operations, in both Manager Mode (Delegating) and Manager Mode (Solo).

### Tone and Voice Policy

- All sections follow the `core` rule's Formal Output Standards: professional, formal tone, no character voice.
- Exception: agent-authored content in the report flow records agent output verbatim, regardless of tone: the agent's digest line in its Work Log entry ([Agent Report Entries](#agent-report-entries)) and the linked report file under `reports/` ([Reports Namespace](#reports-namespace)).

---

### The Human Reference

The reference half of this protocol (the store layout and project mapping, the dashboard format specification, the naming convention, the full task file and report templates, the ID tables and lifecycle states, and the tasks CLI verb inventory) lives as plain human documentation at [task-files reference](../../../../docs/task-files-reference.md), outside every LLM loading path: no harness discovery mechanism reads it. This skill is the complete behavioral protocol; the reference serves the user and the protocol record, and each of its parts cites its normative owner. Where the two disagree, this skill and the `tasks` CLI govern.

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

A project has a board when its `.tasksrc` config or its derivation resolves a store slice; the resolving pin, the slice, or a legacy local `.tasks/` directory (inert residue from prior sessions or other work: `tasks init` scaffolds store slices only) does NOT activate this protocol. Implementations MUST NOT load this skill, create task files, or update the dashboard merely because a board resolves or board artifacts appear in tool output (listings, glob results, context hints). Usage begins ONLY through the explicit triggers in [Creation Triggers](#creation-triggers); absent such a trigger, track work with TodoWrite and leave the mapped board untouched.

### Large Task Offer

When a task generates 4 or more todos, implementations MUST offer task file tracking separately from the execution approach prompt: after the user chooses Sequential, Parallel delegation, or Parallel with worktrees, ask whether to track the work in a task file, and create one ONLY on explicit confirmation. Declining task files does NOT change the chosen execution approach.

---

## Board Access Rides the Tasks CLI

All board access rides the `tasks` CLI invoked from the session's current cwd, project-pinned from any cwd through `--project NAME`, or store-wide through `tasks dashboard --global`, the sanctioned store-root read ([The Global Dashboard](../../../../docs/task-files-reference.md#the-global-dashboard)), in every session and role, the manager included: every board read goes through the CLI read projections (`tasks show`, `tasks list`, `tasks reports`, `tasks frontier`, `tasks stuck`, `tasks export`, `tasks dashboard --global`, `tasks projects`, `tasks lint`, `tasks doctor`, `tasks claims`, `tasks events`) and every board write through the CLI write verbs (`tasks init`, `tasks render`, `tasks new`, `tasks set`, `tasks edit`, `tasks log`, `tasks report`, `tasks claim`, `tasks release`, `tasks reclaim`, `tasks link`, `tasks close`, `tasks stamp`, `tasks archive`, `tasks projects --describe`); together the two enumerations name the full current verb surface, and `tasks --help` is the authoritative command inventory.

The `tasks` channel never requires a cd: board reads and writes run from the session's current cwd, with `--project NAME` pinning the target board from any cwd. Cd-ing into a project directory before `tasks` invocations is an anti-pattern to avoid. Dispatched agents keep their working cwd for repo and file access (fence scope) and pass `--project` for board access; the two concerns are separate.

Sessions MUST NOT go looking for the tasks store directory: no `ls`, `find`, glob, or path-guessing against the store root, no inspecting it with `git` or any file tool, and no reading task-storage files directly; a question the projections seem unable to serve routes to a rawer CLI read ([CLI Required and the Raw Escape Hatch](#cli-required-and-the-raw-escape-hatch)), never to the filesystem. The store layout the [task-files reference](../../../../docs/task-files-reference.md) documents exists so implementations understand the system, not so they can navigate it by hand: knowing the store root's location authorizes nothing.

The dashboard is derived data: never hand-edited, rebuilt only by `tasks render`.

The retained carve-outs are exceptions to this mandate, not contradictions: the research-deposit direct write and its retained direct read ([Agent Write Path](#agent-write-path), [CLI Required and the Raw Escape Hatch](#cli-required-and-the-raw-escape-hatch)) reach only the reserved `research/` subtree the CLI cannot serve yet, and the `tasks show --raw` and `tasks reports` escape hatches are CLI reads, outside store-directory access altogether. Store-repository git operations are human-owned, covered by no carve-out: sessions never git-operate the tasks store, no commit, push, or status inspection, and a session needing a store git act routes the request to the user, whose sanction or whose own hands perform it; the CLI performs no git writes, so store git discipline cannot ride a verb.

## Reports Namespace

Verbatim agent reports live as files under the board's `reports/` directory in the store slice, deposited through `tasks report`, not inline in task files; the layout diagram and its component table are human documentation in the [task-files reference](../../../../docs/task-files-reference.md#reports-namespace-layout).

- **Permanent.** Report files are cumulative records that only grow; [Content Preservation](#content-preservation) applies in full, and the ONLY permissible deletion is a user's explicit and specific command.
- **Never move on archive.** Reports are keyed by task filename, not by file location: when a task file moves from `current/` to `archive/`, its reports stay in place. Because `current/`, `archive/`, and `reports/` are siblings, the relative link `../reports/<taskfile-basename>/<NN>-<slug>.md` written in a task file resolves identically from both directories.
- **Exempt from task-file rules.** Report files are not task files: they carry no canonical header fields, are never registered in the dashboard, follow the reference layout rather than the [File Naming Convention](../../../../docs/task-files-reference.md#file-naming-convention), and have no lifecycle states. The rules that bind them are that layout, the [Report File Template](../../../../docs/task-files-reference.md#report-file-template), and permanence.
- **Referenced, never inlined.** Task files reference reports only by that relative link plus a digest, per [Agent Report Entries](#agent-report-entries) and [Cross-Reference Convention](#cross-reference-convention); the link is opaque provenance, and the body is read through `tasks reports <taskfile> --include-body --json`, never by opening the linked path.
- **Recon reports.** Exploration agents deposit their findings as a `01-recon` report (slug `recon`) under the parent task's directory via the same command; child tasks then reference that report from their **Files to Review** lists, keeping reconnaissance a shared artifact instead of per-child duplication. When planning fans the breakdown out into parallel children with overlapping territory, depositing this artifact is the default, with the exceptions defined in [Triage to Ready Planning Phase](#triage-to-ready-planning-phase). A **Files to Review** entry naming a report is opaque provenance for humans: its content is read through `tasks reports <taskfile> --include-body --json`, not by opening the linked path.
- **Research deposits.** Research agents dispatched without a task file deposit under the reserved `research/` key, the sole exception to `<taskfile-basename>` keying (collision-proof because the [File Naming Convention](../../../../docs/task-files-reference.md#file-naming-convention) reserves the leading Task ID component, so no task file can be named `research.md`): the file lands at `<store-slice>/reports/research/<NN>-<slug>.md`. `NN` is assigned in deposit order within `research/`, one past the highest existing `NN` and never reused, mirroring the `tasks report` sequence semantics so future CLI support reuses the rule unchanged. The [Report File Template](../../../../docs/task-files-reference.md#report-file-template) applies, with the title's key segment and the **Task:** line naming the research subject in place of the task-file basename. Because `tasks report` requires a resolvable task file, the deposit is a direct file write that MUST NOT overwrite an existing file <!-- task-access-sanctioned: retained direct write until a CLI research-deposit path lands (verb map, deviation table trigger b) -->.

Each deposited report file follows the minimal report body contract: a title of the form `# Report: [Task ID or task file basename]: [slug]`, then the **From:**, **Date:**, and **Task:** lines, then the `Findings`, `Decisions`, `Blocks`, and `Next` sections in that order. `Findings` MUST carry substantive content; the other three sections MUST be present even when their content is only "none". The full [Report File Template](../../../../docs/task-files-reference.md#report-file-template), with placeholder guidance for every section, is human documentation in the reference.

---

## Concurrency and Multi-Session Safety

This section applies ONLY when two or more sessions may operate on the same board (one store slice) concurrently through the tasks CLI's write verbs, every one of which serializes under the board's exclusive lock; in the single-session case the single-writer discipline stands and this section does not apply. When applicable, it governs and supersedes any single-session edit instruction.

Sessions do not share memory, and every session rewrites `dashboard.md` on each state change, so naive concurrent edits produce lost updates. Two hazards exist: shared-aggregate contention (many sessions writing the single board) and same-task contention (two sessions claiming one task file). Every shared mutable file MUST have exactly one writer at any instant, enforced structurally:

### Derived Dashboard with Serialized Mutation

1. **Task files are the source of truth.** The dashboard MUST be rebuildable in full from the task files' canonical header fields, with no state living only on the board.
2. **No direct edits.** Sessions MUST NOT edit `dashboard.md` in place; every change is a regeneration the CLI write verbs own.
3. **Serialized regeneration.** Every change lands as one serialized operation under the board's exclusive lock, which the CLI write verbs hold for the operation's span and release afterward; regeneration is an idempotent full rebuild, so concurrent sessions serialize harmlessly.
4. **Process-held, never agent-held.** Implementations MUST NOT hold the lock across LLM tool calls, model turns, or agent reasoning: the lock belongs to the regenerating process for the single operation, and an agent-held lock deadlocks other sessions when a session is abandoned.

### Atomic Task Claiming

A session MUST claim a task through `tasks claim` before beginning work on it when sessions may share a board, and MUST release ownership when it finishes or is known to have exited, so abandoned claims do not strand work. The claim is the atomic gate: sessions that lose it MUST NOT proceed and select other work or defer, and the **Owner** header field mirrors the holder. The full mechanics (the exclusive-create sidecar, generation tokens, session identity, and the tokened release and recovery arms) are documented in the [task-files reference](../../../../docs/task-files-reference.md#atomic-task-claiming).

### Serialized Task-File Body Edits

Body prose reaches a task file only through `tasks edit <taskfile> --section <heading> [--append] [<file>|-]`, serialized under the board lock; direct edit-tool writes to a task-file body are barred for every writer, because a hand write bypasses the lock the channels hold and races as a lost update. Work Log appends, report deposits, and canonical header fields keep their own channels (`tasks log`, `tasks report`, `tasks set`). The channel covers free-form planning prose exactly as it covers every other template section: a section the [Task File Template](#task-file-template) defines but the file does not yet carry (the fresh-scaffold case) is created by naming it, landing at its canonical template slot; body headings strictly deeper than the section's own level are accepted (the template's nested subsections), headings at or above that level are refused as boundary injections, and sections outside the template are unknown and refused. The planner's planning-section writes ride the same channel, defined once in the [Agent Write Path](#agent-write-path)'s planner channel, and replace mode reconciles with [Content Preservation](#content-preservation) the same way the [Latest Update field](#latest-update-field) does.

### External Tooling Dependency

The landed `tasks` CLI is the mutation tool this section requires: every CLI write verb that writes a task file or the dashboard performs the lock-rebuild-release cycle, holding the board's exclusive lock for the operation's span and releasing it on process exit (the sole write verb outside this class, `tasks projects --describe`, takes the lock to write the project description and renders nothing), and `tasks claim` provides the atomic claim with its generation-token release and recovery arms, so concurrent operation rides the CLI and MUST NOT fall back to hand writes or to single-session operation. The verb-by-verb inventory of the `tasks` command (on `PATH` at `~/.local/bin/tasks`) is documented in the [task-files reference](../../../../docs/task-files-reference.md#the-tasks-cli-verb-inventory).

Serialization does not weaken [Real-Time Updates](#real-time-updates): write the owning task file as work occurs, then trigger a regeneration at once, under the [no-direct-edits rule](#derived-dashboard-with-serialized-mutation) and the `tasks` write verbs.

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

A reference from one task to *another task* MUST exist only when a real structural relationship justifies it, exhaustively: a declared **Dependencies** field, a parent ↔ child task-file link ([Child Task Files](#child-task-files)), a deferred-work link from a closing task's Final Summary ([Deferred Work Capture at Closure](#deferred-work-capture-at-closure)), or a cross-board link set declared on the dedicated **Linked:** field ([Cross-Board Links](../../../../docs/task-files-reference.md#cross-board-links)). Implementations MUST NOT reference another task outside these cases: no "see also" links, no restating another task's content, no cross-links between tasks that merely touch the same area. When in doubt, omit.

A link set is the closure-coupling reference case: the `tasks link` verb writes every member's **Linked:** field symmetrically with `project/TASK-ID` tokens (the field is body prose, so unlinking rides the edit channel), a member's completion close refuses while any linked sibling is non-terminal, and joint closure of a set is `tasks close --with-linked`; the field's grammar, the verb's contract, and the gate and read surfaces are human documentation in the [task-files reference](../../../../docs/task-files-reference.md#cross-board-links).

Links to report files under the board's `reports/` directory in the store slice are sanctioned without further justification and are opaque provenance, not a reading route: a task's links to its own reports, and a child task's reference to the parent's `01-recon` report, are links to artifacts keyed to the owning task file, in the `../reports/...` relative form required by [Reports Namespace](#reports-namespace), and their bodies are read through `tasks reports <taskfile> --include-body --json`, never by opening the linked path; they are not task-to-task references. The normative path-to-CLI translation: a link of the form `../reports/<basename>/<NN>-<slug>.md` is consumed as `tasks reports <basename> --include-body --json`, where `<basename>` is the owning task file's basename and the `NN`-`<slug>` tail identifies the deposit; the link text is human provenance and is never presented as a servable read. Links to another task's *file* remain restricted exactly as above.

### Latest Update Field

Every task file MUST carry a **Latest Update** field in its header, directly below the status block and above the Table of Contents. It holds a single entry (the most recent notable change), NOT a running list, and MUST contain all three of:

- A timestamp (`YYYY-MM-DD HH:MM`)
- A terse one-line summary of what changed
- A markdown link to the detailed record: by heading title for in-file records (the relevant Work Log entry, Decision Log decision, Progress Log, Failed Approach, or Execution Log milestone), or the `../reports/...` relative link for a deposited report file (see [Reports Namespace](#reports-namespace))

When the detailed record is a deposited report file, the canonical format is the form `tasks report` writes: `[YYYY-MM-DD HH:MM] <digest> ([report](../reports/<taskfile-basename>/<NN>-<slug>.md))`.

It is a live pointer, refreshed in place whenever a more recent notable change occurs. Refreshing it does NOT violate [Content Preservation](#content-preservation): the full cumulative history remains in the log section it links to; only the pointer moves.

### Child Task Files

A Task Breakdown subtask MAY be tracked inline or as a *child task file*: a link to a separately-tracked task file. A child task file is an ordinary task file created through `tasks new` exactly like any task: the flat Task ID the CLI assigns and prints is its handle (see [Task ID Format](#task-id-format), which owns the placeholder prohibition), it carries a descriptive name, the parent-child relation lives on the parent's dedicated dependency surface, and nesting survives as Dependencies chains (a child may itself declare children) rather than ID segments.

A child task file MUST be registered in the master index dashboard and move between tables as its own state changes, exactly like a standalone task; implementations MUST NOT track a child solely within its parent's breakdown. The parent entering In Progress does NOT cascade: each child remains in Ready until execution of that child actually begins, at which moment the manager MUST transition it Ready → In Progress. A child MUST reach Completed or Cancelled before the parent may close (see [Completion Protocol](#completion-protocol)). The parent declares its child task files on a dedicated dependency surface (the `## Dependencies` section, a `**Dependencies:**` field line, or a `**Child tasks:**` declaration line); the closure gate reads those surfaces only, so citing a child by ID in prose is never a dependency declaration.

### Coordination Tasks and Work Documentation Ownership

**The child task file owns the work record.** All documentation of the child's work (Work Log, Decision Log, Execution Log, Progress Log, Simplify and Review Loop records) lives in the child, written in real time exactly as for a standalone task.

**The parent task file is a coordination task.** A parent that breaks work across children is an orchestration record: sequencing children by dependency, dispatching and tracking them, and handling conflicts between them (shared-file contention, shared state, integration order, including any worktree isolation used to keep conflicting children parallel, per the `delegation` skill). The parent's Work Log records coordination activity, not the granular per-child work. Implementations MUST NOT duplicate a child's work log into the parent, and MUST NOT record a child's work only in the parent.

---

### Task File Template

The full task file template (the canonical header fields, the section registry `tasks edit` enforces, and the shape of every section from Table of Contents to Final Summary) is human documentation in the [task-files reference](../../../../docs/task-files-reference.md#task-file-template). `tasks new` writes the four-section initial scaffold (Objective, Success Criteria, Work Log, Execution Log, with prefilled stubs), a template-defined section named before it exists lands at its canonical slot through `tasks edit`, and the behavioral rules for the content those sections carry are the [Task File Structure](#task-file-structure) sections above.

---

## Task ID Format

Every Task ID is flat: `PREFIX-N`, with `N` sequential per prefix and no zero-padding. The prefix derives from the project (board) name, uppercased and sanitized to letters, and is uniform per board; topical grouping is the dashboard's job, not the ID's. The ID is the system's output: `tasks new` assigns it at creation and prints it, and no verb takes a caller-chosen ID at creation. Parent-child relations are expressed through the parent's dependency surface, never through the ID grammar. Placeholder labels and dot-and-letter suffixes MUST NOT stand in for a real Task ID: every task and subtask, closure-spawned work and child task files included, carries a real system-assigned ID and a descriptive name.

**Grandfathered IDs.** Existing boards keep their older shapes: topical prefixes and hierarchical IDs (for example `LRU-4`, `ORCH-4-6-8`) resolve unchanged for every read and write verb, and creation alone mints flat IDs; because the ID series derives from the board name at creation, renaming a board starts a new series and its old series stays grandfathered (the board-name-stability assumption). The flat worked ID table and the prefix-derivation rule are human documentation in the [task-files reference](../../../../docs/task-files-reference.md#task-id-format).

## Triage to Ready Planning Phase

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

Large tasks SHOULD be decomposed so work reaches verifiable, working states at intermediate points. A **checkpoint** is a slice of the task that, once done, is independently built, tested, reviewed, and demonstrable, letting drift and integration errors surface at slice boundaries instead of at the end. Each checkpoint is realized as a **child task file** with its own flat Task ID, dashboard lifecycle, TDD Workflow, and converged Simplify and Review Loop; no new tracking construct exists.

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
| Contract | `WEB-1` | Define the data-access interface | Interface compiles and is agreed |
| Web slice | `WEB-2` | Build pages against a mocked data layer | Pages work, tested against the mock |
| Data slice | `WEB-3` | Build the real data layer against the interface | Data layer tested in isolation |
| Integration | `WEB-4` | Wire pages to the real layer, remove mock | End-to-end flow works, tested |

`WEB-2` and `WEB-3` share no files and MAY run in parallel; `WEB-4` declares Dependencies on both, and each slice codes against `WEB-1`'s shared contract.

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
- Task status updates follow [Index Maintenance](../../../../docs/task-files-reference.md#index-maintenance) synchronization rules

**Dashboard Synchronization:** the dashboard MUST reflect task file changes immediately, through the serialized path of [Concurrency and Multi-Session Safety](#concurrency-and-multi-session-safety) when sessions may share the directory. Users should be able to open a task file at any moment and see current status, not outdated information.

### Agent Report Entries

Dispatched agent reports follow the reports-as-files mechanism:

- The agent deposits its full report through `tasks report` as a file under the board's `reports/` directory in the store slice, following the [Reports Namespace](#reports-namespace) layout and the [Report File Template](../../../../docs/task-files-reference.md#report-file-template).
- When the deposit is made via `tasks report`, the command appends the Work Log entry itself: a heading of the form `### [Timestamp]: [Agent Name]: Report` carrying exactly the agent-supplied digest and the `../reports/...` link, then refreshes the header fields and renders the dashboard.
- When the report is recorded in a manager-written dispatch entry ([Task File Template](../../../../docs/task-files-reference.md#task-file-template)), the **Report:** and **Digest:** fields carry the same two things: the relative link and the digest line, spelled exactly as the `tasks report` command writes them; the link is opaque provenance whose body is read through `tasks reports <taskfile> --include-body --json`.
- **Manager Analysis** is the manager's independent reading of the report and the check on the agent's digest, never a restatement; the [Verbatim Recording Requirement](#verbatim-recording-requirement) owns the no-copy rule.

### Agent Write Path

A dispatched agent's board writes are exactly the tasks CLI channels below (`tasks log` and `tasks report`) plus the retained research-deposit exception (the direct file write into the reserved `research/` namespace per the [Reports Namespace](#reports-namespace)); anything else, any hand write included, is forbidden. The store geometry backs the rule: board files live in the central store outside every project workspace, and the enforcement posture is harness-split. Under opencode, the dispatched fleet agents carry the store-root read and edit denies in their frontmatter permission maps, with the narrow research-subtree allows recorded in the verb map, so direct store access is map-blocked for every dispatched role while the manager stays exempt as the sanctioned maintenance surface. Under pi, no extension denies the store root: the flag-gated task-storage-isolation guard keys `.tasks`-named paths in dispatched json-mode children only, protected-paths covers `.env`, `.git`, and `node_modules` only, and the workspace-fence store extra-root deliberately admits the store so the tasks CLI command lines pass the bash scope pass; direct store access in pi sessions therefore rests on this protocol and the fence scope, with the store git history as the audit trail:

- Interim progress: `tasks log <taskfile> --from <agent-identifier> "<message>"` appends a Work Log entry as one serialized operation under the lock.
- Final report: `tasks report <taskfile> --slug <slug> --from <agent-identifier> --digest "<line>" [<file>|-]` performs the report-file write, the Work Log entry, the header refresh, and the dashboard render as one serialized operation under the lock.
- Agents MUST pass `--from` with their agent identifier on both commands, so every entry attributes itself to its author.
- A dispatched agent's claim and checkpoint calls attribute to the session identity its CLI processes carry (`TASKS_SESSION`): a harness that spawns one fresh process per tool call MUST give the agent a stable per-session value, or no heartbeat refreshes and every checkpoint prints the foreign-owner warning; the identity semantics live in the [task-files reference](../../../../docs/task-files-reference.md#atomic-task-claiming)'s session-identity rule.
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
4. Tick every acceptance criterion its recorded evidence supports; ticking is the execution-phase act, and the closure gate reads the tick state (a `- ~ [ ]` superseded criterion stays visibly unfulfilled yet resolves for the gate per the Success Criteria semantics in the [Task File Template](../../../../docs/task-files-reference.md#task-file-template))
5. Add final progress log entry with summary
6. Complete the Final Summary section and write the Closure Digest at its top per [Closure Digest](#closure-digest)
7. Close through `tasks close <taskfile>`: one locked write stamps Status, Completed, Duration, and Updated and renders the dashboard; its gate refuses unticked Success Criteria boxes, a `(verdict: unverifiable)` criterion or a dead `(evidence: ...)` pointer without a documented `(exception: ...)` on the same line, and an unfinished child named on a dedicated dependency surface, and `tasks set` refuses the terminal statuses (Completed, Cancelled) with a redirect to the matching close arm (`tasks close` for Completed, `tasks close --cancelled` for Cancelled; `--force` closes past the gate only deliberately, recording the override in the Work Log)
8. Refresh the closure fields through `tasks stamp` when they need re-stamping, and move the file with `tasks archive <taskfile>`, which refuses until the task is terminal and its linked set resolves
9. The master index takes no hand step: the CLI's same-locked-write render ([External Tooling Dependency](#external-tooling-dependency)) keeps it current, and `tasks render` rebuilds it on demand

### Closure Digest

Every completed task's Final Summary MUST open with a **Closure Digest**: at most five lines stating what was done, the key decision(s), and links into the details (report deposit paths, the Decision Log anchor). The digest is mandatory under both documentation profiles and is sized proportionally to the task; a Lite task MAY close with one or two lines. It caps the skim cost of archived, ever-growing task files: a reader opening a closed task gets the outcome, the key decisions, and pointers into the full record without scrolling the logs.

### Content Preservation

Implementations MUST NEVER delete, clear, or overwrite previously written content in task files. Task files are cumulative records that only grow; use append operations and preserve all existing sections. The dashboard likewise preserves all task references. The ONLY permissible deletion is when a user explicitly and specifically commands it; ambiguous instructions MUST NOT trigger deletion.

As with the [Latest Update field](#latest-update-field), whose in-place refresh does not violate this section because the full record stays in place behind the pointer, section-body replacement through `tasks edit` is sanctioned for exactly one class: planning-prose revision (the planning sections named in the [planner channel](#agent-write-path), which carries the canonical list), with superseded decisions preserved in the Decision Log. Cumulative sections (Work Log, Execution Log, Failed Approaches, and deposited report content) are append-only: they MUST be written only by appending (`tasks log`, `tasks report`, or `tasks edit --append`) and MUST NOT be replaced (see [Serialized Task-File Body Edits](#serialized-task-file-body-edits)). The [Agent Write Path](#agent-write-path)'s planner channel sits inside this sanction, not against it: the planner's `tasks edit` writes reach the same sanctioned planning-prose class, and every other rule in this section applies to them unchanged.

### Deferred Work Capture at Closure

This applies to every task closure, Solo and Delegating. Before a task may be marked Completed, implementations MUST capture every piece of identified-but-undone work: deferred improvements, follow-ups and "nice-to-haves", anything discovered but ruled out of scope, and simpler-solution tradeoffs recorded per the `coding-standards` rule's Simple Solution Documentation.

For each item: create a new task file in Triage state through `tasks new`, giving the descriptive name as `--name`; the Task ID is auto-assigned and printed (see [Task ID Format](#task-id-format)). Register it in the dashboard; link it from the closing task's Final Summary "Remaining Work" entry.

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

The critical violations of this specification, each anchored to the section that defines it: failing to keep dashboard and task files synchronized ([Index Maintenance](../../../../docs/task-files-reference.md#index-maintenance)); creating task files without user request ([Creation Prohibition](#creation-prohibition)); summarizing agent report content instead of recording it verbatim in the report file ([Verbatim Recording Requirement](#verbatim-recording-requirement)); a dispatched agent writing any board artifact outside its sanctioned `tasks log` and `tasks report` writes and the retained research-deposit exception ([Agent Write Path](#agent-write-path)); direct store-directory access outside the `tasks` CLI and its retained exceptions ([Board Access Rides the Tasks CLI](#board-access-rides-the-tasks-cli)); marking a task Completed before the Simplify and Review Loop has converged or without documenting each iteration; failing to immediately update the task file for related work; deleting or overwriting previously written content ([Content Preservation](#content-preservation)); fabricating an answer to a Significant question or silently dropping a queued question; closing a task while deferred work remains uncaptured as task files; applying checkpoint slicing without a contract-first step or an integration checkpoint declaring Dependencies; omitting the Checkpoint Gating field or failing to raise the gating choice with the user; editing `dashboard.md` in place, holding an agent-held lock across tool calls, making a direct edit-tool write to a task-file body (the planner's planning-section writes ride the [Agent Write Path](#agent-write-path)'s planner channel instead, per [Serialized Task-File Body Edits](#serialized-task-file-body-edits)), or beginning work without an atomic claim when sessions may share the directory ([Concurrency and Multi-Session Safety](#concurrency-and-multi-session-safety)); omitting the Closure Digest from a completed task's Final Summary ([Closure Digest](#closure-digest)) or planning a parallel fan-out into children with overlapping territory without the shared reconnaissance artifact or its Decision Log exception ([Triage to Ready Planning Phase](#triage-to-ready-planning-phase)).
