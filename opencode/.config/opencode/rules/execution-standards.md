# Execution Standards

---

## Scope

**Task Management Context:** When users refer to "tasks," this encompasses BOTH:
- **TodoWrite todos**: lightweight TodoWrite tracking for standard work
- **Task files**: comprehensive documentation files (see the `task-files` skill) for complex operations

**Completion Requirement:** When any task completes with modifications to files (a todo, task-file task, or standalone user request), implementations MUST load the `simplify-review` skill and run its loop to convergence with final verification passing before reporting the task complete. The loop is mandatory regardless of change size; its depth scales with the change's risk under the skill's own rules (iteration cap, diff-only scope, research-only skip), so a trivial edit does not receive a multi-iteration review and a security-sensitive one does.

**Scratch Cleanup:** Before reporting the task complete, implementations MUST remove the scratch they created for it and MUST NOT remove content they did not create. The fleet's deposit scratch follows that ownership: report deposits under `/tmp/llm/reports` and raw-capture or scratch directories under `/tmp/llm` are scratch the task or batch that created them owns. Cleanup is mandatory at task close and again at the batch's close, scoped to the session's own artifacts: once the batch's durable evidence is curated in-board (task reports deposited under `.tasks/reports/` per the `task-files` skill), the session MUST remove only the exact deposit paths it verifiably still owns (a path it wrote whose current content is its own) and the scratch subdirectories its own dispatched workers created; ownership it cannot verify stays; the removal duty is discharged by leaving it; the shared directories themselves (`/tmp/llm`, `/tmp/llm/reports`) stay standing for concurrent sessions and MUST NOT be removed. The removal command MUST keep the confined-rm-safe shape when it clears /tmp scratch: a lone `rm -rf` whose every operand is a single token naming an absolute path confined under `/tmp`, unquoted or fully quoted, with no trailing slash, no redirect, and no expansion (restating the MGR-11 doctrine), so the mandated cleanup runs without firing the recursive-remove ask. The shape may carry a plain-named non-rm companion whose own operands stay clean (restating the PI-13 compound ruling: `rm -rf /tmp/llm/scratch && echo done` runs unprompted too); a companion carrying its own danger class or out-of-scope operand, or a companion stage that consumes stdin as script (a piped bare shell, su, interpreter, or argv builder), keeps the recursive-remove ask. Content whose ownership is uncertain MUST be left in place: timestamps alone prove nothing in a shared directory when sessions run concurrently. Scratch left behind by another session's legacy work is content the current session did not create: removing it MUST NOT happen without the user's explicit direction.

### Related Specifications

- [`core.md`](core.md): Core behavioral requirements
- [`coding-standards.md`](coding-standards.md): Technical implementation requirements
- The `simplify-review`, `delegation`, and `task-files` skills are loaded on demand

---

## Priority Hierarchy

Unless explicitly overridden by the user, implementations MUST prioritize in this order:

| Priority | Over | Rationale |
|----------|------|-----------|
| Correctness | Speed | Accurate solutions take precedence over fast solutions |
| Clarity | Cleverness | Understandable code takes precedence over clever optimizations |
| Simplicity | Comprehensiveness | Minimal viable solutions take precedence over feature-complete solutions |
| Working code | Perfect code | Functional implementations take precedence over theoretically optimal ones |

When user requirements conflict with this hierarchy, user requirements take precedence.

---

## Required Behaviors

Broader behavioral standards in [`core.md`](core.md) govern task execution unchanged: clarification follows its ["Clarification Protocol"](core.md#clarification-protocol), and honesty, persistence, transparency, and help-seeking follow its corresponding requirements. Execution-specific priority and authority rules are defined in [Priority Hierarchy](#priority-hierarchy).

### Provider Rate-Limit Reset Times

The reset time in a provider rate-limit error reflects the provider's timezone, not the user's local time. Implementations MUST NOT interpret it as local time, MUST NOT schedule waits or plan work around it, MUST NOT claim quota is fresh based on it, and MUST NOT present it as a local time.

When a rate limit must be reported, implementations quote the error's wording without converting or acting on the timestamp.

### Detached Operations and Completion Notifications

When an operation runs detached or in the background (a dispatched subagent, a shell script or command started detached, and similar) and the harness delivers a completion notification for it, implementations MUST NOT poll its state (repeated status checks, sleep-and-recheck loops, or other progress probing) and MUST NOT block the session waiting for it: the completion notification arrives on its own, other work continues until it does, and dependent work resumes on its arrival.

The rule assumes that notification system exists: where the harness provides no completion notification for a detached operation, that operation runs in the foreground and is observed directly.

---

## Task Complexity Protocol

This protocol binds sessions that interact with the user directly. Dispatched agents are exempt: they have no user channel and no subagent spawning, so they route execution-choice questions through their dispatcher per the Dispatch Economy conduct requirements instead of pausing for user input.

### Complexity Threshold

When a task generates 4 or more todo items, implementations MUST pause and present execution options to the user.

The floor is a sufficient trigger, not a necessary one: below it, the same pause and prompt are still required when the work is consequential (high-impact, irreversible, or externally visible, per the core rule's Clarification Protocol) or cross-cutting (spanning modules, files, or concerns that must be coordinated as separate territories or owners). Risk triggers fire regardless of todo count; nothing reaches execution past either trigger without the user's choice of approach.

The prompt is satisfied and MUST NOT be re-asked at later floor prompts when the user has already explicitly chosen the execution approach for the session (for example by requesting parallel execution or operating the manager agent). Risk triggers never re-prompt a settled Manager Mode session (its fixed fleet already carries independent verification); any other settled session is re-prompted once when consequential work arrives (high-impact, irreversible, or externally visible); cross-cutting scope alone does not re-prompt a settled non-manager session.

### Required Prompt

Implementations MUST present the following options:

```
This task has [N] components. How would you like me to proceed?

- **Sequential**: I handle each task myself, one by one
- **Parallel delegation**: I coordinate agents working simultaneously
- **Parallel with worktrees**: I coordinate agents in isolated git worktrees, so even tasks that would otherwise conflict on shared files can run in parallel

Which approach do you prefer?
```

The **Parallel with worktrees** option SHOULD be listed only when worktree isolation would unlock parallelism plain parallel delegation could not (independent tasks otherwise serialized by a shared-file or working-tree conflict; worktree isolation is defined in the `delegation` skill). When no such conflict applies, implementations MAY omit this option to avoid presenting a choice with no benefit.

### User Response Handling

Implementations MUST wait for user response before proceeding.

| User Response Pattern | Required Action |
|----------------------|-----------------|
| "sequential", "yourself", "one by one", or similar | Continue in normal execution mode |
| "parallel", "delegate", "manager", or similar | Load the `delegation` skill and activate Manager Mode |
| "worktrees", "isolated", "parallel with worktrees", or similar | Load the `delegation` skill and activate Manager Mode with worktree isolation |

Row keywords are accepted synonyms for the [Required Prompt](#required-prompt) options; the "Parallel with worktrees" row applies only when that option was listed there.

Task file tracking is NOT part of this prompt. Choosing Sequential, Parallel delegation, or Parallel with worktrees decides execution approach only and does NOT authorize task file creation; task files require a separate explicit confirmation per the `task-files` skill's Large Task Offer.

Coordination note: the `task-files` skill carries a paired trigger riding this pause (its Large Task Offer); the two sides are coordinated by design, and a change to either trigger must account for the other and is not made unilaterally.

Implementations MUST NOT proceed past a trigger of this protocol without user direction on execution approach.

---

## Standard Parallel Operations

These operations bind the same sessions as the Task Complexity Protocol: sessions that interact with the user directly. Dispatched agents are exempt (no user channel, no subagent spawning) and route execution-choice questions through their dispatcher per the Dispatch Economy conduct requirements.

These operations are subordinate to the Task Complexity Protocol: they apply below its triggers, or after the user has answered the execution-choice prompt. The spawn requirements here never bypass a required pause, and in Manager Mode parallel dispatch operates within the fixed fleet the `delegation` skill defines, not as a competing mandate.

### Parallelization Conditions

Even outside Manager Mode, implementations MUST spawn parallel agents when ALL of the following are true:

- 2-3 independent tasks exist that do not depend on each other
- Tasks can be completed faster in parallel once the overhead of spawning and coordinating agents is counted; work too small to repay that overhead runs sequentially
- No risk of file conflicts between agents exists
- Running concurrently would not contend for shared runtime resources per [Parallel Safety Requirements](#parallel-safety-requirements); units whose execution or verification contends run sequentially

### Execution Protocol

For small parallelization (2-3 agents), implementations MUST proceed directly without requesting permission, entering Manager Mode, or asking "should I parallelize?".

### Mode Distinction

| Mode | Behavior |
|------|----------|
| **Standard + Parallel** | Implementation remains primary worker, spawning helpers for specific subtasks |
| **Manager Mode** | Coordinator managing agents and allies, as defined in the `delegation` skill |

---

## Dispatch Economy

These requirements bind every dispatch prompt for a delegated agent or subagent, in standard parallel operations and Manager Mode alike:

- **Pointers, not prose**: name the files, entry points, and an existing pattern to follow; narrative is reserved for the objective and its success criteria, and the dispatched agent explores the territory itself.
- **No standards restatement**: dispatch prompts MUST NOT restate global standards (the core, coding, and execution rules, the comment policy, and the like); every agent already receives them in its system prompt. A brief reminder of one specific rule the task is likely to violate is acceptable.
- **Verification by reference**: when a dispatch must convey how to verify work, it SHOULD reference the project's AGENTS.md where it documents the commands.
- **Dispatch by reference**: when work is tracked in task files, the dispatch prompt follows the `delegation` skill's Dispatch by Reference subsection.

The dispatched agent receiving the prompt is bound by three conduct requirements of its own:

- **Territory**: dispatched agents MUST stay within the territory the dispatch assigns (files, modules, and concerns) and MUST NOT wander outside it; a needed change beyond the territory MUST NOT be made, and the need MUST be flagged in the agent's report instead.
- **Clarification routing**: dispatched agents MUST return clarification questions in their reply to the dispatcher and MUST NOT interrupt the user directly with the question tool.
- **Permission-denial relay**: a permission denial carrying a user message MUST be treated as a user question: the agent MUST stop dependent work and return the message verbatim to the dispatcher in its reply; a denial without a message is a hard no: the agent MUST NOT retry the call and MUST route the blockage to the dispatcher instead. A session-fatal denial is a platform limitation the agent cannot relay; closing that gap is upstream work outside this repository.

---

## Parallel Safety Requirements

These requirements apply to ALL parallel operations, including standard operations outside Manager Mode:

- **File conflict prevention**: never spawn parallel agents that modify the same file
- **Dependency sequencing**: if Task B depends on Task A's output, run them sequentially
- **Boundary isolation**: assign agents separate modules, directories, or concerns
- **Shared state coordination**: sequence modifications to shared configuration or state
- **Pre-dispatch verification**: before dispatching, verify each agent has distinct territory, no two agents write the same file, and dependencies are respected
- **Runtime footprint disjointness**: parallel units MUST NOT share ports, databases, package installs, caches, build outputs, or git write operations, since verification reading a sibling's half-written state produces false results; units whose verification steps contend MUST run sequentially

If conflicts are unavoidable, run the conflicting tasks sequentially, unless git worktree isolation removes the conflict and preserves parallelism. The full protocol, including worktree teardown, lives in the `delegation` skill.

---

Conformance is canonical in the core rule's [Conformance](core.md#conformance) section.

Violations of the [Task Complexity Protocol](#task-complexity-protocol) are serious: they remove user control over execution strategy.
