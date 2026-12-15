# Corpus Inventory

Machine-checkable manifest of the enumerable corpus surfaces: one path
per line per class, every list complete against its source directory so
the corpus lint (tests/corpus/lint-corpus.sh) can diff each class against
the filesystem mechanically. Source directories are named in the class headings, with
entry counts beside them for a quick sanity check. Paths are repository
relative. This manifest does not list itself: it is the measurement, not
part of the corpus it measures.

## Skills (agents/.agents/skills/, 7)

agents/.agents/skills/browser-testing/SKILL.md
agents/.agents/skills/debugging/SKILL.md
agents/.agents/skills/delegation/SKILL.md
agents/.agents/skills/documentation-standards/SKILL.md
agents/.agents/skills/git-protocol/SKILL.md
agents/.agents/skills/simplify-review/SKILL.md
agents/.agents/skills/task-files/SKILL.md

## Fleet agents (opencode/.config/opencode/agents/, 10)

opencode/.config/opencode/agents/advisor-openai.md
opencode/.config/opencode/agents/advisor.md
opencode/.config/opencode/agents/manager.md
opencode/.config/opencode/agents/planner.md
opencode/.config/opencode/agents/reviewer-openai.md
opencode/.config/opencode/agents/reviewer.md
opencode/.config/opencode/agents/scout.md
opencode/.config/opencode/agents/verifier.md
opencode/.config/opencode/agents/worker-free.md
opencode/.config/opencode/agents/worker.md

## Rules files (opencode/.config/opencode/rules/, 4)

opencode/.config/opencode/rules/coding-standards.md
opencode/.config/opencode/rules/core.md
opencode/.config/opencode/rules/execution-standards.md
opencode/.config/opencode/rules/qhaway-memory.md

## Corpus docs (5)

README.md
claudecode/.claude/CLAUDE.md
docs/task-files-reference.md
opencode/DESIGN.md
pi/DESIGN.md
