#!/usr/bin/env bash
#
# Corpus lint: mechanical drift checks over the tracked documentation
# corpus (corpus-review finding 16). Ten checks run in order and the
# lint fails fast on the first finding, printing `FAIL: <file>:<line>:
# <what>`:
#
#   1. em-dash sweep          no U+2014 and no space-flanked U+2013 in
#                             corpus prose (Makefile included; code spans
#                             and fences excluded)
#   2. link liveness          every relative file link and #anchor
#                             resolves (GitHub slug rules; external
#                             http(s) out of scope; fence contents and
#                             inline code spans excluded)
#   3. heading structure      exactly one `# ` title per file, no level
#                             jumps skipping a rung (YAML frontmatter
#                             skipped; files with no headings, like the
#                             prose-only agent files, pass vacuously)
#   4. INVENTORY counts       class heading count equals list length
#   5. INVENTORY membership   class list equals the tracked markdown
#                             source set (directory classes: git ls-files
#                             of the scope, markdown files only, so
#                             non-markdown helpers in the same tree stay
#                             out of the corpus; corpus-docs class:
#                             tracked .md outside the excluded trees)
#   6. line budgets           per-file agent budgets (manager 385,
#                             worker 130, verifier 120, reviewer 152,
#                             planner 125, advisor 95, scout 105), rules 190,
#                             SKILL.md 396, README/DESIGN under 335,
#                             task-files reference 625, plus the
#                             report-shape needle (the reference
#                             template's fenced headings and the
#                             skill's minimal list stay pinned equal);
#                             this enumeration is parsed and compared
#                             against the map, failing on disagreement
#   7. shell rule identity    the planner and advisor permissions lists
#                             carry byte-identical shell-rule blocks
#                             (unsorted, in file order); a missing or
#                             empty block fails too
#   8. verifier shell order   the verifier permissions list keeps its
#                             order-dependent posture over the shell
#                             rules only: the catch-all deny first, the
#                             lexical `.env` deny last, no allow after
#                             it, the `git push*` deny present, and the
#                             shell-rule count pinned
#   9. verify-recipe pin      the Makefile verify recipe keeps its
#                             docker flags verbatim: the repo read-only
#                             mount, --network none, and the scratch
#                             plus git-common-dir mount shapes
#  10. roles model identity   the Roles table's Model column matches
#                             each agent file's frontmatter model value
#                             (provider prefix before the first '/'
#                             stripped from both sides); every table
#                             row needs a tracked agent file, every
#                             tracked agent file needs a row
#
# Reads only tracked files (git ls-files basis), so the result is
# reproducible locally and in CI. The lint's own files (this script, the
# CI workflow) stay outside lint scope, the same self-exclusion contract
# INVENTORY.md states for itself. Scope note for the board surface: .tasks/
# is gitignored, so no check here - link liveness included - ever scans it;
# that surface is owned by `tasks lint`.
#
# Usage: lint-corpus.sh [--root DIR]
#   --root DIR   lint the corpus copy at DIR instead of this repo
#                (failure-fixture runs); the CORPUS_ROOT env var does
#                the same. --root is accepted only as the first
#                argument, exactly one flag exists.

set -euo pipefail
export LC_ALL=C

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CORPUS_ROOT="${CORPUS_ROOT:-$REPO_ROOT}"
if [[ "${1:-}" == "--root" ]]; then
	if [[ -z "${2:-}" ]]; then
		echo "FAIL: --root requires a directory argument" >&2
		exit 1
	fi
	case "$2" in
		-*) echo "FAIL: --root requires a directory argument, got '$2'" >&2; exit 1 ;;
	esac
	if [[ "${3:-}" != "" ]]; then
		echo "FAIL: unexpected argument '$3'; only --root DIR is supported" >&2
		exit 1
	fi
	CORPUS_ROOT="$2"
elif [[ "${1:-}" == -* ]]; then
	echo "FAIL: unknown option '$1'; only --root DIR is supported" >&2
	exit 1
elif [[ "${1:-}" != "" ]]; then
	echo "FAIL: unexpected argument '$1'; only --root DIR is supported" >&2
	exit 1
fi
if [[ ! -d "$CORPUS_ROOT" ]]; then
	echo "FAIL: corpus root '$CORPUS_ROOT' is not a directory" >&2
	exit 1
fi
CORPUS_ROOT="$(cd "$CORPUS_ROOT" && pwd -P)"
cd "$CORPUS_ROOT"

# Corpus scope: tracked markdown under these paths feeds the content
# checks; the Makefile joins the em-dash sweep only.
SKILL_SCOPE="agents/.agents/skills"
AGENTS_SCOPE="opencode/.config/opencode/agents"
RULES_SCOPE="opencode/.config/opencode/rules"
INVENTORY="INVENTORY.md"
MAKEFILE="Makefile"
DESIGN_ROLES_FILE="opencode/DESIGN.md"
CORPUS_SCOPES=("$SKILL_SCOPE" "$AGENTS_SCOPE" "$RULES_SCOPE" "README.md" "opencode/DESIGN.md" "pi/DESIGN.md" "docs/task-files-reference.md" "$INVENTORY")

# The corpus-docs class names no directory in its heading; the parser
# marks it with this placeholder and the membership check switches to
# the derived tracked-markdown source set instead of git ls-files.
CORPUS_DOCS_DIR="."

# Line budgets, the close-out ratchet mirror (ORCH-4-6-7): every entry is
# set from the phase's measured post-slimming state with headroom of
# max(10 lines, ten percent) rounded up to a multiple of 5, and never
# looser than the prior registry's value for the same file or class. The
# token-layer ceilings this mirror holds live in the close-out digest
# deposit (.tasks/reports/ORCH-4-6-7-.../02-digest.md): X[always-on]
# 10,411 input-side tokens (rules chain composition), Y per-skill
# summon-equivalent delegation 8,914 / git-protocol 4,524 / task-files
# 17,663-17,727 band; line budgets stay the byte-level drift guard and
# never substitute for the measured layer. Agent files budget per file,
# not as a class, so one file's growth cannot spend another file's
# slack; where the headroom formula exceeds the prior value the prior
# value stands (reviewer 152, advisor 95). The one exception to that
# floor is the additive raise: a raise requires a growth event
# sanctioned by a dispatch or parent plan, with the sanctioning unit
# recorded in this registry; absent that record the prior value
# stands. scout.md's
# entry was reset by the same formula from its post-ORCH-4-5-3
# measured state (93 lines) when the sanctioned stuck-investigation
# dispatch block grew the file (sanctioning unit ORCH-4-5-3), the
# registry's first sanctioned additive raise.
# manager.md's entry is the one deliberate exception: a hard cap at the file's measured
# line count (385; the cap has tracked the file down from 395 through
# the V2 frontmatter conversion and the slimming phase), superseding
# the headroom formula so the anti-drift pressure stays binding;
# additive policy work there must pay a dedup pass or raise the cap
# explicitly. The map is the only registry: a tracked agent file
# without an entry, or an entry without a tracked file, fails the
# budget check.
BUDGET_RULE_LINES=190
BUDGET_SKILL_LINES=396
BUDGET_CORPUS_DOC_LINES=335
# Per-file budget for the human task-files reference (docs/): set at the
# TASKS-6-1 split from the reference's measured post-split state (565
# lines) with the registry headroom formula below (ten percent, rounded
# up to a multiple of 5, so 60), like the agent files' per-file entries.
BUDGET_TASK_FILES_REFERENCE_LINES=625
declare -A BUDGET_AGENT_FILE_LINES=(
	[opencode/.config/opencode/agents/manager.md]=385
	[opencode/.config/opencode/agents/worker.md]=130
	[opencode/.config/opencode/agents/worker-free.md]=130
	[opencode/.config/opencode/agents/verifier.md]=120
	[opencode/.config/opencode/agents/reviewer.md]=152
	[opencode/.config/opencode/agents/reviewer-openai.md]=155
	[opencode/.config/opencode/agents/planner.md]=125
	[opencode/.config/opencode/agents/advisor.md]=95
	[opencode/.config/opencode/agents/advisor-openai.md]=65
	[opencode/.config/opencode/agents/scout.md]=105
)

# The two agent files that share one read-only shell permission block,
# pinned byte-identical by the map-identity check. Exactly this pair:
# not a registry, and not generalized to the other frontmatter rules,
# which deliberately differ (planner edits .tasks/**, advisor
# /tmp/llm/reports/**).
MAP_ID_PLANNER="$AGENTS_SCOPE/planner.md"
MAP_ID_ADVISOR="$AGENTS_SCOPE/advisor.md"

# The canonical permissions-item form that both permission awk programs
# assert (map identity and verifier order): every counted item must be
# free of apostrophes and must match this full one-line flow-map shape
# -- exact prefix and spacing, canonical key order, values bare or
# double-quoted, never single-quoted, never empty -- so a YAML-valid
# but noncanonical spelling of any counted item fails naming the item
# instead of passing as counted-but-unextracted.
CANONICAL_PERMISSION_ITEM_RE='^  - [{] action: ("[^"]+"|[^ ,{}"]+), resource: ("[^"]+"|[^ ,{}"]+), effect: ("[^"]+"|[^ ,{}"]+) [}]$'

EM_DASH="$(printf '\xe2\x80\x94')"
EN_DASH="$(printf '\xe2\x80\x93')"

# Shared awk preamble: fence-state helpers for ``` and ~~~ blocks.
# Fence lines and fence contents are excluded from every content scan.
FENCE_AWK='
function fence_toggle(line) {
	if (line ~ /^[[:space:]]*```/) { bt_open = !bt_open; return 1 }
	if (line ~ /^[[:space:]]*~~~/) { td_open = !td_open; return 1 }
	return 0
}
function in_fence() { return bt_open || td_open }
BEGIN { bt_open = 0; td_open = 0 }
'

fail_at() { # file line message
	echo "FAIL: $1:$2: $3"
	exit 1
}

assert_present() { # file; tracked files can still vanish from a worktree
	[[ -f $1 ]] || fail_at "$1" 1 "tracked file missing from the worktree"
}

md_corpus_files() {
	git ls-files -- "${CORPUS_SCOPES[@]}" | grep -E '\.md$'
}

declare -A TRACKED=()
load_tracked() {
	local path
	while IFS= read -r -d '' path; do
		TRACKED["$path"]=1
	done < <(git ls-files -z)
}
is_tracked() { [[ -n "${TRACKED[$1]+x}" ]]; }

scan_em_dashes() { # file
	awk -v file="$1" -v em="$EM_DASH" -v en="$EN_DASH" \
		"${FENCE_AWK}"'
		{
			if (fence_toggle($0)) next
			if (in_fence()) next
			line = $0
			while (match(line, /`[^`]*`/))
				line = substr(line, 1, RSTART - 1) substr(line, RSTART + RLENGTH)
			if (index(line, em) > 0) {
				printf "FAIL: %s:%d: em dash (U+2014) in corpus prose\n", file, NR
				exit 1
			}
			if (index(line, " " en " ") > 0) {
				printf "FAIL: %s:%d: space-flanked en dash (U+2013) in corpus prose\n", file, NR
				exit 1
			}
		}' "$1"
}

check_em_dashes() {
	local file
	while IFS= read -r file; do
		assert_present "$file"
		scan_em_dashes "$file"
	done < <(md_corpus_files; printf '%s\n' "$MAKEFILE")
	echo "  1/10 em-dash sweep: clean"
}

heading_slugs() { # file; prints GitHub-style anchor slugs for its headings
	awk "${FENCE_AWK}"'
	{
		if (fence_toggle($0)) next
		if (in_fence()) next
		if ($0 !~ /^#{1,6}[[:space:]]/) next
		text = $0
		sub(/^#{1,6}[[:space:]]+/, "", text)
		sub(/[[:space:]]*#+[[:space:]]*$/, "", text)
		text = tolower(text)
		slug = ""
		for (i = 1; i <= length(text); i++) {
			c = substr(text, i, 1)
			if (c ~ /^[a-z0-9_-]$/) slug = slug c
			else if (c == " ") slug = slug "-"
		}
		if (slug != "") print slug
	}' "$1"
}

declare -A ANCHORS=()
ANCHORS_FILE=""
load_anchors() { # file; rebuilds the ANCHORS slug set for one file
	local file="$1" slug n
	[[ "$ANCHORS_FILE" == "$file" ]] && return 0
	ANCHORS_FILE="$file"
	ANCHORS=()
	while IFS= read -r slug; do
		if [[ -n "${ANCHORS[$slug]+x}" ]]; then
			n=1
			while [[ -n "${ANCHORS["$slug-$n"]+x}" ]]; do
				n=$((n + 1))
			done
			slug="$slug-$n"
		fi
		ANCHORS["$slug"]=1
	done < <(heading_slugs "$file")
}

extract_links() { # file; prints "line<TAB>target" per markdown link
	awk "${FENCE_AWK}"'
	{
		if (fence_toggle($0)) next
		if (in_fence()) next
		line = $0
		while (match(line, /`[^`]*`/))
			line = substr(line, 1, RSTART - 1) substr(line, RSTART + RLENGTH)
		while (match(line, /\[[^][]*\]\([^()]*\)/)) {
			link = substr(line, RSTART, RLENGTH)
			line = substr(line, RSTART + RLENGTH)
			target = link
			sub(/^.*\]\(/, "", target)
			sub(/\)$/, "", target)
			sub(/[[:space:]]+"[^"]*"$/, "", target)
			printf "%d\t%s\n", NR, target
		}
	}' "$1"
}

resolve_link_path() { # src_file link_target; prints the repo-relative path
	local src="$1" rel="$2" abs
	abs="$(realpath -m "$CORPUS_ROOT/$(dirname "$src")/$rel")"
	printf '%s' "${abs#"$CORPUS_ROOT"/}"
}

check_links() {
	local file ln target path_part anchor resolved
	while IFS= read -r file; do
		while IFS=$'\t' read -r ln target; do
			case "$target" in
				*"://"* | mailto:* | "<"*) continue ;;
			esac
			path_part="$target"
			anchor=""
			if [[ "$target" == *"#"* ]]; then
				path_part="${target%%#*}"
				anchor="${target#*#}"
			fi
			if [[ -z "$path_part" ]]; then
				load_anchors "$file"
				[[ -n "${ANCHORS[$anchor]+x}" ]] \
					|| fail_at "$file" "$ln" "dead anchor '#$anchor' (no such heading in this file)"
				continue
			fi
			resolved="$(resolve_link_path "$file" "$path_part")"
			if ! is_tracked "$resolved"; then
				fail_at "$file" "$ln" "dead link target '$target' (no tracked file at '$resolved')"
			fi
			assert_present "$resolved"
			if [[ -n "$anchor" ]]; then
				load_anchors "$resolved"
				[[ -n "${ANCHORS[$anchor]+x}" ]] \
					|| fail_at "$file" "$ln" "dead anchor '#$anchor' (not a heading of '$resolved')"
			fi
		done < <(extract_links "$file")
	done < <(md_corpus_files)
	echo "  2/10 link liveness: clean"
}

scan_headings() { # file
	awk -v file="$1" "${FENCE_AWK}"'
	BEGIN { in_frontmatter = 0 }
	{
		if (fence_toggle($0)) next
		if (in_fence()) next
		if (NR == 1 && $0 == "---") { in_frontmatter = 1; next }
		if (in_frontmatter) {
			if ($0 == "---") in_frontmatter = 0
			next
		}
		if ($0 !~ /^#{1,6}[[:space:]]/) next
		match($0, /^#+/)
		level = RLENGTH
		if (!saw_any) {
			if (level != 1) {
				printf "FAIL: %s:%d: first heading is level %d; expected the single # title\n", file, NR, level
				exit 1
			}
			saw_any = 1
			prev = 1
			next
		}
		if (level == 1) {
			printf "FAIL: %s:%d: second # title; exactly one allowed\n", file, NR
			exit 1
		}
		if (level > prev + 1) {
			printf "FAIL: %s:%d: heading level jump from %d to %d\n", file, NR, prev, level
			exit 1
		}
		prev = level
	}
	' "$1"
}

check_headings() {
	local file
	while IFS= read -r file; do
		assert_present "$file"
		scan_headings "$file"
	done < <(md_corpus_files)
	echo "  3/10 heading structure: clean"
}

parse_inventory() { # emits C<class> and E<entry> records
	awk -v inv="$INVENTORY" '
	function flush_class() {
		# Invoked only after parse_heading, so the guard skips the
		# pre-heading intro paragraph region, never a real class.
		if (have_class) printf "C\t%s\t%s\t%d\t%s\n", class_name, class_count, class_line, class_dir
	}
	function parse_heading(heading, line_no,    head, matched, inner, comma_at) {
		head = heading
		sub(/^##[[:space:]]+/, "", head)
		if (match(head, /[[:space:]]\([0-9]+\)$/)) {
			class_count = substr(head, RSTART + 2, RLENGTH - 3)
			class_dir = "."
			class_name = substr(head, 1, RSTART - 1)
		} else if (match(head, /[[:space:]]\([^()]+, [0-9]+\)$/)) {
			matched = substr(head, RSTART, RLENGTH)
			inner = substr(matched, 3, length(matched) - 3)
			comma_at = match(inner, /, [0-9]+$/)
			class_count = substr(inner, comma_at + 2, length(inner) - comma_at - 1)
			class_dir = substr(inner, 1, comma_at - 1)
			class_name = substr(head, 1, length(head) - length(matched))
		} else {
			printf "FAIL: %s:%d: class heading not in \x27<Name> (<dir>/, N)\x27 or \x27<Name> (N)\x27 form: %s\n", FILENAME, line_no, heading
			exit 1
		}
		sub(/[[:space:]]+$/, "", class_name)
		have_class = 1
		class_line = line_no
	}
	/^## / {
		parse_heading($0, NR)
		flush_class()
		next
	}
	# Each class record is emitted at its heading so the E records that
	# follow it in the stream land on the right class in read_inventory.
	/^[[:space:]]*$/ { next }
	/^#/ { next }
	{
		if (!have_class) next
		line = $0
		sub(/[[:space:]]+$/, "", line)
		printf "E\t%s\n", line
	}' "$INVENTORY"
}

declare -A INV_DIR=() INV_COUNT=() INV_LINE=() INV_ENTRIES=() INV_ENTRY_TOTAL=()
INV_CLASS_ORDER=()
read_inventory() {
	local tag name count head_line dir last line
	INV_CLASS_ORDER=()
	# Pass 1: the parser emits its FAIL first and exits mid-stream, so a
	# malformed heading surfaces as a FAIL line here; catch it before
	# the field loop mangles the message with the record split.
	while IFS= read -r line; do
		case "$line" in
			FAIL:*) printf '%s\n' "$line"; exit 1 ;;
		esac
	done < <(parse_inventory)
	# Pass 2: split the well-formed records.
	while IFS=$'\t' read -r tag name count head_line dir; do
		case "$tag" in
			C)
				INV_CLASS_ORDER+=("$name")
				INV_DIR["$name"]="$dir"
				INV_COUNT["$name"]="$count"
				INV_LINE["$name"]="$head_line"
				INV_ENTRIES["$name"]=""
				INV_ENTRY_TOTAL["$name"]=0
				;;
			E)
				last="${INV_CLASS_ORDER[${#INV_CLASS_ORDER[@]} - 1]}"
				INV_ENTRIES["$last"]+="${INV_ENTRIES["$last"]:+$'\n'}$name"
				INV_ENTRY_TOTAL["$last"]=$((INV_ENTRY_TOTAL["$last"] + 1))
				;;
		esac
	done < <(parse_inventory)
}

check_inventory_counts() {
	local name i
	for i in "${!INV_CLASS_ORDER[@]}"; do
		name="${INV_CLASS_ORDER[$i]}"
		if [[ "${INV_COUNT[$name]}" -ne "${INV_ENTRY_TOTAL[$name]}" ]]; then
			fail_at "$INVENTORY" "${INV_LINE[$name]}" \
				"class '<$name>' heading count ${INV_COUNT[$name]} != list length ${INV_ENTRY_TOTAL[$name]}"
		fi
	done
	echo "  4/10 INVENTORY heading counts: clean"
}

inventory_corpus_docs_members() {
	# Corpus-docs derivation (task contract): tracked .md outside the
	# stowed config and non-corpus trees, minus the manifest itself.
	git ls-files '*.md' | awk \
		'$0 != inv && $0 !~ /^(agents\/|opencode\/\.config\/|bootstrap\/|reference\/|tests\/|\.github\/)/' \
		inv="$INVENTORY" - | sort
}

check_inventory_membership() {
	local name i expected actual missing extra source_desc
	for i in "${!INV_CLASS_ORDER[@]}"; do
		name="${INV_CLASS_ORDER[$i]}"
		if [[ "${INV_DIR[$name]}" == "$CORPUS_DOCS_DIR" ]]; then
			expected="$(inventory_corpus_docs_members)"
			source_desc="tracked .md outside the excluded trees, minus $INVENTORY itself"
		else
			expected="$(git ls-files -- "${INV_DIR[$name]}" | grep -E '\.md$' | sort)"
			source_desc="git ls-files ${INV_DIR[$name]} (markdown only)"
		fi
		if [[ "${INV_ENTRY_TOTAL[$name]}" -eq 0 ]]; then
			actual=""
		else
			actual="$(printf '%s\n' "${INV_ENTRIES[$name]}" | sort)"
		fi
		if [[ "$expected" != "$actual" ]]; then
			missing="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") | paste -sd ' ' -)"
			extra="$(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") | paste -sd ' ' -)"
			fail_at "$INVENTORY" "${INV_LINE[$name]}" \
				"membership drift in class '<$name>' vs $source_desc: missing [$missing] extra [$extra]"
		fi
	done
	echo "  5/10 INVENTORY membership: clean"
}

# Budget-header truth check: the file header's check-6 enumeration
# restates the budget map in prose, and the two are maintained by hand,
# so this check parses the enumeration out of this script's own header
# and compares every named figure against the map, failing on any
# disagreement (or on a missing or incomplete enumeration, which would
# otherwise let the prose silently stop describing the map). The map
# stays the deliberate policy object; the check only enforces that the
# prose tells the truth about it.
header_figures() { # text needle; the number stated after the needle's first occurrence, empty when absent
	# the || true keeps an absent enumeration from tripping set -e pipefail; the miss must surface as the named FAIL below
	printf '%s' "$1" | grep -oE "$2 [0-9]+" | head -n 1 | grep -oE '[0-9]+$' || true
}

check_budget_header_truth() {
	local self_rel="tests/corpus/lint-corpus.sh"
	local self_file="$REPO_ROOT/$self_rel"
	local header_line joined needle expected actual
	header_line="$(awk '/^#   6\. line budgets/ {print NR; exit}' "$self_file")"
	joined="$(awk '
		/^#   6\. line budgets/ {inblock=1; print; next}
		inblock && /^#   [0-9]+\. / {exit}
		inblock {print}
	' "$self_file")"
	joined="${joined//$'\n'/ }"
	for needle in manager worker verifier reviewer planner advisor scout \
		rules "SKILL.md" "README/DESIGN under" "task-files reference"; do
		case "$needle" in
			rules) expected=$BUDGET_RULE_LINES ;;
			"SKILL.md") expected=$BUDGET_SKILL_LINES ;;
			"README/DESIGN under") expected=$BUDGET_CORPUS_DOC_LINES ;;
			"task-files reference") expected=$BUDGET_TASK_FILES_REFERENCE_LINES ;;
			*) expected="${BUDGET_AGENT_FILE_LINES[$AGENTS_SCOPE/$needle.md]-}" ;;
		esac
		actual="$(header_figures "$joined" "$needle")"
		if [[ -z "$expected" || "$actual" != "$expected" ]]; then
			fail_at "$self_rel" "${header_line:-1}" \
				"header enumeration names $needle ${actual:-<missing>}; the budget map sets ${expected:-<unset>}; the header must state the map"
		fi
	done
}

# Report-shape needle: the task-files split left the reference's Report
# File Template and the skill's minimal report body contract as two
# hand-maintained artifacts naming the same four report sections with
# no mechanical tie, so a rename or reorder on either side would drift
# silently. This needle pins both to one constant: the `## <Name>`
# headings inside the Report File Template section's fenced template
# block (the one deliberate fence-content reading here; every other
# content scan excludes fences, and the reference's other fenced blocks
# carry their own headings that must never be collected), and the four
# backticked names in the skill's "sections in that order" clause. Both
# sides must equal the constant exactly and in order, so a rename or
# reorder on either side fails naming the file and line.
REPORT_SHAPE_HEADINGS=(Findings Decisions Blocks Next)

reference_template_headings() { # file; the `## <Name>` headings inside the Report File Template section's fences, in order
	awk "${FENCE_AWK}"'
		fence_toggle($0) { next }
		!in_fence() && /^#{2,3} / { in_section = ($0 ~ /^### Report File Template/); next }
		in_section && in_fence() && /^## / { print substr($0, 4) }
	' "$1"
}

skill_clause_names() { # file line; the four backticked names in the line's "sections in that order" clause, one per line
	local clause
	clause="$(sed -n "${2}p" "$1" \
		| grep -oE '`[A-Za-z]+`, `[A-Za-z]+`, `[A-Za-z]+`, and `[A-Za-z]+` sections in that order' || true)"
	[[ -n "$clause" ]] || fail_at "$1" "$2" \
		"the minimal report body contract's four-name clause is reshaped; the needle reads 'the `X`, `Y`, `Z`, and `W` sections in that order'"
	sed -E 's/`([A-Za-z]+)`, `([A-Za-z]+)`, `([A-Za-z]+)`, and `([A-Za-z]+)` sections in that order/\1\n\2\n\3\n\4/' <<<"$clause"
}

check_report_shape() {
	local ref="docs/task-files-reference.md"
	local skill="$SKILL_SCOPE/task-files/SKILL.md"
	local ref_line skill_line ref_list skill_list expected_list
	assert_present "$ref"
	assert_present "$skill"
	ref_line="$(grep -n '^### Report File Template' "$ref" | head -n 1 | cut -d: -f1)" || true
	[[ -n "$ref_line" ]] || fail_at "$ref" 1 \
		"the Report File Template section is gone; the report-shape needle has no reference-side anchor"
	skill_line="$(grep -n 'sections in that order' "$skill" | head -n 1 | cut -d: -f1)" || true
	[[ -n "$skill_line" ]] || fail_at "$skill" 1 \
		"the minimal report body contract's 'sections in that order' clause is gone; the report-shape needle has no skill-side anchor"
	expected_list="$(printf '%s\n' "${REPORT_SHAPE_HEADINGS[@]}")"
	ref_list="$(reference_template_headings "$ref")"
	skill_list="$(skill_clause_names "$skill" "$skill_line")"
	[[ "$ref_list" == "$expected_list" ]] || fail_at "$ref" "$ref_line" \
		"the template fence's headings are [$(printf '%s' "$ref_list" | paste -sd ' ' -)]; the needle pins [${REPORT_SHAPE_HEADINGS[*]}] in order, matching the skill's minimal list"
	[[ "$skill_list" == "$expected_list" ]] || fail_at "$skill" "$skill_line" \
		"the minimal report body contract names [$(printf '%s' "$skill_list" | paste -sd ' ' -)]; the needle pins [${REPORT_SHAPE_HEADINGS[*]}] in order, matching the reference's fenced template"
}

check_line_budgets() {
	local file lines budget
	check_budget_header_truth
	check_report_shape
	while IFS= read -r file; do
		budget=""
		case "$file" in
			"$AGENTS_SCOPE"/*.md)
				budget="${BUDGET_AGENT_FILE_LINES[$file]-}"
				if [[ -z "$budget" ]]; then
					fail_at "$file" 1 \
						"agent file has no line budget; add '$file' to BUDGET_AGENT_FILE_LINES"
				fi
				;;
			"$RULES_SCOPE"/*.md) budget=$BUDGET_RULE_LINES ;;
			"$SKILL_SCOPE"/*/SKILL.md) budget=$BUDGET_SKILL_LINES ;;
			docs/task-files-reference.md) budget=$BUDGET_TASK_FILES_REFERENCE_LINES ;;
			README.md | opencode/DESIGN.md | pi/DESIGN.md) budget=$BUDGET_CORPUS_DOC_LINES ;;
		esac
		[[ -n "$budget" ]] || continue
		assert_present "$file"
		lines="$(wc -l < "$file")"
		case "$file" in
			README.md | opencode/DESIGN.md | pi/DESIGN.md)
				((lines < budget)) || fail_at "$file" "$lines" \
					"file has $lines lines; corpus docs must stay under $budget"
				;;
			*)
				((lines <= budget)) || fail_at "$file" "$lines" \
					"file has $lines lines; budget is $budget"
				;;
		esac
	done < <(md_corpus_files)
	# The map must stay truthful in the other direction too: an entry
	# whose file is not tracked would otherwise age silently.
	for file in "${!BUDGET_AGENT_FILE_LINES[@]}"; do
		is_tracked "$file" || fail_at "$file" 1 \
			"line budget mapped for a file that is not tracked; remove or rename the entry"
	done
	echo "  6/10 line budgets: clean"
}

# Map-identity check: the planner and advisor files carry one shared
# read-only shell permission block, and a drift in either file breaks
# the shared contract, so neither side is authoritative and any
# difference fails the pair. Extraction is line-based like every other
# check here (no YAML parser; worker.md's description value is quoted
# so pi's strict frontmatter parser accepts it, but consumers stay
# line-asserted): the rules are the `permissions:` list's items inside
# the line-1 `---` frontmatter whose text carries the shell action
# whatever the flow-map spacing, because a canonical-prefix anchor
# would let a YAML-valid but noncanonically formatted shell rule
# escape the comparison while opencode still honors it; the shared
# canonical-item assertion (CANONICAL_PERMISSION_ITEM_RE) fails that
# class before the comparison runs, and a body code fence still cannot
# stand in for the rules. Only the shell action is
# extracted because the pair's edit rules deliberately differ, and
# since the verb map's planner deltas land a two-rule .tasks edit pair
# with no advisor counterpart they legitimately differ in count too, so
# identity stays scoped to the shell block: one-sided shell drift still
# fails through the byte comparison and the shell-rule count. The
# list state also ends at the first non-item line, so shell-pattern
# lines under a later frontmatter key are never collected. The
# comparison is unsorted, in file order, byte-identical; a file with
# no permissions list, or a list with no shell rules, fails as missing
# or empty instead of passing vacuously.
check_map_identity() {
	assert_present "$MAP_ID_PLANNER"
	assert_present "$MAP_ID_ADVISOR"
	awk -v pf="$MAP_ID_PLANNER" -v af="$MAP_ID_ADVISOR" \
		-v canre="$CANONICAL_PERMISSION_ITEM_RE" -v sq="'" '
	FNR == 1 { in_list = 0; in_frontmatter = 0 }
	FNR == 1 && $0 == "---" { in_frontmatter = 1; next }
	in_frontmatter && $0 == "---" { in_frontmatter = 0; in_list = 0 }
	in_frontmatter && /^permissions:$/ { in_list = 1 }
	in_list && $0 !~ /^permissions:$/ && $0 !~ /^  - / && $0 !~ /^  -$/ && $0 !~ /^[[:space:]]*$/ { in_list = 0 }
	in_list && (/^  - / || /^  -$/) {
		if (!(FILENAME in baditem) && ($0 ~ sq || $0 !~ canre)) {
			baditem[FILENAME] = FNR
			badtext[FILENAME] = $0
		}
		if ($0 ~ /"?action"?[[:space:]]*:[[:space:]]*"?shell/) {
			if (!(FILENAME in start)) start[FILENAME] = FNR
			count[FILENAME]++
			lines[FILENAME, count[FILENAME]] = $0
		}
	}
	END {
		if (pf in baditem) {
			printf "FAIL: %s:%d: noncanonical permissions item \x27%s\x27; the pinned format is the full canonical one-line flow-map form { action: ..., resource: ..., effect: ... } with canonical key order, bare-or-double-quoted values, and no apostrophes anywhere on the item line\n", pf, baditem[pf], badtext[pf]
			exit 1
		}
		if (af in baditem) {
			printf "FAIL: %s:%d: noncanonical permissions item \x27%s\x27; the pinned format is the full canonical one-line flow-map form { action: ..., resource: ..., effect: ... } with canonical key order, bare-or-double-quoted values, and no apostrophes anywhere on the item line\n", af, baditem[af], badtext[af]
			exit 1
		}
		if (!(pf in start)) {
			printf "FAIL: %s:1: no shell permission rules (missing permissions list or no shell-rule lines); must stay byte-identical to %s\n", pf, af
			exit 1
		}
		if (!(af in start)) {
			printf "FAIL: %s:1: no shell permission rules (missing permissions list or no shell-rule lines); must stay byte-identical to %s\n", af, pf
			exit 1
		}
		for (i = 1; i <= count[pf] && i <= count[af]; i++) {
			if (lines[pf, i] != lines[af, i]) {
				printf "FAIL: %s:%d: shell permission block diverges from %s:%d at rule %d: \x27%s\x27 vs \x27%s\x27\n", pf, start[pf] + i - 1, af, start[af] + i - 1, i, lines[pf, i], lines[af, i]
				exit 1
			}
		}
		if (count[pf] != count[af]) {
			shared = (count[pf] < count[af] ? count[pf] : count[af])
			printf "FAIL: %s:%d: shell permission block diverges from %s:%d at rule %d: blocks have %d vs %d rules\n", pf, start[pf] + shared, af, start[af] + shared, shared + 1, count[pf], count[af]
			exit 1
		}
	}' "$MAP_ID_PLANNER" "$MAP_ID_ADVISOR"
	echo "  7/10 shell rule identity: clean"
}

# Verifier shell-order pin: the verifier permissions list is deny-first
# by rule ORDER, not just by content, because opencode evaluates shell
# rules last-match-wins: the catch-all deny must stay the first shell
# rule, the lexical `.env` deny the final shell rule, every allow
# between them, and the `git push*` deny present. The check is scoped
# to the shell rules only: the list interleaves actions (edit deny
# first, then the shell block, then subagent/webfetch/websearch/
# external_directory), so whole-list indexing would pin the wrong
# anchors; the whole-list count is 63 and pinned separately below. The widening
# reorder class is exclusively `.env`-deny-relative: an allow moved
# after the `.env` guard quietly outranks it and widens the map without
# changing one byte of any rule. The catch-all deny is the structural
# case, not a widening one: moved below other rules it makes every rule
# it passes dead (the set narrows or bricks, never widens), so its
# first position is pinned for structure, not width: nothing can
# silently precede and thus die under the floor, and a deleted
# catch-all is caught. An allow inserted between the catch-all and the
# `.env` deny escapes every ordering assertion (it sits inside the
# allow region), so the shell-rule count is pinned too, paired with
# the list the way the line budgets pair with the agent files: the
# constant equals the list's current shell-rule count, and any rule
# added or removed must deliberately update the pin in the same edit.
# A whole-list item count pin rides alongside (VERIFIER_LIST_ITEM_COUNT):
# it fails any insertion or deletion of a list item in any syntax,
# including the YAML-valid noncanonical spellings a line-based
# extraction cannot be trusted to recognize. In-place rewrites are
# covered where the canonical-form assertion in both permission awk
# programs reaches: every counted permissions item must match the full
# canonical one-line flow-map form ({ action: ..., resource: ...,
# effect: ... }, canonical key order, bare-or-double-quoted values), so
# a single-quoted-value spelling, a flow map split across lines, or a
# block-style rewrite fails naming the item whether it sits at the
# tail or the middle of the list, instead of passing as an entry the
# counter sees but no assertion reaches. The unpinned-content class
# stays open by design: a rewrite that keeps the canonical spelling
# and changes only on-line content stays lint-green here, including
# the command pattern of a middle shell allow; only rule[1] (the
# catch-all deny), the .env deny, the git push deny, the count pins,
# and the ordering that keeps the env deny final are pinned; the
# assertion pins form, not content, and claims nothing further.
# Extraction is line-based like the map-identity check (the
# `permissions:` list's items whose text carries the shell action
# whatever the flow-map spacing, inside the line-1 frontmatter, so a
# body code fence cannot stand in for the rules); rules are compared
# left-trimmed.
VERIFIER_SHELL_FILE="$AGENTS_SCOPE/verifier.md"
VERIFIER_SHELL_FIRST='- { action: shell, resource: "*", effect: deny }'
VERIFIER_SHELL_ENV_DENY='- { action: shell, resource: "* *.env*", effect: deny }'
VERIFIER_SHELL_PUSH_DENY='- { action: shell, resource: "git push*", effect: deny }'
VERIFIER_SHELL_RULE_COUNT=60
VERIFIER_LIST_ITEM_COUNT=71

check_verifier_map_order() {
	assert_present "$VERIFIER_SHELL_FILE"
	awk -v file="$VERIFIER_SHELL_FILE" -v first="$VERIFIER_SHELL_FIRST" \
		-v envdeny="$VERIFIER_SHELL_ENV_DENY" -v pushdeny="$VERIFIER_SHELL_PUSH_DENY" \
		-v expected="$VERIFIER_SHELL_RULE_COUNT" \
		-v listexpected="$VERIFIER_LIST_ITEM_COUNT" \
		-v canre="$CANONICAL_PERMISSION_ITEM_RE" -v sq="'" '
	FNR == 1 { in_list = 0; in_frontmatter = 0 }
	FNR == 1 && $0 == "---" { in_frontmatter = 1; next }
	in_frontmatter && $0 == "---" { in_frontmatter = 0; in_list = 0 }
	in_frontmatter && /^permissions:$/ { in_list = 1 }
	in_list && $0 !~ /^permissions:$/ && $0 !~ /^  - / && $0 !~ /^  -$/ && $0 !~ /^[[:space:]]*$/ { in_list = 0 }
	in_list && (/^  - / || /^  -$/) {
		listn++
		if (badline == 0 && ($0 ~ sq || $0 !~ canre)) {
			badline = FNR
			badtext = $0
		}
		if ($0 ~ /"?action"?[[:space:]]*:[[:space:]]*"?shell/) {
			n++
			rule[n] = $0
			sub(/^[[:space:]]+/, "", rule[n])
			line[n] = FNR
		}
	}
	END {
		if (badline) {
			printf "FAIL: %s:%d: noncanonical permissions item \x27%s\x27; the pinned format is the full canonical one-line flow-map form { action: ..., resource: ..., effect: ... } with canonical key order, bare-or-double-quoted values, and no apostrophes anywhere on the item line\n", file, badline, badtext
			exit 1
		}
		if (n == 0) {
			printf "FAIL: %s:1: no shell permission rules (missing permissions list or no shell-rule lines); the order-dependent deny-first posture needs pinning\n", file
			exit 1
		}
		if (rule[1] != first) {
			printf "FAIL: %s:%d: first shell rule is \x27%s\x27; must be the catch-all deny \x27%s\x27 so the set stays deny-first: no rule precedes the floor, and any command no allow matches denies\n", file, line[1], rule[1], first
			exit 1
		}
		envline = 0
		for (i = 1; i <= n; i++)
			if (rule[i] == envdeny) envline = line[i]
		if (envline == 0) {
			printf "FAIL: %s:1: shell rules lost the \x27%s\x27 rule that must stay final\n", file, envdeny
			exit 1
		}
		for (i = 1; i <= n; i++)
			if (line[i] > envline && rule[i] ~ /effect:[[:space:]]*"?allow"?[[:space:]]*\}?[[:space:]]*$/) {
				printf "FAIL: %s:%d: allow rule \x27%s\x27 sits after the \x27%s\x27 deny at line %d; the deny must be the final shell rule so it outranks every allow\n", file, line[i], rule[i], envdeny, envline
				exit 1
			}
		if (rule[n] != envdeny) {
			printf "FAIL: %s:%d: last shell rule is \x27%s\x27; must be the \x27%s\x27 deny so no allow outranks it\n", file, line[n], rule[n], envdeny
			exit 1
		}
		sawpush = 0
		for (i = 1; i <= n; i++)
			if (rule[i] == pushdeny) sawpush = 1
		if (!sawpush) {
			printf "FAIL: %s:1: shell rules lost the \x27%s\x27 rule\n", file, pushdeny
			exit 1
		}
		if (n != expected) {
			printf "FAIL: %s:1: permissions list has %d shell rules; the count pin expects %d; changing the rules requires a deliberate paired edit of VERIFIER_SHELL_RULE_COUNT\n", file, n, expected
			exit 1
		}
		if (listn != listexpected) {
			printf "FAIL: %s:1: permissions list has %d items; the whole-list pin expects %d; any list insertion or deletion, in any syntax, is a deliberate paired edit of VERIFIER_LIST_ITEM_COUNT\n", file, listn, listexpected
			exit 1
		}
	}' "$VERIFIER_SHELL_FILE"
	echo "  8/10 verifier shell rule ordering: clean"
}

# Verify-recipe pin: the containerized make verify gate is the
# load-bearing isolation layer for verifier dispatches, so the recipe's
# docker flags are pinned verbatim and silent posture drift (a dropped
# read-only repo mount, network isolation, or scratch/git-common-dir
# mount shape) fails the lint instead of quietly reintroducing host
# mutation or network reach. Rationale: the FLEET-1-7 review's DC1
# ruling promoting the container gate to owned, lint-pinned work.
VERIFY_RECIPE_REQUIRED_FLAGS=(
	'-v $(CURDIR):/root/dotfiles:ro'
	'--network none'
	'-v $(FLEET_VERIFY_SCRATCH):/scratch'
	'$(DOCKER_WORKTREE_GIT_MOUNT)'
)

check_verify_recipe_pin() {
	local flag recipe
	# The recipe is the tab-indented block following the `verify:` target.
	recipe="$(awk '/^verify:/{found = 1; next} found && !/^\t/{found = 0} found' "$MAKEFILE")"
	[[ -n "$recipe" ]] || fail_at "$MAKEFILE" 1 \
		"no verify recipe found; the FLEET-1-7 review DC1 rationale pins the container gate's docker flags verbatim"
	for flag in "${VERIFY_RECIPE_REQUIRED_FLAGS[@]}"; do
		[[ "$recipe" == *"$flag"* ]] || fail_at "$MAKEFILE" 1 \
			"verify recipe lost the docker flag '$flag'; the FLEET-1-7 review DC1 rationale pins the container gate's isolation shape verbatim"
	done
	echo "  9/10 verify-recipe docker pin: clean"
}

# Roles model identity: the Roles table's Model column in the opencode
# design doc and each agent file's frontmatter model pin must agree,
# because the table documents the fleet posture while the frontmatter
# carries the operative value, and drift between them means one of the
# two is lying. Extraction is line-based like every other check here
# (no YAML parser): the table is the single `| Agent | Mode | Model |`
# header row in opencode/DESIGN.md followed by its separator and data
# rows (a second header-shaped row, a missing separator row, a header
# with no data rows, or an empty Agent or Model cell fails; fence
# contents are excluded like every content scan), and each agent's
# model is the single `model:` entry of its line-1 `---` frontmatter,
# bare or double-quoted (zero or several entries fail). Comparison
# strips any provider prefix before the first '/' from BOTH sides, so
# frontmatter `zai-coding-plan/glm-5.3` matches a table cell `glm-5.3`
# and a full pin string in the cell matches a bare frontmatter name,
# while a different model after normalization (a flash pin against a
# full-model pin) fails naming both values. Completeness runs both
# ways like the budget registry: every table row needs a tracked agent
# file in the agents scope named <agent>.md, and every tracked agent
# file needs a row, so a new or renamed agent cannot escape the model
# pin on either side.
extract_roles_table() { # prints "agent<TAB>model<TAB>line" per Roles data row
	awk -v file="$DESIGN_ROLES_FILE" "${FENCE_AWK}"'
	BEGIN { state = 0; rows = 0; bad = 0 }
	{
		if (fence_toggle($0)) next
		if (in_fence()) next
		if (state == 1) {
			if ($0 ~ /^\|[[:space:]]*[-| :]+$/) { state = 2; next }
			printf "FAIL: %s:%d: the Roles table header is not followed by the |---| separator row\n", file, NR
			bad = 1
			exit 1
		}
		if (state == 2) {
			if ($0 ~ /^\|/) {
				split($0, cell, /\|/)
				agent = cell[2]
				model = cell[4]
				gsub(/^[[:space:]]+|[[:space:]]+$/, "", agent)
				gsub(/^[[:space:]]+|[[:space:]]+$/, "", model)
				if (agent == "" || model == "") {
					printf "FAIL: %s:%d: Roles table row has an empty Agent or Model cell\n", file, NR
					bad = 1
					exit 1
				}
				rows++
				printf "%s\t%s\t%d\n", agent, model, NR
				next
			}
			state = 3
			next
		}
		if ($0 ~ /^\|[[:space:]]*Agent[[:space:]]*\|[[:space:]]*Mode[[:space:]]*\|[[:space:]]*Model[[:space:]]*\|/) {
			if (state == 3) {
				printf "FAIL: %s:%d: second Roles-shaped table header; exactly one Roles table allowed\n", file, NR
				bad = 1
				exit 1
			}
			state = 1
		}
	}
	END {
		if (bad) exit 1
		if (state == 0) {
			printf "FAIL: %s:1: no Roles table (no \x27| Agent | Mode | Model |\x27 header row)\n", file
			exit 1
		}
		if (state == 1) {
			printf "FAIL: %s:1: the Roles table header is not followed by the |---| separator row\n", file
			exit 1
		}
		if (rows == 0) {
			printf "FAIL: %s:1: the Roles table has no data rows\n", file
			exit 1
		}
	}' "$DESIGN_ROLES_FILE"
}

frontmatter_model() { # file; prints the frontmatter model value
	awk '
	FNR == 1 && $0 == "---" { in_frontmatter = 1; next }
	in_frontmatter && $0 == "---" { exit }
	in_frontmatter && /^model:[[:space:]]/ {
		n++
		value = $0
		sub(/^model:[[:space:]]*/, "", value)
		sub(/[[:space:]]+$/, "", value)
		if (value ~ /^".*"$/) value = substr(value, 2, length(value) - 2)
	}
	END {
		if (n != 1) {
			printf "FAIL: %s:1: frontmatter has %d \x27model:\x27 entries; exactly one required\n", FILENAME, n + 0
			exit 1
		}
		if (value == "") {
			printf "FAIL: %s:1: the frontmatter \x27model:\x27 entry is empty\n", FILENAME
			exit 1
		}
		print value
	}' "$1"
}

strip_model_provider_prefix() { # model value; drops the namespace before the first '/'
	local value="$1"
	printf '%s' "${value#*/}"
}

check_roles_model_identity() {
	local agent model ln file actual path
	local -A ROLES_SEEN=()
	while IFS=$'\t' read -r agent model ln; do
		case "$agent" in
			FAIL:*) printf '%s\n' "$agent"; exit 1 ;;
		esac
		file="$AGENTS_SCOPE/$agent.md"
		is_tracked "$file" || fail_at "$DESIGN_ROLES_FILE" "$ln" \
			"roles table row '$agent' names no tracked agent file at '$file'"
		assert_present "$file"
		actual="$(frontmatter_model "$file")" || { printf '%s\n' "$actual"; exit 1; }
		if [[ "$(strip_model_provider_prefix "$actual")" != "$(strip_model_provider_prefix "$model")" ]]; then
			fail_at "$file" 1 \
				"frontmatter model '$actual' does not match the roles table Model cell '$model' for '$agent' ($DESIGN_ROLES_FILE:$ln)"
		fi
		ROLES_SEEN["$file"]=1
	done < <(extract_roles_table)
	while IFS= read -r path; do
		[[ -n "${ROLES_SEEN[$path]+x}" ]] || fail_at "$path" 1 \
			"tracked agent file has no roles table row in $DESIGN_ROLES_FILE"
	done < <(git ls-files -- "$AGENTS_SCOPE" | grep -E '\.md$' | sort)
	echo "  10/10 roles model identity: clean"
}

check_preflight() { # the structural basis every later check assumes
	local file
	assert_present "$INVENTORY"
	while IFS= read -r file; do
		assert_present "$file"
	done < <(md_corpus_files)
	assert_present "$MAKEFILE"
}

main() {
	git rev-parse --show-toplevel >/dev/null 2>&1 \
		|| fail_at "$CORPUS_ROOT" 1 "not a git work tree; the lint reads tracked files only"
	load_tracked
	echo "Linting the corpus at $CORPUS_ROOT"
	check_preflight
	check_em_dashes
	check_links
	check_headings
	read_inventory
	check_inventory_counts
	check_inventory_membership
	check_line_budgets
	check_map_identity
	check_verifier_map_order
	check_verify_recipe_pin
	check_roles_model_identity
	echo "Corpus lint passed: 10 checks clean"
}

main "$@"
