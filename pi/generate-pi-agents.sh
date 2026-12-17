#!/bin/bash
# Generate pi agent files from the opencode fleet agents.
#
# Single source of truth: the opencode agent .md files in the opencode
# fleet agents directory.
# Each dual-harness source carries a "# pi: model=<bare-id> tools=<list>"
# comment in its frontmatter; this script compiles that comment together
# with the filename (the agent name), description, and body into a real
# pi agent file under ~/.pi/agent/agents. Two optional trailing tokens
# extend the directive: "thinking=<level>" emits a "thinkingLevel: <level>"
# frontmatter key (pi's per-agent thinking budget), and a trailing
# "detach=false" emits a "detach: false" key, which bars the agent from
# detached (background) subagent dispatch in pi. Token order: thinking
# before detach, detach last. The pi
# frontmatter is constructed, never copied
# wholesale: pi's loader requires name and description, resolves bare
# model ids against its default provider, and whitelists tools, while
# opencode's per-file schema is closed (unknown keys, tools included,
# make it silently drop the agent), so neither side can consume the
# other's frontmatter verbatim. Source files without a "# pi:" comment
# are opencode-only and are skipped.

set -e

# Shared scaffold (colors, output-argument contract): resolve this
# script through any stow symlink, then locate the repo-root library
# from its git toplevel, falling back to the conventional clone location
# for a copy running outside any repository.
SCRIPT_FILE="$(readlink -f "${BASH_SOURCE[0]}")"
source "$(git -C "$(dirname "$SCRIPT_FILE")" rev-parse --show-toplevel 2>/dev/null || echo "$HOME/.dotfiles")/lib/rules-generator-common.sh"

# Paths: the fleet sources no longer sit next to the script after its
# move into pi/; resolve them from the repo root one level above.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
AGENT_SRC_DIR="$(cd "$SCRIPT_DIR/.." && pwd -P)/opencode/.config/opencode/agents"

# Output location: an optional first argument redirects the generated
# files into a scratch directory (used by the sync test to regenerate
# off-host); the shared parse applies the same empty and extra-argument
# rejections as the rules compilers.
rules_generator_parse_output_arg "$HOME/.pi/agent/agents" "output-dir" "$@"
OUTPUT_DIR="$OUTPUT_PATH"

echo -e "${YELLOW}Generating pi agents from the opencode fleet...${NC}"
echo "  Agent sources: $AGENT_SRC_DIR"
echo "  Output: $OUTPUT_DIR"

mkdir -p "$OUTPUT_DIR"

generated=0
skipped=0
for src in "$AGENT_SRC_DIR"/*.md; do
    base="$(basename "$src" .md)"

    # Frontmatter is the block between the first two '---' lines.
    close_line="$(awk 'NR > 1 && /^---[[:space:]]*$/ {print NR; exit}' "$src")"
    if [[ -z "$close_line" ]]; then
        echo -e "${RED}  Error: $base.md has no closing frontmatter delimiter${NC}" >&2
        exit 1
    fi

    # The "# pi:" compile directive; sources without it stay opencode-only.
    pi_line="$(awk -v stop="$close_line" 'NR < stop && /^# pi: / {print; exit}' "$src")"
    if [[ -z "$pi_line" ]]; then
        echo "  Skipping $base.md (opencode-only, no # pi: directive)"
        skipped=$((skipped + 1))
        continue
    fi

    name="$base"
    description="$(awk -v stop="$close_line" 'NR < stop && /^description: / {sub(/^description: /, ""); print; exit}' "$src")"
    model="$(sed -n 's/^# pi: model=\([^ ]*\).*$/\1/p' <<<"$pi_line")"
    tools="$(sed -n 's/^# pi: model=[^ ]* tools=//p' <<<"$pi_line")"

    # Optional trailing "detach=false" directive token; it must be the last
    # token, so anything else after "tools=" belongs to the tools list.
    detach="true"
    if [[ "$tools" == *" detach=false" ]]; then
        detach="false"
        tools="${tools%" detach=false"}"
    fi

    # Optional trailing "thinking=<level>" directive token; like model and
    # tools the value is unvalidated here, and the repo chart pin gates
    # wrong values at the suite level.
    thinking=""
    if [[ "$tools" == *" thinking="* ]]; then
        thinking="${tools##* thinking=}"
        tools="${tools%" thinking=$thinking"}"
    fi

    missing=()
    if [[ -z "$description" ]]; then missing+=("description"); fi
    if [[ -z "$model" ]]; then missing+=("model (in # pi: directive)"); fi
    if [[ -z "$tools" ]]; then missing+=("tools (in # pi: directive)"); fi
    if (( ${#missing[@]} > 0 )); then
        echo -e "${RED}  Error: $base.md is missing: ${missing[*]}${NC}" >&2
        exit 1
    fi

    # Atomic write: mktemp in the output dir keeps mv on the same
    # filesystem, and mv over an existing symlink replaces the link
    # itself rather than writing through it.
    out="$OUTPUT_DIR/$base.md"
    tmp="$(mktemp "$OUTPUT_DIR/.${base}.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    {
        echo "---"
        echo "name: $name"
        echo "description: $description"
        echo "model: $model"
        echo "tools: $tools"
        if [[ -n "$thinking" ]]; then
            echo "thinkingLevel: $thinking"
        fi
        if [[ "$detach" == "false" ]]; then
            echo "detach: false"
        fi
        echo "---"
        tail -n +"$((close_line + 1))" "$src"
    } > "$tmp"
    mv "$tmp" "$out"
    trap - EXIT

    if [[ -n "$thinking" ]]; then
        echo "  $base.md -> $out (model=$model, tools=$tools, thinking=$thinking)"
    else
        echo "  $base.md -> $out (model=$model, tools=$tools)"
    fi
    generated=$((generated + 1))
done

if (( generated == 0 )); then
    echo -e "${RED}  Error: no dual-harness agent sources found in $AGENT_SRC_DIR${NC}" >&2
    exit 1
fi

echo -e "${GREEN}✓ Generated $generated pi agent file(s)${NC} ($skipped opencode-only skipped)"
echo ""
