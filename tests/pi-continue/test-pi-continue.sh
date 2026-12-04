#!/usr/bin/env bash
#
# Tests for the pi-continue runner. Self-contained: a fake pi binary
# (invocation recorder with a scripted outcome plan) drives the engine
# through the PI_CONTINUE_BIN / PI_CONTINUE_STATE_DIR /
# PI_CONTINUE_WAIT_SECONDS / PI_CONTINUE_MIN_PROGRESS_SECONDS /
# PI_CONTINUE_NO_PROGRESS_LIMIT seams, asserting productive-cycle budget
# counting across quota hits (no-progress re-parks, the never-reset
# bound, and the wall-time fallback included), cycle-differentiated
# prompts and the completion-claim challenge cycle, pi's first-use
# session-warning classification, truncation as a non-quota stop,
# attach-only session identity (auto-resolution by newest mtime, --session
# pinning declared and canonicalized to pi's two-token wire form, the
# never-create invariant), park math, per-session retention,
# the --follow launch-plus-tail contract, and flag passthrough isolation,
# with no model injection anywhere. When the real pi is on PATH,
# PI_VALUE_FLAGS is additionally pinned against live `pi --help` and the
# declared flag tables checked against the documented set (the -n
# carve-out excepted); without it those checks skip.
#
# Hermetic: the fake pi substitutes via PI_CONTINUE_BIN, state lives
# under mktemp via PI_CONTINUE_STATE_DIR, parks are pinned via
# PI_CONTINUE_WAIT_SECONDS, and session resolution reads a per-scenario
# fixture root injected as PI_CODING_AGENT_SESSION_DIR (always overridden
# by pc(): never the real ~/.pi, and never an ambient
# PI_CODING_AGENT_SESSION_DIR, which interactive shells may export); no
# network, no provider calls, and no real ~/.local/share/pi writes.
# Detached scenarios assert on engine.log and the fake's recorded state
# rather than launcher stdout, and the fake's success modes sleep briefly
# so a ride's engine outlives the launcher's readiness poll grid; both
# per the launch-race guidance from the script's unit report.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PC="$REPO_ROOT/agents/.local/bin/pi-continue"

source "$REPO_ROOT/tests/lib/harness.sh"

# Prompt constants extracted from the engine under test, so assertions
# track the source instead of restating it; the marker rides to the fake
# through the environment. There is no model constant: the supervisor
# never injects a model.
complete_marker="$(sed -n "s/^COMPLETE_MARKER='\(.*\)'$/\1/p" "$PC")"
marker_instruction="$(sed -n "s/^MARKER_INSTRUCTION='\(.*\)'$/\1/p" "$PC")"
default_prompt="$(sed -n "s/^DEFAULT_PROMPT='\(.*\)'$/\1/p" "$PC")"
resume_note="$(sed -n "s/^RESUME_NOTE='\(.*\)'$/\1/p" "$PC")"
resume_prompt="${resume_note} ${marker_instruction}"
challenge_prompt="$(sed -n "s/^CHALLENGE_PROMPT='\(.*\)'$/\1/p" "$PC")"
export PI_FAKE_MARKER="$complete_marker"
with_marker() { # first-line; the cycle-1 ride prompt with the marker line appended
	printf '%s\n%s' "$1" "$marker_instruction"
}

refuse() { # label; rest is the command to attempt
	local label="$1"; shift
	if pc "$@" </dev/null >/dev/null 2>&1; then bad "$label"; else ok "$label"; fi
}

refuse_rc() { # expected_status label; rest is the command to attempt
	local want="$1" label="$2"; shift 2
	local rc=0
	pc "$@" </dev/null >/dev/null 2>&1 || rc=$?
	assert_eq "$label" "$want" "$rc"
}

ROOT="$(mktemp -d)"
follower=""
cleanup() {
	local pf pid
	[[ -n "$follower" ]] && kill "$follower" 2>/dev/null
	for pf in "$ROOT"/*/state/run.pid; do
		[[ -f "$pf" ]] || continue
		pid="$(cat "$pf" 2>/dev/null)"
		if [[ "$pid" =~ ^[0-9]+$ ]]; then
			kill "$pid" 2>/dev/null
			sleep 0.1
			kill -9 "$pid" 2>/dev/null
		fi
	done
	rm -rf "$ROOT"
}
trap cleanup EXIT

# pi's documented session group-dir encoding: the cwd with its leading
# separator removed and /, \, : replaced by -, wrapped in leading -- and
# trailing --. The fixture roots mirror it so resolution has a target.
grp_name_for() { # path; pi's documented group-dir name for a path
	printf '%s' "$1" | sed -e 's#^/##' -e 's#[/\\:]#-#g'
}
grp_name() {
	grp_name_for "$(pwd)"
}

FAKE="$ROOT/fake-pi"
cat >"$FAKE" <<'EOF'
#!/usr/bin/env bash
# Recorder fake: appends this invocation's argv to $FAKE_STATE/args
# (tab-separated, one record per invocation; a prompt carrying the
# appended marker line spans physical lines, and every record starts
# with a tab), counts calls in $FAKE_STATE/count, and follows
# $FAKE_STATE/plan line N for call N. pi print-mode shapes: a failed
# call prints its error to stderr and nothing to stdout, a successful
# one prints final-message text to stdout, and there is no banner.
# quota (immediate quota fail: the dead-window shape where wall time is
#   all the classifier has),
# productive (one stdout content line, then the quota fail; real pi
#   cannot produce this shape, a failed call prints no stdout, it
#   exists to pin the content half of made_progress), silent (exit 0
#   with no stdout and no marker: the degenerate clean-turn shape the
#   consecutive-clean-turn cap exists for),
# slowquota (a FAKE_SLOW wait, then the quota fail: the real-pi primary
#   productive signal, elapsed time over the floor),
# deadwindow (pi's real first-use session warning on stderr, then the
#   quota fail, empty stdout: the dead-window session 1 shape),
# warning429 (only the warning line, its session id carrying a
#   non-digit-bounded 429, exit 1: the id must never read as quota),
# deadwindow-slow (the warning, a FAKE_SLOW wait, then the quota fail:
#   the elapsed-floor productive control with the warning present),
# complete (a work line, a short FAKE_OK_SLEEP, then the completion
#   marker as the final line),
# complete_ansi (the marker wrapped in ANSI escape sequences),
# complete_quota (quota text with the marker still last, so the
#   completion claim has to fire before quota classification),
# marker_mid_quota (a bare marker line mid-output, which must not stop
#   the ride), truncation (partial stdout, pi's exact truncation stderr
#   string, exit 1), crossproject (pi's cross-project pin shape at
#   engine stdin EOF: the notice and the fork prompt on stderr, where
#   real pi's takeOverStdout puts them, exit 0 and no Aborted. line,
#   which prints only when stdin answers: a ride that did nothing),
#   notice_quote (model output quoting the notice line alone, then a
#   quota fail: the cross-project classifier requires the notice AND
#   the fork prompt, so this must never stop a ride), aborted_only
#   (model output that merely ends in Aborted., exit 0: equally never
#   a cross-project stop), nosuchsession (pi's hard error for an
#   unknown --session pin: exits 1, creates nothing), fail, slow, or
#   ok by default. The success modes sleep FAKE_OK_SLEEP so the engine's
#   armed-pidfile window outlasts the launcher's 0.1s readiness poll
#   grid.
n=$(( $(cat "$FAKE_STATE/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$FAKE_STATE/count"
{ printf '\t%s' "$@"; printf '\n'; } >>"$FAKE_STATE/args"
mode="$(sed -n "${n}p" "$FAKE_STATE/plan" 2>/dev/null)"
quota_fail() { echo "Error 429: rate limit exceeded" >&2; exit 1; }
session_warning() { printf 'Warning: No project session found with id %s; creating a new session with that id.\n' "$1"; }
case "${mode:-ok}" in
	quota)           quota_fail ;;
	productive)      echo "worked through the todo list"; quota_fail ;;
	slowquota)       sleep "${FAKE_SLOW:-5}"; quota_fail ;;
	deadwindow)      session_warning "pi-continue-20261022T010402-$$" >&2; quota_fail ;;
	warning429)      session_warning "pi-continue-20261022T010402-429" >&2; exit 1 ;;
	deadwindow-slow) session_warning "pi-continue-20261022T010402-$$" >&2; sleep "${FAKE_SLOW:-5}"; quota_fail ;;
	complete)        echo "wrapped up the remaining work"; sleep "${FAKE_OK_SLEEP:-0.3}"; printf '%s\n' "$PI_FAKE_MARKER"; exit 0 ;;
	complete_ansi)   printf '\e[32m%s\e[0m\n' "$PI_FAKE_MARKER"; exit 0 ;;
	complete_quota)  echo "Error 429: rate limit exceeded"; printf '%s\n' "$PI_FAKE_MARKER"; exit 1 ;;
	marker_mid_quota) printf '%s\n' "$PI_FAKE_MARKER"; echo "more work continues past the mention"; quota_fail ;;
	truncation)      echo "partial answer text, cut off mid-sentence"; echo "Response was truncated: the model reached its output token limit." >&2; exit 1 ;;
	crossproject)    echo "Session found in different project: /elsewhere/project" >&2; printf 'Fork this session into current directory? [y/N] ' >&2; exit 0 ;;
	notice_quote)    echo "Session found in different project: /elsewhere/project"; quota_fail ;;
	aborted_only)    echo "model output that happens to end in pi's abort line"; echo "Aborted."; exit 0 ;;
	nosuchsession)   echo "No session found matching 'deadpin'" >&2; exit 1 ;;
	silent)          exit 0 ;;
	fail)            echo "fatal: unrecoverable failure" >&2; exit 3 ;;
	slow)            echo "slow line one"; sleep "${FAKE_SLOW:-5}"; echo "slow line two"; exit 0 ;;
	*)               echo "fake session $n start"; sleep "${FAKE_OK_SLEEP:-0.3}"; echo "fake session $n done"; exit 0 ;;
esac
EOF
chmod +x "$FAKE"

fresh() { # name; new isolated state dir, fake control files, session fixture
	STATE="$ROOT/$1/state"
	FAKE_STATE="$ROOT/$1/fake"
	SESSIONS="$ROOT/$1/sessions"
	SESSIONS_OVERRIDE=''
	GROUP_DIR="$SESSIONS/--$(grp_name)--"
	mkdir -p "$STATE" "$FAKE_STATE" "$GROUP_DIR"
	: >"$FAKE_STATE/args"
	: >"$FAKE_STATE/count"
	: >"$FAKE_STATE/plan"
	# One seeded session so flagless scenarios resolve a ride id; its
	# mtime is older than every resolution fixture's and, being the
	# lexicographically largest filename, it also proves the engine
	# ranks by mtime, not by filename. Resolution-scenarios reshape or
	# empty this fixture.
	touch -d '2026-01-01 00:00:00' "$GROUP_DIR/20260101T000000_seed-$1.jsonl"
	# exported live: the engine and its fake are grandchildren that must
	# see the current scenario's control files
	export FAKE_STATE
}

PC_ENV=()
pc() { # pi-continue under test, seams wired for the current scenario
	env PI_CONTINUE_BIN="$FAKE" PI_CONTINUE_STATE_DIR="$STATE" \
		PI_CODING_AGENT_SESSION_DIR="${SESSIONS_OVERRIDE:-$SESSIONS}" \
		${PC_ENV[@]+"${PC_ENV[@]}"} "$PC" "$@"
}

# The engine is a zsh script; a parse slip would surface as confusing
# per-test failures long before their cause, so pin the syntax upfront.
# stderr is captured for the failure message; stdout stays clean either way.
zsh_parse_err="$(zsh -n "$PC" 2>&1 >/dev/null)" \
	&& ok "the script parses clean as zsh" \
	|| bad "the script parses clean as zsh ($zsh_parse_err)"

wait_for() { # timeout_seconds; rest is a poll command run until it succeeds
	local deadline=$(( $(date +%s) + $1 )); shift
	while (( $(date +%s) < deadline )); do
		if "$@" >/dev/null 2>&1; then return 0; fi
		sleep 0.1
	done
	return 1
}

engine_idle() { [[ ! -f "$STATE/run.pid" ]]; }
proc_gone() { ! kill -0 "$1" 2>/dev/null; }
fake_calls() { cat "$FAKE_STATE/count" 2>/dev/null || echo 0; }
ride_id() { cat "$STATE/session.id" 2>/dev/null; }
invocation_args() { # n; prints the nth recorded invocation, one arg per line
	# a ride prompt carries the appended marker line, so a record spans
	# physical lines; records are delimited by their leading tab
	awk -v n="$1" '/^\t/{rec++} rec==n' "$FAKE_STATE/args" \
		| sed 's/^\t//' | tr '\t' '\n' | sed '/^$/d'
}
assert_invocation() { # label n expected-args...
	local label="$1" n="$2"; shift 2
	assert_eq "$label" "$(printf '%s\n' "$@")" "$(invocation_args "$n")"
}

# A non-interactive shell backgrounds jobs with SIGINT ignored, exec
# preserves that disposition, and no shell can unignore it, so a plain
# background launch would make the follower immune to the very signal
# under test. perl (or python3) can restore SIG_DFL via sigaction before
# exec, which is the only faithful way to simulate Ctrl-C from a script.
reset_int=()
if command -v perl >/dev/null 2>&1; then
	reset_int=(perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV')
elif command -v python3 >/dev/null 2>&1; then
	reset_int=(python3 -c 'import os, signal, sys
signal.signal(signal.SIGINT, signal.SIG_DFL)
os.execvp(sys.argv[1], sys.argv[1:])')
fi

echo "== budget counting across productive quota cycles =="
fresh budget
printf 'productive\nproductive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
out="$(pc run -n 3 ship the feature)"
PC_ENV=()
assert_contains "launcher detaches immediately" "$out" "detached (pid"
wait_for 15 engine_idle && ok "engine rides two quota windows and finishes" \
	|| bad "engine rides two quota windows and finishes"
assert_eq "three sessions ran under a three-session budget" "3" "$(fake_calls)"
assert_contains "the engine log names each invoking pi run" "$(cat "$STATE/engine.log")" \
	"session 1: invoking pi"
assert_contains "the final clean turn spent the last budget cycle" "$(cat "$STATE/engine.log")" \
	"session 3: clean turn 3 of budget 3; budget spent, quitting"
assert_contains "engine log records the PI_CONTINUE_WAIT_SECONDS park" "$(cat "$STATE/engine.log")" \
	"parking 0.5s"
assert_invocation "the final session resumes with only the resumption prompt" 3 \
	-p --session "$(ride_id)" -- "$resume_prompt"

fresh spent
printf 'productive\nproductive\nproductive\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 keep going >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "budget-spent run parks once then quits" \
	|| bad "budget-spent run parks once then quits"
assert_eq "budget spent stops at the second hit" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "engine log records the spent budget" "$log" "budget spent"
assert_contains "the quit fires on the Nth productive hit" "$log" \
	"productive quota hit 2 of budget 2; budget spent, quitting"

fresh hardfail
printf 'fail\n' >"$FAKE_STATE/plan"
pc run one shot only >/dev/null 2>&1
wait_for 10 grep -q "non-quota failure" "$STATE/engine.log" \
	&& ok "non-quota failure ends the run" || bad "non-quota failure ends the run"
assert_eq "non-quota failure is not retried" "1" "$(fake_calls)"
assert_contains "engine log records the non-quota failure" "$(cat "$STATE/engine.log")" \
	"non-quota failure rc=3"

fresh oneshot
printf 'quota\n' >"$FAKE_STATE/plan"
pc in 0 --session oneshot-pin --provider openai do it >/dev/null 2>&1
wait_for 10 grep -q "one-shot: invoking pi" "$STATE/engine.log" \
	&& ok "one-shot reaches its single invocation" || bad "one-shot reaches its single invocation"
wait_for 10 grep -q "one-shot: quota hit" "$STATE/engine.log" \
	&& ok "one-shot completes its single run" || bad "one-shot completes its single run"
assert_invocation "one-shot forwards pi flags after its duration" 1 \
	-p --session oneshot-pin --provider openai -- "do it"
assert_eq "the one-shot's --session pin persists in session.id" "oneshot-pin" "$(ride_id)"
assert_contains "the one-shot engine log names its invoking pi run" \
	"$(cat "$STATE/engine.log")" "one-shot: invoking pi"
assert_contains "one-shot quota hit is not retried" "$(cat "$STATE/engine.log")" \
	"one-shot: quota hit"
[[ -f "$STATE/last.1.out" ]] && ok "one-shot run retains its session output" \
	|| bad "one-shot run retains its session output"
assert_contains "one-shot output opens with the timestamped session stamp" \
	"$(head -n 1 "$STATE/last.1.out")" "pi-continue: invoking pi (session 1, "

echo "== the first-use session warning classifies as metadata (real-pi shape) =="
fresh deadwindow
# pi prints its first-use session warning on session 1, merged into the
# retained output; the warning line alone must classify as no progress,
# never as productive content, or a dead-window launch burns budget
printf 'deadwindow\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 1 dead window ride >/dev/null 2>&1
PC_ENV=()
wait_for 10 grep -q "no-progress quota hit 1 of" "$STATE/engine.log" \
	&& ok "a dead-window session 1 re-parks instead of reading productive" \
	|| bad "a dead-window session 1 re-parks instead of reading productive"
log="$(cat "$STATE/engine.log")"
assert_contains "the dead-window hit consumed no budget unit" "$log" \
	"no-progress quota hit 1 of 90 consecutive; no budget consumed"
assert_not_contains "the warning shape never reads as a productive hit" "$log" "productive quota hit"
assert_not_contains "a one-cycle budget is never burned on the warning shape" "$log" "budget spent"
wait_for 10 engine_idle && ok "the ride continues past the dead window to a clean finish" \
	|| bad "the ride continues past the dead window to a clean finish"
assert_contains "the budget quit fired on the following clean turn, not the warning" \
	"$(cat "$STATE/engine.log")" "session 2: clean turn 1 of budget 1; budget spent, quitting"
assert_eq "the retry after the dead window ran the second session" "2" "$(fake_calls)"
assert_contains "the real warning shape reached the retained session output" \
	"$(cat "$STATE/last.1.out")" "Warning: No project session found with id "

fresh warning429
# the warning line embeds the session id; a 429 inside that id must
# never read as a quota event, or the metadata line would keep the ride
# cycling instead of stopping on the honest non-quota failure
printf 'warning429\n' >"$FAKE_STATE/plan"
pc run warning id ride >/dev/null 2>&1
wait_for 10 grep -q "non-quota failure" "$STATE/engine.log" \
	&& ok "a 429 in the warning's session id never reads as quota" \
	|| bad "a 429 in the warning's session id never reads as quota"
log="$(cat "$STATE/engine.log")"
assert_contains "the warning-only session stops as a non-quota failure" "$log" \
	"non-quota failure rc=1; not retrying"
assert_not_contains "the warning id never starts a no-progress streak" "$log" "no-progress quota hit"
assert_not_contains "the warning id never counts a productive cycle" "$log" "productive quota hit"
assert_eq "the ride stopped after one invocation" "1" "$(fake_calls)"

fresh deadwindow_slow
# the warning present plus a slow child: the elapsed-floor signal must
# survive the warning exclusion, so a session that worked and then hit
# quota still counts productive (the F1 fix must not overcorrect)
printf 'deadwindow-slow\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 FAKE_SLOW=1.2 PI_CONTINUE_MIN_PROGRESS_SECONDS=1)
pc run -n 2 slow dead window >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "the slow warning ride finishes" || bad "the slow warning ride finishes"
log="$(cat "$STATE/engine.log")"
assert_contains "the elapsed floor classifies the slow warning session productive" "$log" \
	"productive quota hit 1 of budget 2; parking 0.5s"
assert_contains "the following clean turn spent the last cycle" "$log" \
	"session 2: clean turn 2 of budget 2; budget spent, quitting"

echo "== no-progress re-parks and the never-reset bound =="
fresh budget_free
# productive cycles count toward the budget while a no-progress attempt
# leaves it untouched: the quit fires on the Nth productive hit, not the
# Nth invocation
printf 'quota\nproductive\nproductive\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=3)
pc run -n 2 try again >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a no-progress fail followed by two productive hits ends on the budget" \
	|| bad "a no-progress fail followed by two productive hits ends on the budget"
assert_eq "the no-progress attempt ran but spent no budget unit" "3" "$(fake_calls)"
assert_contains "the fake's stderr quota error reached the retained session output" \
	"$(cat "$STATE/last.1.out")" "Error 429: rate limit exceeded"
log="$(cat "$STATE/engine.log")"
assert_contains "the quota-error prologue alone classifies no progress" "$log" \
	"no-progress quota hit 1 of 3 consecutive; no budget consumed"
assert_contains "the budget still quits on the second productive hit" "$log" \
	"productive quota hit 2 of budget 2; budget spent, quitting"

fresh repark
# an immediate quota fail right after a park means the reset never took:
# the engine re-parks on the same math without consuming budget, and the
# clean turns that follow spend the two-session budget
printf 'quota\nquota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 keep trying >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "two no-progress fails re-park before the clean turns spend the budget" \
	|| bad "two no-progress fails re-park before the clean turns spend the budget"
assert_eq "both re-parks ran before the two clean turns spent the budget" "4" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the ride ended on the second clean turn's budget spend" "$log" \
	"session 4: clean turn 2 of budget 2; budget spent, quitting"
assert_contains "no no-progress attempt ever consumed a budget unit" "$log" \
	"no-progress quota hit 1 of 90 consecutive; no budget consumed"
for n in 1 2 3 4; do
	[[ -f "$STATE/last.$n.out" ]] && ok "retry session $n keeps its own last.$n.out" \
		|| bad "retry session $n keeps its own last.$n.out"
done

fresh neverreset
# three consecutive no-progress attempts mean the window never opened:
# the bound quit fires even though the budget is far from spent
printf 'quota\nquota\nquota\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=3)
pc run -n 5 still trying >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "three consecutive no-progress attempts end the run" \
	|| bad "three consecutive no-progress attempts end the run"
assert_eq "the bound quit stops after the third attempt" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the engine reports the limit never reset" "$log" \
	"no-progress quota hit 3 consecutive; limit never reset, quitting"
assert_not_contains "the bound quit stays distinct from budget exhaustion" "$log" "budget spent"
assert_eq "the persisted streak reads three after the bound quit" "3" \
	"$(cat "$STATE/failed.count")"

fresh boundreset
# a productive session resets the consecutive count, so no-progress
# streaks on either side of it neither quit the run nor spend budget
printf 'quota\nproductive\nquota\nquota\nproductive\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=3)
pc run -n 2 push through >/dev/null 2>&1
PC_ENV=()
wait_for 20 engine_idle && ok "a productive session lets the run survive later no-progress streaks" \
	|| bad "a productive session lets the run survive later no-progress streaks"
assert_eq "the run reaches its fifth invocation before the budget quits" "5" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the consecutive count restarts after a productive session" "$log" \
	"no-progress quota hit 2 of 3 consecutive; no budget consumed"
assert_contains "the productive cycles still spend the budget" "$log" \
	"productive quota hit 2 of budget 2; budget spent, quitting"
assert_not_contains "the reset kept the bound from firing" "$log" "limit never reset"
assert_eq "the persisted streak reads zero after the productive budget quit" "0" \
	"$(cat "$STATE/failed.count")"

echo "== cycle-differentiated prompts and the completion marker =="
fresh prompts
# cycle 1 sends the caller's words plus the appended marker line, cycles
# 2 and up only the resumption prompt; the plan ends ok so the ride's
# clean turn spends the third cycle and the budget stops it there
printf 'productive\nproductive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 3 ship the feature >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a caller-prompt ride completes" \
	|| bad "a caller-prompt ride completes"
assert_invocation "cycle 1 sends the caller's prompt with the marker line appended" 1 \
	-p --session "$(ride_id)" -- "$(with_marker "ship the feature")"
assert_invocation "cycle 2 re-sends only the resumption prompt" 2 \
	-p --session "$(ride_id)" -- "$resume_prompt"
assert_invocation "cycle 3 still never sees the caller's original prompt" 3 \
	-p --session "$(ride_id)" -- "$resume_prompt"

fresh no_progress_repeats_prompt
# a no-progress attempt spends no cycle, so the retry re-sends the
# caller's prompt: the model may never have consumed the words, and the
# resumption note would claim a window reset that never happened
printf 'quota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 1 ship it >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a ride past a no-progress attempt finishes" \
	|| bad "a ride past a no-progress attempt finishes"
assert_invocation "the no-progress retry re-sends the caller's prompt with the marker line" 2 \
	-p --session "$(ride_id)" -- "$(with_marker "ship it")"

fresh productive_switches_to_resume
# a genuinely productive cycle is what switches later invocations to the
# resumption note
printf 'productive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 ship it >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a ride past a productive cycle finishes" \
	|| bad "a ride past a productive cycle finishes"
assert_invocation "the first productive cycle switches the next invocation to the resumption note" 2 \
	-p --session "$(ride_id)" -- "$resume_prompt"

fresh marker_in_prompt
# the append skips when the caller's own words already carry the marker
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 "wrap up; end with $complete_marker when finished" >/dev/null 2>&1
wait_for 10 engine_idle && ok "a self-marking prompt run completes" \
	|| bad "a self-marking prompt run completes"
assert_invocation "a caller prompt already carrying the marker is sent verbatim" 1 \
	-p --session "$(ride_id)" -- "wrap up; end with $complete_marker when finished"

fresh marker_last
# a first completion claim no longer stops the ride: it arms exactly one
# challenge session, and only the challenge's own marker ends it
printf 'complete\ncomplete\n' >"$FAKE_STATE/plan"
pc run finish the lot >/dev/null 2>&1
wait_for 10 engine_idle && ok "a confirming challenge ends the ride" \
	|| bad "a confirming challenge ends the ride"
assert_eq "the ride ended on the challenge, after two sessions" "2" "$(fake_calls)"
assert_invocation "the challenge session runs the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
log="$(cat "$STATE/engine.log")"
assert_contains "the confirming stop carries the challenge-confirmed wording and the child's rc" "$log" \
	"session 2: work complete (PI-CONTINUE: COMPLETE, rc=0, challenge confirmed)"
assert_not_contains "no clean-exit line rides on a challenge-confirmed stop" "$log" "completed cleanly"

fresh marker_ansi
# ANSI escapes are stripped before the last-line comparison, so an
# ANSI-wrapped marker still read as the terminal line and still earns
# its challenge
printf 'complete_ansi\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 finish in color >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "an ANSI-wrapped marker still earns its challenge" \
	|| bad "an ANSI-wrapped marker still earns its challenge"
assert_contains "the wrapped marker read as the terminal line" "$(cat "$STATE/engine.log")" \
	"completion marker claimed; challenging the claim in session 2"

fresh marker_quota
# the marker check runs before quota classification: a session whose
# last line is the marker despite a quota fail still earns its
# challenge, and the confirming challenge never reaches the park logic
printf 'complete_quota\ncomplete\n' >"$FAKE_STATE/plan"
pc run finish through the hit >/dev/null 2>&1
wait_for 10 engine_idle && ok "a marker under a quota fail still earns its challenge" \
	|| bad "a marker under a quota fail still earns its challenge"
log="$(cat "$STATE/engine.log")"
assert_contains "the claim fired before quota classification" "$log" \
	"completion marker claimed; challenging the claim in session 2"
assert_not_contains "the quota hit never reached the park logic" "$log" "parking"

fresh marker_mid
# a bare marker line mid-output is a mention, not a stop: the ride
# continues, spends a productive cycle, and stops on the budget once the
# following clean turn spends the last one
printf 'marker_mid_quota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 mention and keep going >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a mid-output marker mention does not stop the ride" \
	|| bad "a mid-output marker mention does not stop the ride"
assert_eq "the ride continued past the mention to a second session" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the mention session spent a productive cycle" "$log" \
	"session 1: productive quota hit 1 of budget 2"
assert_contains "the following clean turn spent the last cycle" "$log" \
	"session 2: clean turn 2 of budget 2; budget spent, quitting"
assert_not_contains "no complete report for a mid-output mention" "$log" "work complete"

echo "== the challenge cycle: one challenge per completion claim =="
fresh challenge_first_claim
# the first marker never ends the ride: exactly one challenge session
# follows it, running the enumeration prompt, and the ride goes on
printf 'complete\nok\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 claim and get challenged >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "the ride continues past a challenged claim" \
	|| bad "the ride continues past a challenged claim"
assert_invocation "the first marker arms one challenge running the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_eq "exactly one challenge followed the first claim" "1" \
	"$(grep -c 'completion marker claimed' "$STATE/engine.log")"
assert_eq "the challenge counted no session beyond its own" "3" "$(fake_calls)"

fresh challenge_finds_work
# the challenge ends rc 0 without the marker: the model found remaining
# work, so the ride continues on the normal resumption prompt without a
# park; the park length stays pinned to prove the transition parks
# nothing
printf 'complete\nok\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 challenged with work left >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a work-finding challenge continues the ride without parking" \
	|| bad "a work-finding challenge continues the ride without parking"
assert_eq "the ride reached three sessions with no park in between" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the work-finding challenge spent a productive cycle" "$log" \
	"session 2: productive challenge 1 of budget 2; work found, continuing immediately with session 3"
assert_not_contains "the work-found transition parks nothing" "$log" "; parking "
assert_invocation "the session after a work-finding challenge resumes the normal cycle immediately" 3 \
	-p --session "$(ride_id)" -- "$resume_prompt"
assert_contains "the final clean turn spent the last cycle" "$log" \
	"session 3: clean turn 2 of budget 2; budget spent, quitting"
assert_not_contains "work found is never read as completion" "$log" "work complete"

fresh challenge_budget
# the same work-found continuation under -n: the challenge's cycle still
# spends the budget and the budget quit still outranks the continuation;
# with no park length pinned the default 600s park would outlast the
# engine_idle wait, so a clean finish proves no park ran
printf 'complete\nok\nproductive\n' >"$FAKE_STATE/plan"
pc run -n 2 challenged on a budget >/dev/null 2>&1
wait_for 10 engine_idle && ok "a budgeted work-found challenge ride ends on the budget" \
	|| bad "a budgeted work-found challenge ride ends on the budget"
assert_eq "the budget quit stopped after the second productive cycle" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the budgeted work-finding challenge logs the immediate continuation" "$log" \
	"session 2: productive challenge 1 of budget 2; work found, continuing immediately with session 3"
assert_contains "the budget quit still fires ahead of the continuation" "$log" \
	"session 3: productive quota hit 2 of budget 2; budget spent, quitting"
assert_not_contains "no park runs on the work-found transition at the default park length" "$log" "; parking "

fresh challenge_quota
# the challenge itself hits quota: existing parking rules apply
# unchanged, the quota hit with progress spends a cycle, and the ride
# goes on to a later confirmed completion; a progress-passing quota hit
# is classifiable content, so the claim's challenge clears and session
# 3 resumes the normal cycle
printf 'complete\nproductive\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run challenged through a window >/dev/null 2>&1
PC_ENV=()
wait_for 20 engine_idle && ok "a quota-hit challenge parks and the ride continues" \
	|| bad "a quota-hit challenge parks and the ride continues"
assert_invocation "the quota-hit challenge ran the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_invocation "the session after the progress-making quota challenge resumes the normal cycle" 3 \
	-p --session "$(ride_id)" -- "$resume_prompt"
log="$(cat "$STATE/engine.log")"
assert_contains "the challenge's quota hit keeps the existing parking rules" "$log" \
	"session 2: productive quota hit 1; unbounded ride continues"
assert_contains "the quota-hit challenge parked before resuming" "$log" "parking 0.5s"
assert_contains "the ride later ended on a confirmed completion" "$log" \
	"challenge confirmed"
assert_not_contains "the quota challenge never reported clean completion" "$log" \
	"completed cleanly"

fresh challenge_no_progress
# a quota fail that eats the challenge (no progress: the enumeration
# never reached the model) re-parks with the claim still challenged, so
# the retry re-asks the enumeration instead of dropping it; the claim
# is never taken for granted and the ride continues past the re-ask
printf 'complete\nquota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=5)
pc run -n 2 claim challenged through a dead window >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a quota-eaten challenge re-parks with the claim still challenged" \
	|| bad "a quota-eaten challenge re-parks with the claim still challenged"
assert_invocation "the quota-eaten challenge ran the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_invocation "the retry after the quota-eaten challenge re-asks the enumeration" 3 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
log="$(cat "$STATE/engine.log")"
assert_contains "the quota-eaten challenge re-parked as no progress" "$log" \
	"session 2: no-progress quota hit 1 of 5 consecutive"
assert_contains "the ride ended on the budget only after the re-asked challenge" "$log" \
	"session 4: clean turn 2 of budget 2; budget spent, quitting"

fresh challenge_zeroes_streak
# a claim session is productive (marker content ends it, whatever the
# child's rc), so it zeroes the no-progress streak: the quota hit eating
# its challenge starts a fresh count instead of extending the pre-claim
# streak, and the never-reset bound does not fire early
printf 'quota\nquota\ncomplete\nquota\ncomplete\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=3)
pc run claim after a streak >/dev/null 2>&1
PC_ENV=()
wait_for 20 engine_idle && ok "a claim after no-progress hits restarts the streak" \
	|| bad "a claim after no-progress hits restarts the streak"
log="$(cat "$STATE/engine.log")"
assert_contains "the claim logged between the pre-claim streak and the post-claim hit" "$log" \
	"session 3: completion marker claimed; challenging the claim in session 4"
assert_contains "the post-claim quota hit re-parks on a fresh streak of one" "$log" \
	"session 4: no-progress quota hit 1 of 3 consecutive"
assert_not_contains "the never-reset bound never fired on the carried streak" "$log" \
	"limit never reset"
assert_contains "the ride still ended on a confirmed completion" "$log" \
	"challenge confirmed"
assert_eq "the confirmed stop was the fifth session" "5" "$(fake_calls)"

fresh challenge_confirms_under_quota
# the challenge ends with the marker despite a quota fail: the claim
# confirms, and the confirmed stop carries the challenge's non-zero rc
printf 'complete\ncomplete_quota\n' >"$FAKE_STATE/plan"
pc run claim confirmed through a hit >/dev/null 2>&1
wait_for 10 engine_idle && ok "a challenge ending in the marker under a quota fail ends the ride" \
	|| bad "a challenge ending in the marker under a quota fail ends the ride"
assert_invocation "the confirming challenge ran the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_contains "the confirmed stop carries the challenge's non-zero rc" \
	"$(cat "$STATE/engine.log")" \
	"work complete (PI-CONTINUE: COMPLETE, rc=1, challenge confirmed)"

fresh challenge_reset
# challenged resets on any session that does not end in the marker, so
# a second fresh claim earns a second challenge
printf 'complete\nok\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run claim, challenged, claim again >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a second fresh claim earns a second challenge" \
	|| bad "a second fresh claim earns a second challenge"
assert_eq "both fresh claims were challenged" "2" \
	"$(grep -c 'completion marker claimed' "$STATE/engine.log")"
assert_invocation "the first claim's challenge ran the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_invocation "the second claim's challenge ran the enumeration prompt again" 4 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_eq "the second challenge confirmed and ended the ride" "4" "$(fake_calls)"
assert_contains "the ride ended on the second challenge's confirmation" \
	"$(cat "$STATE/engine.log")" "challenge confirmed"

echo "== loop rides: clean turns run back-to-back; bare resumes end ==="
fresh loop_ride_budget
# a prompt-carrying ride's clean marker-less turn means work remains: the
# next session follows at once with no park, and each clean turn spends a
# productive cycle, so the budget still ends the ride
printf 'ok\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 loop the objective >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a two-clean-turn budgeted ride ends on the budget" \
	|| bad "a two-clean-turn budgeted ride ends on the budget"
assert_eq "the second session followed the first immediately" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the clean turn continued the ride without parking" "$log" \
	"session 1: clean turn 1 of budget 2; continuing immediately with session 2"
assert_not_contains "the clean-turn transition parks nothing" "$log" "; parking "
assert_contains "the second clean turn spent the last cycle" "$log" \
	"session 2: clean turn 2 of budget 2; budget spent, quitting"
assert_invocation "the session after a clean turn resumes with the resumption note" 2 \
	-p --session "$(ride_id)" -- "$resume_prompt"

fresh loop_ride_unbounded
# unbounded: clean turns keep the ride going until the challenge-confirmed
# marker ends it; a clean turn never ends a prompt-carrying ride
printf 'ok\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run loop until done >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "an unbounded ride runs past clean turns to the confirmed marker" \
	|| bad "an unbounded ride runs past clean turns to the confirmed marker"
assert_eq "the ride ran past the clean turn to the confirming challenge" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the unbounded clean turn continues immediately" "$log" \
	"session 1: clean turn 1; unbounded ride continues; session 2 proceeding now"
assert_contains "the ride ended on the confirmed marker, not the clean turn" "$log" \
	"challenge confirmed"
assert_not_contains "a loop ride never reports a clean completion" "$log" "completed cleanly"

fresh clean_turn_cap_parks
# the degenerate ride: a session that exits 0 with no output loops the
# clean-turn path with no quota signal and no marker; the
# consecutive-clean-turn cap parks it with the clean-turn-cap signal,
# throttling the burst without ending the ride (the trailing fail
# session terminates the ride deterministically for the test)
printf 'silent\nsilent\nsilent\nsilent\nsilent\nfail\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_CLEAN_TURN_LIMIT=2 PI_CONTINUE_WAIT_SECONDS=0.5)
pc run silent loop >/dev/null 2>&1
PC_ENV=()
wait_for 15 grep -q "clean-turn cap reached" "$STATE/engine.log" \
	&& ok "the degenerate clean loop parks at the cap" \
	|| bad "the degenerate clean loop parks at the cap"
wait_for 15 grep -q "session 3: invoking pi" "$STATE/engine.log" \
	&& ok "the ride ran past the cap park to the next session" \
	|| bad "the ride ran past the cap park to the next session"
wait_for 15 engine_idle \
	&& ok "the trailing fail session ended the degenerate ride" \
	|| bad "the trailing fail session ended the degenerate ride"
log="$(cat "$STATE/engine.log")"
assert_contains "the cap park names the clean-turn cap and the next session" "$log" \
	"clean turn 2 of 2 consecutive; clean-turn cap reached, parking 0.5s until session 3"
assert_eq "the cap parks once per two-clean-turn burst, twice over the five-silent ride" "2" \
	"$(grep -c 'clean-turn cap reached' "$STATE/engine.log")"
assert_not_contains "the cap park never borrows the no-progress wording" "$log" \
	"no-progress quota hit"
assert_not_contains "the cap never fires the never-reset bound" "$log" "limit never reset"

fresh clean_turn_cap_continues
# a working ride crosses the cap and keeps going: the cap parks, it
# never kills, so six clean sessions over a limit of two produce three
# parks and still end on the challenge-confirmed marker
printf 'ok\nok\nok\nok\nok\nok\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_CLEAN_TURN_LIMIT=2 PI_CONTINUE_WAIT_SECONDS=0.5)
pc run working past the cap >/dev/null 2>&1
PC_ENV=()
wait_for 20 engine_idle && ok "a working ride continues past the cap" \
	|| bad "a working ride continues past the cap"
assert_eq "all six clean sessions ran before the claim" "8" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_eq "the cap parked once per burst, three times" "3" \
	"$(grep -c 'clean-turn cap reached' "$STATE/engine.log")"
assert_contains "the ride still ended on the confirmed marker" "$log" "challenge confirmed"
assert_not_contains "the cap never ends a working ride" "$log" "quitting"
assert_not_contains "a capped working ride never reports a clean completion" "$log" \
	"completed cleanly"

fresh clean_turn_cap_terminal_line
# the cap park's operator-facing line maps its four values into four
# conversions: the streak, the cap, the park seconds, and the next
# session number, exactly one line per park (run through a directly
# detached engine because the launcher's child prints to the detached
# stdout, which no test can capture)
printf 'silent\nsilent\nfail\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_DETACHED=1 PI_CONTINUE_CLEAN_TURN_LIMIT=2 PI_CONTINUE_WAIT_SECONDS=0.5)
out="$(pc run silent loop 2>/dev/null)"
PC_ENV=()
assert_contains "the cap park's terminal line names the streak, the cap, the park, and the next session" "$out" \
	"clean-turn cap (clean turn 2 of 2 consecutive); parked 0.5s, then session 3 (pi-continue stop to cancel)"
assert_eq "each cap park prints exactly one terminal line" "1" \
	"$(grep -c 'clean-turn cap' <<<"$out")"

fresh bare_resume_clean_exit
# a bare resume ride (no prompt) keeps the carve-out contract: a clean
# completion ends the ride, the interrupted work being done; and since
# the engine stops it on any clean exit, the ride's session receives no
# marker protocol, because instructing the marker there would hand the
# session a stop rule the engine does not honor
printf 'ok\n' >"$FAKE_STATE/plan"
pc run >/dev/null 2>&1
wait_for 10 engine_idle && ok "a bare resume ends on the clean completion" \
	|| bad "a bare resume ends on the clean completion"
assert_eq "the bare resume ran exactly one session" "1" "$(fake_calls)"
assert_invocation "the bare resume's session receives no marker protocol" 1 \
	-p --session "$(ride_id)" -- "$default_prompt"
assert_contains "the bare resume logged the clean completion" "$(cat "$STATE/engine.log")" \
	"session 1: run completed cleanly"
assert_not_contains "the bare resume never spends budget on the clean exit" \
	"$(cat "$STATE/engine.log")" "budget spent"

fresh bare_resume_renotes
# cycles 2 and up of a bare ride (reached after a productive quota hit)
# follow the same no-protocol rule: the resumption note rides alone,
# since the carve-out still ends the ride on any clean exit
printf 'productive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a bare ride stops on the clean turn after a productive hit" \
	|| bad "a bare ride stops on the clean turn after a productive hit"
assert_eq "the bare ride ran the productive hit and the resumption session" "2" "$(fake_calls)"
assert_invocation "the bare ride's resumption session receives only the note, no marker protocol" 2 \
	-p --session "$(ride_id)" -- "$resume_note"
assert_contains "the bare ride still ends by the carve-out on the clean turn" \
	"$(cat "$STATE/engine.log")" "session 2: run completed cleanly"

fresh bare_resume_spontaneous_marker
# the output-based marker check stays armed with no marker protocol
# sent: a bare-ride session that ends in the marker anyway earns the
# same challenge cycle as a prompt-carrying ride's
printf 'complete\ncomplete\n' >"$FAKE_STATE/plan"
pc run >/dev/null 2>&1
wait_for 15 engine_idle && ok "a bare ride's spontaneous marker earns the challenge" \
	|| bad "a bare ride's spontaneous marker earns the challenge"
assert_invocation "the challenge ran the enumeration prompt" 2 \
	-p --session "$(ride_id)" -- "$challenge_prompt"
assert_contains "the confirmed marker ended the bare ride" \
	"$(cat "$STATE/engine.log")" "challenge confirmed"

echo "== unbounded ride =="
fresh unbounded
# no -n: the ride outlasts any default and ends on a challenge-confirmed
# marker, never on a budget report
printf 'productive\nproductive\nproductive\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
out="$(pc run ride it out)"
PC_ENV=()
wait_for 20 engine_idle && ok "the unbounded ride ends on the confirmed marker" \
	|| bad "the unbounded ride ends on the confirmed marker"
assert_contains "the launcher detached the unbounded engine" "$out" "detached (pid"
assert_eq "the ride outlasted three productive windows before the marker" "5" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the engine logs the ride as unbounded, until the marker" "$log" \
	"unbounded, until PI-CONTINUE: COMPLETE"
assert_contains "the ride quits with the confirmed complete report, not a budget line" "$log" \
	"work complete (PI-CONTINUE: COMPLETE, rc=0, challenge confirmed)"
assert_not_contains "an unbounded ride never reports a spent budget" "$log" "budget spent"
assert_contains "productive hits on an unbounded ride just re-park" "$log" \
	"unbounded ride continues"

fresh unbounded_neverreset
# the never-reset bound stays active without -n
printf 'quota\nquota\nquota\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=3)
pc run ride a dead window >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "an unbounded ride still honors the never-reset bound" \
	|| bad "an unbounded ride still honors the never-reset bound"
assert_eq "the bound quit stopped after the third attempt" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the never-reset report fires on an unbounded ride" "$log" \
	"no-progress quota hit 3 consecutive; limit never reset, quitting"
assert_not_contains "the unbounded quit stays distinct from budget exhaustion" "$log" "budget spent"
assert_eq "the unbounded bound quit leaves the streak persisted" "3" \
	"$(cat "$STATE/failed.count")"

echo "== wall-time fallback for content-less quota hits =="
fresh fallback_up
# the time half of the conjunction: a quota fail whose whole output
# matched the filter still counts as productive once it outlasted the
# floor, which PI_CONTINUE_MIN_PROGRESS_SECONDS pins low enough to test
printf 'slowquota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 FAKE_SLOW=1.2 PI_CONTINUE_MIN_PROGRESS_SECONDS=1)
pc run -n 2 grind it out >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a slow quota fail at or over the floor counts as productive" \
	|| bad "a slow quota fail at or over the floor counts as productive"
assert_eq "the slow fail ran once and the run resumed past it" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the at-floor slow fail spent a productive cycle" "$log" \
	"productive quota hit 1 of budget 2; parking 0.5s"
assert_contains "the following clean turn spent the last cycle" "$log" \
	"session 2: clean turn 2 of budget 2; budget spent, quitting"

fresh fallback_under
# under the floor the same fail is no-progress: the engine re-parks
# without spending budget and the clean turns that follow spend it
printf 'slowquota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 FAKE_SLOW=1.2 PI_CONTINUE_MIN_PROGRESS_SECONDS=5 PI_CONTINUE_NO_PROGRESS_LIMIT=3)
pc run -n 2 slow start >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a slow quota fail under the floor is no progress" \
	|| bad "a slow quota fail under the floor is no progress"
assert_eq "the sub-floor fail re-parked and the clean turns followed without parking" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the sub-floor fail logged a no-progress re-park" "$log" \
	"no-progress quota hit 1 of 3 consecutive; no budget consumed"
assert_not_contains "no productive quota cycle was recorded" "$log" "productive quota hit"

echo "== truncation stops the ride as a non-quota failure =="
fresh truncation
# pi exits 1 with the truncation string when a session hits the output
# token limit; no quota term matches, so the ride must stop after one
# invocation with the partial output retained
printf 'truncation\n' >"$FAKE_STATE/plan"
pc run partial output ride >/dev/null 2>&1
wait_for 10 grep -q "non-quota failure rc=1" "$STATE/engine.log" \
	&& ok "a truncated session stops the ride as a non-quota failure" \
	|| bad "a truncated session stops the ride as a non-quota failure"
log="$(cat "$STATE/engine.log")"
assert_contains "the truncation stop names the child's rc" "$log" \
	"session 1: non-quota failure rc=1; not retrying"
assert_not_contains "truncation never starts a no-progress streak" "$log" "no-progress quota hit"
assert_not_contains "truncation never counts a productive cycle" "$log" "productive quota hit"
assert_eq "the truncated session is not retried" "1" "$(fake_calls)"
assert_contains "the partial stdout is retained" "$(cat "$STATE/last.1.out")" \
	"partial answer text, cut off mid-sentence"
assert_contains "the truncation stderr string is retained in the same file" \
	"$(cat "$STATE/last.1.out")" \
	"Response was truncated: the model reached its output token limit."

echo "== park math =="
park_default="$(sed -n 's/^PARK_SECONDS=\([0-9]\+\).*/\1/p' "$PC")"
limit_default="$(sed -n 's/^NO_PROGRESS_LIMIT="${PI_CONTINUE_NO_PROGRESS_LIMIT:-\([0-9]\+\)}"$/\1/p' "$PC")"
min_progress_default="$(sed -n 's/^MIN_PROGRESS_SECONDS="${PI_CONTINUE_MIN_PROGRESS_SECONDS:-\([0-9]\+\)}"$/\1/p' "$PC")"
assert_eq "PARK_SECONDS defaults to 600" "600" "$park_default"
assert_eq "NO_PROGRESS_LIMIT defaults to 90" "90" "$limit_default"
assert_eq "MIN_PROGRESS_SECONDS defaults to 20" "20" "$min_progress_default"
epoch_fn="$(awk '/^epoch_of\(\)/{f=1} f{print} f&&/^}/{exit}' "$PC")"
park_fn="$(awk '/^park_seconds\(\)/{f=1} f{print} f&&/^}/{exit}' "$PC")"
zsh_park() {
	env "$@" zsh -c "PARK_SECONDS=$park_default
$epoch_fn
$park_fn
park_seconds"
}
assert_eq "PI_CONTINUE_WAIT_SECONDS pins the park length" "7" "$(zsh_park PI_CONTINUE_WAIT_SECONDS=7)"
assert_eq "no override parks the observed default" "$park_default" \
	"$(zsh_park -u PI_CONTINUE_WAIT_SECONDS -u PI_CONTINUE_WAIT_UNTIL)"
assert_eq "a past PI_CONTINUE_WAIT_UNTIL floors to a minute" "60" \
	"$(zsh_park PI_CONTINUE_WAIT_UNTIL=yesterday)"
future_park="$(zsh_park PI_CONTINUE_WAIT_UNTIL='+90 seconds')"
if [[ "$future_park" =~ ^[0-9]+$ ]] && (( future_park >= 85 && future_park <= 90 )); then
	ok "a future PI_CONTINUE_WAIT_UNTIL parks exactly the remaining seconds ($future_park)"
else
	bad "a future PI_CONTINUE_WAIT_UNTIL parks exactly the remaining seconds (got [$future_park])"
fi
if zsh_park PI_CONTINUE_WAIT_UNTIL='not a time' >/dev/null 2>&1; then
	bad "an unparseable PI_CONTINUE_WAIT_UNTIL fails"
else
	ok "an unparseable PI_CONTINUE_WAIT_UNTIL fails"
fi

echo "== session-start stamp and warning classification =="
stamp_lib="$ROOT/stamp-lib.zsh"
{
	printf 'TAIL_LINES=%s\n' "$(sed -n 's/^TAIL_LINES=\([0-9]\+\)$/\1/p' "$PC")"
	printf "QUOTA_REGEX='%s'\n" "$(sed -n "s/^QUOTA_REGEX='\(.*\)'$/\1/p" "$PC")"
	printf "SESSION_START_REGEX='%s'\n" "$(sed -n "s/^SESSION_START_REGEX='\(.*\)'$/\1/p" "$PC")"
	printf "SESSION_WARNING_REGEX='%s'\n" "$(sed -n "s/^SESSION_WARNING_REGEX='\(.*\)'$/\1/p" "$PC")"
	printf 'ANSI_ESC=%s\n' "$(sed -n 's/^ANSI_ESC=\(.*\)$/\1/p' "$PC")"
	printf "COMPLETE_MARKER='%s'\n" "$complete_marker"
	printf 'MIN_PROGRESS_SECONDS=%s\n' "$min_progress_default"
	for fn in looks_like_quota made_progress session_completed; do
		awk -v fn="$fn" '$0 ~ "^" fn "\\(\\)" {f=1} f{print} f && /^}/{exit}' "$PC"
	done
} >"$stamp_lib"
stamp_probe() { # file elapsed; prints quota/progress/complete flags
	STAMP_PROBE_FILE="$1" STAMP_PROBE_ELAPSED="$2" STAMP_LIB="$stamp_lib" zsh -c '
. "$STAMP_LIB"
if looks_like_quota "$STAMP_PROBE_FILE"; then q=1; else q=0; fi
if made_progress "$STAMP_PROBE_FILE" "$STAMP_PROBE_ELAPSED"; then p=1; else p=0; fi
if session_completed "$STAMP_PROBE_FILE"; then c=1; else c=0; fi
printf "quota:%s progress:%s complete:%s" "$q" "$p" "$c"'
}
stamp_dir="$ROOT/stamp"
mkdir -p "$stamp_dir"
printf 'pi-continue: invoking pi (session 429, 2026-01-01T00:00:00+00:00)\n' \
	>"$stamp_dir/only"
assert_eq "a lone session-429 stamp is neither quota nor progress" \
	"quota:0 progress:0 complete:0" "$(stamp_probe "$stamp_dir/only" 0)"
printf 'pi-continue: invoking pi (session 7, 2026-01-01T00:00:00+00:00)\nError 429: rate limit exceeded\n' \
	>"$stamp_dir/quota"
assert_eq "the stamp never masks a real quota signal" \
	"quota:1 progress:0 complete:0" "$(stamp_probe "$stamp_dir/quota" 0)"
printf 'pi-continue: invoking pi (session 7, 2026-01-01T00:00:00+00:00)\nworked through the todo list\n' \
	>"$stamp_dir/plain"
assert_eq "a plain text line past the stamp is progress" \
	"quota:0 progress:1 complete:0" "$(stamp_probe "$stamp_dir/plain" 0)"
printf 'pi-continue: invoking pi (session 7, 2026-01-01T00:00:00+00:00)\nwrapped up the remaining work\n%s\n' \
	"$complete_marker" >"$stamp_dir/marker"
assert_eq "the stamp never breaks marker detection" \
	"quota:0 progress:1 complete:1" "$(stamp_probe "$stamp_dir/marker" 0)"
printf '%s\n' "Warning: No project session found with id pi-continue-20261022T010402-5321; creating a new session with that id." \
	>"$stamp_dir/warn_plain"
assert_eq "the first-use session warning alone is neither quota nor progress" \
	"quota:0 progress:0 complete:0" "$(stamp_probe "$stamp_dir/warn_plain" 0)"
printf '%s\n' "Warning: No project session found with id pi-continue-20261022T010402-429; creating a new session with that id." \
	>"$stamp_dir/warn_429"
assert_eq "a 429 inside the warning's session id is neither quota nor progress" \
	"quota:0 progress:0 complete:0" "$(stamp_probe "$stamp_dir/warn_429" 0)"
# The r2-documented residual edge: looks_like_quota does not ANSI-strip
# before its exclusion, so a colored warning with a non-digit-bounded 429
# in the id reads as quota there, while made_progress strips first and
# stays immune. This pins the documented behavior; a future ANSI strip in
# looks_like_quota flips it deliberately.
printf '\e[31mWarning: No project session found with id pi-continue-20261022T010402-429; creating a new session with that id.\e[0m\n' \
	>"$stamp_dir/warn_color"
assert_eq "a colored 429-id warning reads as quota pre-strip (documented edge), never as progress" \
	"quota:1 progress:0 complete:0" "$(stamp_probe "$stamp_dir/warn_color" 0)"
printf '\e[31mWarning: No project session found with id pi-continue-20261022T010402-429; creating a new session with that id.\e[0m\nError 429: rate limit exceeded\n' \
	>"$stamp_dir/warn_color_slow"
assert_eq "the colored warning never blocks the elapsed-floor productive signal in made_progress" \
	"quota:1 progress:1 complete:0" "$(stamp_probe "$stamp_dir/warn_color_slow" "$min_progress_default")"

echo "== failed-run counter =="
fresh failedcount
# two no-progress attempts, a productive cycle, then one more
# no-progress, then a clean finish: the persisted count mirrors only the
# consecutive no-progress streak, so the productive session zeroes it
# mid-ride and the next attempt starts the streak over at one
printf 'quota\nquota\nproductive\nquota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=5)
pc run -n 2 count the failures >/dev/null 2>&1
PC_ENV=()
wait_for 20 engine_idle && ok "a mixed ride with no-progress attempts finishes on the budget" \
	|| bad "a mixed ride with no-progress attempts finishes on the budget"
log="$(cat "$STATE/engine.log")"
assert_contains "the post-reset attempt starts the streak over at one of the limit" "$log" \
	"session 4: no-progress quota hit 1 of 5 consecutive"
assert_not_contains "no cumulative failed total rides anywhere in the log" "$log" "(failed total"
assert_eq "the persisted streak reads zero after the clean finish" "0" \
	"$(cat "$STATE/failed.count")"
st="$(pc status)"
assert_contains "idle status still reports the reset failed count" "$st" "failed runs: 0"

fresh failedstatus
# parked mid-ride behind no-progress attempts: status must show the
# live streak while the engine still runs
printf 'quota\nquota\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=3 PI_CONTINUE_NO_PROGRESS_LIMIT=5)
pc run -n 1 stall and watch >/dev/null 2>&1
PC_ENV=()
wait_for 15 grep -q "no-progress quota hit 2" "$STATE/engine.log" \
	&& ok "the ride parks behind two no-progress attempts" \
	|| bad "the ride parks behind two no-progress attempts"
st="$(pc status)"
assert_contains "status names the running engine" "$st" "running (pid"
assert_contains "running status reports the live failed streak" "$st" "failed runs: 2"
assert_eq "the persisted count reads two mid-ride" "2" "$(cat "$STATE/failed.count")"
pc stop >/dev/null 2>&1
wait_for 5 engine_idle && ok "the stalled ride stops on request" \
	|| bad "the stalled ride stops on request"

fresh failedrestart
# a fresh run zeroes the stale count from an earlier killed ride
printf 'ok\n' >"$FAKE_STATE/plan"
printf '%s\n' 7 >"$STATE/failed.count"
pc run -n 1 reopen cleanly >/dev/null 2>&1
wait_for 10 engine_idle && ok "the reopening run completes" \
	|| bad "the reopening run completes"
assert_eq "the fresh start zeroed the stale failed count" "0" \
	"$(cat "$STATE/failed.count")"

echo "== per-session retention =="
fresh retain
printf 'productive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=2)
pc run -n 2 keep going >/dev/null 2>&1
PC_ENV=()
# waiting on the fake's stderr line proves the merged 2>&1 stream, not
# just stdout, lands live in last.out through the multios tee
wait_for 10 grep -q "Error 429: rate limit exceeded" "$STATE/last.out" \
	&& ok "live last.out fills with merged stdout and stderr" \
	|| bad "live last.out fills with merged stdout and stderr"
assert_not_contains "while parked, the live file still shows the finished session" \
	"$(cat "$STATE/last.out")" "fake session 2"
wait_for 15 engine_idle && ok "parked run resumes and finishes" \
	|| bad "parked run resumes and finishes"
for n in 1 2; do
	[[ -f "$STATE/last.$n.out" ]] && ok "session $n output retained at last.$n.out" \
		|| bad "session $n output retained at last.$n.out"
done
assert_not_contains "retained session 1 holds no session 2 output" \
	"$(cat "$STATE/last.1.out")" "fake session 2"
assert_not_contains "retained session 2 holds no session 1 output" \
	"$(cat "$STATE/last.2.out")" "fake session 1"
assert_contains "retained session 2 is complete" "$(cat "$STATE/last.2.out")" "fake session 2 done"
assert_eq "live last.out ends as the final session alone" "$(cat "$STATE/last.2.out")" \
	"$(cat "$STATE/last.out")"
assert_contains "retained session 1 opens with its timestamped start stamp" \
	"$(head -n 1 "$STATE/last.1.out")" "pi-continue: invoking pi (session 1, "
stamp_line="$(head -n 1 "$STATE/last.2.out")"
assert_contains "retained session 2 opens with its own session stamp" \
	"$stamp_line" "pi-continue: invoking pi (session 2, "
if [[ "$stamp_line" =~ ^pi-continue:\ invoking\ pi\ \(session\ 2,\ [0-9]{4}-[0-9]{2}-[0-9]{2}T ]]; then
	ok "the session stamp carries an ISO-8601 timestamp"
else
	bad "the session stamp carries an ISO-8601 timestamp (got [$stamp_line])"
fi
st="$(pc status)"
assert_contains "status lists the retained outputs" "$st" \
	"retained session output: last.1.out last.2.out"
clean_out="$(pc clean)"
assert_contains "clean reports the wiped state" "$clean_out" "cleaned"
[[ ! -d "$STATE" ]] && ok "clean removes the retained set with the state dir" \
	|| bad "clean removes the retained set with the state dir"

fresh prune
: >"$STATE/last.2.out"
pc run -n 1 fresh start >/dev/null 2>&1
wait_for 10 engine_idle && ok "prune-probe run completes" || bad "prune-probe run completes"
st="$(pc status)"
assert_contains "status presents the new run's session" "$st" "retained session output: last.1.out"
assert_not_contains "a stale longer run's sessions are pruned at start" "$st" "last.2.out"
[[ ! -f "$STATE/last.2.out" ]] && ok "the stale last.2.out is gone from the state dir" \
	|| bad "the stale last.2.out is gone from the state dir"

echo "== session identity: attach-only resolution and pin =="
fresh lockstep
# one session id per ride: resolved once at engine start (the seeded
# fixture's newest file), pinned in session.id, and attached by every
# invocation of the ride via --session, the only never-create primitive;
# the flagless ride's first invocation is exactly -p --session <id> --
# <prompt>
printf 'productive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 lockstep ride >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "the attach-only ride finishes" || bad "the attach-only ride finishes"
ride="$(ride_id)"
assert_eq "the ride resolved the seeded fixture's session id" "seed-lockstep" "$ride"
assert_eq "every invocation of the ride attached one session id" "$ride" \
	"$(awk -F'\t' '{for (i = 1; i <= NF; i++) if ($i == "--session") { print $(i+1); break }}' "$FAKE_STATE/args" | sort -u)"
assert_invocation "the first invocation is exactly -p --session <id> -- <prompt>" 1 \
	-p --session "$ride" -- "$(with_marker "lockstep ride")"
st="$(pc status)"
assert_contains "status shows the ride's session id" "$st" "pi-continue: session id: $ride"

echo "== auto-resolution: newest mtime in the cwd group dir =="
fresh resolve_newest
# two extra fixture sessions with distinct mtimes: the newest mtime wins
# even though the seeded file is the lexicographically largest filename
# (its 20260101... prefix sorts after the ISO-dash names), so an
# engine ranking by filename instead of mtime would pin the seed and
# fail here
printf 'ok\n' >"$FAKE_STATE/plan"
touch -d '2026-03-01 12:00:00' "$GROUP_DIR/2026-01-01T00-00-00.000Z_older-id.jsonl"
touch -d '2026-03-02 12:00:00' "$GROUP_DIR/2026-01-02T00-00-00.000Z_newest-id.jsonl"
pc run -n 1 resolve the newest >/dev/null 2>&1
wait_for 10 engine_idle && ok "the resolution ride completes" || bad "the resolution ride completes"
assert_eq "auto-resolution pins the newest-mtime session id" "newest-id" "$(ride_id)"
assert_invocation "the resolved id attaches via --session" 1 \
	-p --session newest-id -- "$(with_marker "resolve the newest")"

fresh resolve_home_default
# the default root (~/.pi/agent/sessions) resolves the same way when
# PI_CODING_AGENT_SESSION_DIR is unset; HOME is redirected so the suite
# still never touches the real one
printf 'ok\n' >"$FAKE_STATE/plan"
fakehome="$ROOT/resolve_home_default/home"
home_grp="$fakehome/.pi/agent/sessions/--$(grp_name)--"
mkdir -p "$home_grp"
touch -d '2026-04-01 00:00:00' "$home_grp/2026-04-01T00-00-00.000Z_home-resolved.jsonl"
env -u PI_CODING_AGENT_SESSION_DIR PI_CONTINUE_BIN="$FAKE" PI_CONTINUE_STATE_DIR="$STATE" \
	HOME="$fakehome" "$PC" run -n 1 home default >/dev/null 2>&1
wait_for 10 engine_idle && ok "the default-root ride completes" || bad "the default-root ride completes"
assert_eq "the unset env falls back to HOME/.pi/agent/sessions" "home-resolved" "$(ride_id)"

fresh resolve_tie
# a mtime tie is unresolvable: refuse rc 2 before detaching, pi never
# invoked; the tie pair outdates the seed, so the max is genuinely tied
printf 'ok\n' >"$FAKE_STATE/plan"
touch -d '2026-03-01 12:00:00' "$GROUP_DIR/2026-03-01T00-00-00.000Z_tie-a.jsonl"
touch -d '2026-03-01 12:00:00' "$GROUP_DIR/2026-03-01T00-00-00.000Z_tie-b.jsonl"
refuse_rc 2 "a mtime tie refuses the launch" run fix it
assert_eq "the tie refusal spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the tie refusal armed no pid file" \
	|| bad "the tie refusal armed no pid file"

fresh resolve_empty
# no *.jsonl in the group dir: unresolvable, same refusal
printf 'ok\n' >"$FAKE_STATE/plan"
rm -f "$GROUP_DIR"/*.jsonl
refuse_rc 2 "an empty group dir refuses the launch" run fix it
err="$(pc run fix it 2>&1 >/dev/null || true)"
assert_contains "the refusal names the never-create invariant" "$err" "never creates sessions"
assert_contains "the refusal names the explicit pin" "$err" "--session <id|path>"
assert_eq "the empty-dir refusal spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the empty-dir refusal armed no pid file" \
	|| bad "the empty-dir refusal armed no pid file"

fresh resolve_missing
# no group dir at all (root exists but no group for this cwd), and a
# wholly missing root: both unresolvable
printf 'ok\n' >"$FAKE_STATE/plan"
rm -rf "$GROUP_DIR"
refuse_rc 2 "a missing group dir refuses the launch" run fix it
SESSIONS_OVERRIDE="$ROOT/resolve_missing/no-such-root"
refuse_rc 2 "a missing session root refuses the launch" run fix it
assert_eq "the missing-dir refusals spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the missing-dir refusals armed no pid file" \
	|| bad "the missing-dir refusals armed no pid file"
SESSIONS_OVERRIDE=''
refuse_rc 2 "in refuses the same way with no session to attach to" in 0 fix it
assert_eq "the one-shot refusal spawned no invocation" "" "$(cat "$FAKE_STATE/args")"

fresh resolve_symlink
# the physical-cwd probe: pi encodes process.cwd(), which is always
# physical, so a launch through a symlinked directory must resolve
# through the link to the real group dir; a logical-$PWD encoding names
# a group dir pi never writes and would refuse despite live sessions
printf 'ok\n' >"$FAKE_STATE/plan"
real_dir="$ROOT/resolve_symlink/real"
link_dir="$ROOT/resolve_symlink/link"
mkdir -p "$real_dir"
ln -s "$real_dir" "$link_dir"
sym_grp="$SESSIONS/--$(grp_name_for "$real_dir")--"
mkdir -p "$sym_grp"
touch -d '2026-05-01 00:00:00' "$sym_grp/2026-05-01T00-00-00.000Z_symlink-resolved.jsonl"
(cd "$link_dir" && pc run -n 1 symlink ride) >/dev/null 2>&1
wait_for 10 engine_idle && ok "the symlinked-cwd ride completes" \
	|| bad "the symlinked-cwd ride completes"
assert_eq "a symlinked launch cwd resolves through to the physical group dir" \
	"symlink-resolved" "$(ride_id)"

echo "== the --session pin: declared at split, canonical on the wire =="
fresh session_pin
# the caller's two-token --session is already canonical: the pin
# outranks the seeded fixture, so a matching session.id proves the pin,
# not a re-resolution
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --session my-pin-123 fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the pinned ride completes" || bad "the pinned ride completes"
assert_invocation "a two-token pin rides as given" 1 \
	-p --session my-pin-123 -- "$(with_marker fix)"
assert_eq "the pin persists in session.id" "my-pin-123" "$(ride_id)"
st="$(pc status)"
assert_contains "status shows the pinned id" "$st" "pi-continue: session id: my-pin-123"

fresh session_pin_equals
# the =-form is accepted at split time and canonicalized to the two-token
# wire form: pi's parser has no =-form for --session, so forwarding the
# token verbatim would land in pi's unknown flags and hard-error the
# invocation without ever attaching (the live-pi probe below pins that);
# canonicalization is what makes an =-form pin attach instead of die
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --session=pin-via-equals fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the equals-form pin ride completes" || bad "the equals-form pin ride completes"
assert_invocation "an equals-form pin canonicalizes to the two-token wire form" 1 \
	-p --session pin-via-equals -- "$(with_marker fix)"
assert_eq "the equals-form pin persists in session.id" "pin-via-equals" "$(ride_id)"

fresh session_pin_ordering
# the pin is re-emitted immediately after -p, ahead of the caller's
# flags: pi consumes a value flag's next token unconditionally
# (dash-leading or not), so only front placement survives a caller's
# bare value flag like --system-prompt; the bare flag rides mid-stream
# here, since a trailing unpaired one refuses (see
# refuse_trailing_valueflag below) and where the mispaired value lands
# is pi's parser's business, not this composition pin's
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --system-prompt --model m --session pinned-after-bare fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the bare-value-flag ride completes" || bad "the bare-value-flag ride completes"
assert_invocation "the pin rides first, ahead of a caller's bare value flag" 1 \
	-p --session pinned-after-bare --system-prompt --model m -- "$(with_marker fix)"
assert_eq "the split-time pin persists in session.id" "pinned-after-bare" "$(ride_id)"

fresh session_pin_duplicate
# two --session flags: the last one wins (parity with pi's own parser,
# which consumes both), neither rides the wire as the caller typed it,
# and the winning pin is re-emitted exactly once in the canonical
# two-token form
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --session pin-a --session pin-b fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the duplicate-pin ride completes" \
	|| bad "the duplicate-pin ride completes"
assert_invocation "the last --session wins and rides exactly once as two tokens" 1 \
	-p --session pin-b -- "$(with_marker fix)"
assert_not_contains "the discarded first pin never reaches the wire" \
	"$(cat "$FAKE_STATE/args")" "pin-a"
assert_eq "the winning pin persists in session.id" "pin-b" "$(ride_id)"

echo "== --session value validation: malformed pins refuse before detaching =="
fresh session_pin_malformed
# a valueless --session, a dash-leading one, or an empty one misses
# pi's parser (garbage pin, detached hard error on real pi), in both
# the bare and the =-form, so every malformed shape refuses rc 2 here,
# before detaching
refuse_rc 2 "a valueless trailing --session refuses" run --session
refuse_rc 2 "a dash-leading --session value refuses" run --session --model zhipu/glm fix it
refuse_rc 2 "a declared flag as the --session value refuses" run --session -n 3 fix it
refuse_rc 2 "an empty equals-form --session refuses" run --session= fix it
refuse_rc 2 "an equals-form dash-leading --session value refuses" run --session=-x fix it
refuse_rc 2 "an equals-form bare-double-dash --session value refuses" run --session=-- fix it
err="$(pc run --session 2>&1 >/dev/null || true)"
assert_contains "the valueless refusal says --session needs a value" "$err" "--session needs a value"
err="$(pc run --session --model zhipu/glm fix it 2>&1 >/dev/null || true)"
assert_contains "the dash-leading refusal says --session needs a value" "$err" "--session needs a value"
err="$(pc run --session=-x fix it 2>&1 >/dev/null || true)"
assert_contains "the equals-form dash-leading refusal says --session needs a value" "$err" "--session needs a value"
assert_eq "the malformed-pin refusals spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the malformed-pin refusals armed no pid file" \
	|| bad "the malformed-pin refusals armed no pid file"

echo "== --session-dir: refused without an explicit pin, passthrough with one =="
fresh session_dir_unpinned
# pi gives --session-dir top precedence over the root auto-resolution
# reads, so an auto-resolved id would not exist in that root and the
# ride would die detached; refuse pre-detach instead
refuse_rc 2 "a --session-dir without a pin refuses" run --session-dir /tmp/pc-sd fix it
refuse_rc 2 "an equals-form --session-dir without a pin refuses" run --session-dir=/tmp/pc-sd fix it
refuse_rc 2 "a --session-dir before the prompt without a pin refuses" run --session-dir /tmp/pc-sd
err="$(pc run --session-dir /tmp/pc-sd fix it 2>&1 >/dev/null || true)"
assert_contains "the refusal names the root mismatch" "$err" "auto-resolution reads PI_CODING_AGENT_SESSION_DIR"
assert_contains "the refusal points at the explicit pin" "$err" "--session <id|path>"
assert_eq "the session-dir refusals spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the session-dir refusals armed no pid file" \
	|| bad "the session-dir refusals armed no pid file"

fresh session_dir_pinned
# with an explicit pin the root is the caller's decision: the two-token
# --session-dir <path> spelling passes through verbatim, tested in the
# pin-then-dir order; the =-form canonicalizes to that same two-token
# passthrough, covered by session_dir_pinned_equals below
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --session pinned-dir --session-dir "$ROOT/session_dir_pinned/sdroot" fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the pinned session-dir ride completes" \
	|| bad "the pinned session-dir ride completes"
assert_invocation "a pinned --session-dir forwards verbatim" 1 \
	-p --session pinned-dir --session-dir "$ROOT/session_dir_pinned/sdroot" -- "$(with_marker fix)"

fresh session_dir_pinned_reversed
# the reversed caller order (dir first, pin second) must split the same:
# the dir pairs its value before the pin is seen, the pin still re-emits
# first on the wire, and the pin-presence rule passes either order
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --session-dir "$ROOT/session_dir_pinned_reversed/sdroot" --session dir-then-pin fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the reversed-order pinned session-dir ride completes" \
	|| bad "the reversed-order pinned session-dir ride completes"
assert_invocation "a reversed-order pinned --session-dir forwards verbatim" 1 \
	-p --session dir-then-pin --session-dir "$ROOT/session_dir_pinned_reversed/sdroot" -- "$(with_marker fix)"

fresh session_dir_pinned_equals
# the =-form canonicalizes to the sanctioned two-token spelling even
# with a pin: pi's parser has no =-form for --session-dir, so the split
# rewrites it to the only shape pi accepts; the no-pin refusal still
# fires on the canonicalized bare form (session_dir_unpinned above)
printf 'ok\n' >"$FAKE_STATE/plan"
pc run -n 1 --session-dir="$ROOT/session_dir_pinned_equals/sdroot" --session pinned-eq fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "the equals-form pinned session-dir ride completes" \
	|| bad "the equals-form pinned session-dir ride completes"
assert_invocation "an equals-form --session-dir canonicalizes to the two-token passthrough" 1 \
	-p --session pinned-eq --session-dir "$ROOT/session_dir_pinned_equals/sdroot" -- "$(with_marker fix)"

fresh refuse_valueflag_dashdash
# pi consumes a value flag's next token unconditionally, so a bare `--`
# in a table flag's value seat would be eaten as the value (the root or
# the model becomes literally `--`) and the invocation corrupts
# silently; refuse rc 2 pre-detach with the needs-a-value message
# instead
refuse_rc 2 "a pinned --session-dir before bare -- refuses" \
	run --session pinned-dd --session-dir -- fix
refuse_rc 2 "a table flag before bare -- refuses" run --model -- fix it
refuse_rc 2 "a table flag before bare -- at the end refuses" run --model --
err="$(pc run --model -- fix it 2>&1 >/dev/null || true)"
assert_contains "the bare-double-dash refusal says --model needs a value" "$err" \
	"--model needs a value"
err="$(pc run --session pinned-dd --session-dir -- fix 2>&1 >/dev/null || true)"
assert_contains "the pinned session-dir bare-double-dash refusal names the flag" "$err" \
	"--session-dir needs a value"
assert_eq "the bare-double-dash refusals spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the bare-double-dash refusals armed no pid file" \
	|| bad "the bare-double-dash refusals armed no pid file"
refuse_rc 2 "an equals-form table flag with a bare -- value refuses" \
	run --model=-- fix it
refuse_rc 2 "an equals-form --session-dir with a bare -- value refuses" \
	run --session pinned-dd --session-dir=-- fix it
err="$(pc run --model=-- fix it 2>&1 >/dev/null || true)"
assert_contains "the equals-form bare-double-dash refusal names the flag" "$err" \
	"--model needs a value"
assert_eq "the equals-form bare-double-dash refusals spawned no invocation" "" \
	"$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the equals-form bare-double-dash refusals armed no pid file" \
	|| bad "the equals-form bare-double-dash refusals armed no pid file"

fresh refuse_trailing_valueflag
# a table flag left unpaired as the last forwarded token pairs with
# nothing: the supervisor's own -- separator lands directly in its
# value seat, pi consumes the separator as the value, and the prompt
# rides as a plain message; refuse before detaching (the mid-stream
# flag-flag mispair stays the documented passthrough trap, only the
# trailing shape is provably corrupt)
printf 'fail\n' >"$FAKE_STATE/plan"
refuse_rc 2 "a trailing unpaired table flag refuses" \
	run --system-prompt --session pin fix it
refuse_rc 2 "a trailing unpaired table flag after a paired flag refuses" \
	run --provider openai --system-prompt --session pin fix it
err="$(pc run --system-prompt --session pin fix it 2>&1 >/dev/null || true)"
assert_contains "the trailing-value-flag refusal names the flag" "$err" \
	"--system-prompt needs a value"
assert_eq "the trailing-value-flag refusals spawned no invocation" "" \
	"$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the trailing-value-flag refusals armed no pid file" \
	|| bad "the trailing-value-flag refusals armed no pid file"

echo "== cross-project pin: pi's abort classifies as a fatal non-quota stop =="
fresh crossproject
# pi finds the pinned id only in another project: notice and fork
# prompt on stderr (takeOverStdout), EOF on the engine's stdin, exit 0
# with no Aborted. line, which prints only when stdin answers: a ride
# that did nothing; reporting it as a clean completion would lie
printf 'crossproject\n' >"$FAKE_STATE/plan"
pc run cross project ride >/dev/null 2>&1
wait_for 10 grep -q "different project" "$STATE/engine.log" \
	&& ok "the cross-project abort stops the ride" \
	|| bad "the cross-project abort stops the ride"
log="$(cat "$STATE/engine.log")"
assert_contains "the stop names the cross-project pin" "$log" \
	"pinned session found in a different project; pi aborted (rc=0) without running; not retrying"
assert_not_contains "the abort never reports a clean completion" "$log" "completed cleanly"
assert_not_contains "the abort never starts a no-progress streak" "$log" "no-progress quota hit"
assert_not_contains "the abort never counts a productive cycle" "$log" "productive quota hit"
assert_eq "the aborted ride is not retried" "1" "$(fake_calls)"
assert_contains "the abort output is retained" "$(cat "$STATE/last.1.out")" \
	"Session found in different project"
assert_contains "the fork prompt is retained alongside the notice" \
	"$(cat "$STATE/last.1.out")" "Fork this session into current directory?"

fresh crossproject_once
printf 'crossproject\n' >"$FAKE_STATE/plan"
pc in 0 cross project once >/dev/null 2>&1
wait_for 10 grep -q "different project" "$STATE/engine.log" \
	&& ok "a one-shot cross-project abort reports the truth" \
	|| bad "a one-shot cross-project abort reports the truth"
assert_not_contains "the one-shot abort never reports a clean completion" \
	"$(cat "$STATE/engine.log")" "completed cleanly"
assert_eq "the one-shot aborted ride is not retried" "1" "$(fake_calls)"

fresh crossproject_summary
# the stop's caller-facing summary must name the foreign project and
# the pinned id, parsed from pi's notice line, so the caller learns
# the remedy without opening the log; run through a directly detached
# engine (PI_CONTINUE_DETACHED) because the launcher's child prints
# its summary to the detached stdout, which no test can capture. The
# --session assertion rides the same scenario: a directly detached
# engine must pin the caller's --session from its own split, never a
# re-resolved id.
printf 'crossproject\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_DETACHED=1)
out="$(pc run --session foreign-pin cross project ride)"
summary_rc=$?
PC_ENV=()
assert_eq "the direct-detached cross-project stop exits nonzero" "1" "$summary_rc"
assert_contains "the terminal stop names the foreign project and the pinned id" "$out" \
	"pinned session is from a different project (project: /elsewhere/project, session: foreign-pin)"
assert_eq "a directly detached engine pins the caller's --session, not a re-resolved id" \
	"foreign-pin" "$(ride_id)"

fresh crossproject_summary_once
# the one-shot's caller-facing summary mirrors the ride's, parsed by the
# same cross_project_summary from the same notice line: run through a
# directly detached engine because the launcher's child prints its
# summary to the detached stdout, which no test can capture
printf 'crossproject\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_DETACHED=1)
out="$(pc in 0 --session foreign-once-pin cross project once)"
summary_rc=$?
PC_ENV=()
assert_eq "the direct-detached one-shot cross-project stop exits nonzero" "1" "$summary_rc"
assert_contains "the one-shot stop names the foreign project and the pinned id" "$out" \
	"pinned session is from a different project (project: /elsewhere/project, session: foreign-once-pin)"
assert_eq "a directly detached one-shot pins the caller's --session, not a re-resolved id" \
	"foreign-once-pin" "$(ride_id)"

fresh crossproject_notice_quote
# model output legitimately quoting pi's notice line (plausible when a
# session works on pi-continue itself) must never stop the ride: the
# classifier requires the notice AND the fork prompt, so a notice-only
# output falls through to normal quota classification and the ride
# goes on
printf 'notice_quote\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 2 quoted notice ride >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a quoted notice never stops the ride" \
	|| bad "a quoted notice never stops the ride"
log="$(cat "$STATE/engine.log")"
assert_not_contains "a notice-only output never fires the cross-project stop" "$log" \
	"pinned session found in a different project"
assert_contains "the quoted-notice session classified as a normal quota hit" "$log" \
	"session 1: productive quota hit 1 of budget 2"
assert_contains "the ride continued past the quoted notice to the following clean turn's budget spend" "$log" \
	"session 2: clean turn 2 of budget 2; budget spent, quitting"
assert_eq "the ride reached both sessions" "2" "$(fake_calls)"

fresh crossproject_aborted_only
# a model output that merely ends in pi's Aborted. line, with no
# notice and no fork prompt, is equally never a cross-project stop:
# the ride reads it as a clean turn and the one-cycle budget ends it
printf 'aborted_only\n' >"$FAKE_STATE/plan"
pc run -n 1 aborted output ride >/dev/null 2>&1
wait_for 10 engine_idle && ok "a bare trailing Aborted. never stops the ride" \
	|| bad "a bare trailing Aborted. never stops the ride"
log="$(cat "$STATE/engine.log")"
assert_not_contains "an Aborted.-only output never fires the cross-project stop" "$log" \
	"pinned session found in a different project"
assert_contains "the Aborted.-only session counted a clean turn" "$log" \
	"session 1: clean turn 1 of budget 1; budget spent, quitting"
assert_eq "the ride ended after its single clean session" "1" "$(fake_calls)"

fresh session_pin_invalid
# an unknown pin is pi's never-create hard error: the supervisor
# surfaces it as a fatal non-quota stop with pi's message retained
printf 'nosuchsession\n' >"$FAKE_STATE/plan"
pc run --session deadpin fix >/dev/null 2>&1
wait_for 10 grep -q "non-quota failure rc=1" "$STATE/engine.log" \
	&& ok "an unknown pin stops as pi's non-quota hard error" \
	|| bad "an unknown pin stops as pi's non-quota hard error"
assert_eq "the unknown pin is never retried" "1" "$(fake_calls)"
assert_contains "pi's hard-error message is retained" "$(cat "$STATE/last.1.out")" \
	"No session found matching 'deadpin'"

echo "== never-create invariant across a full productive ride =="
fresh nevercreate
# three sessions across two quota windows: no recorded argv may carry a
# flag that creates a session (--session-id creates on an unknown id,
# -c/--continue silently create with no prior session in the cwd,
# -r/--resume and --no-session abandon the attach-only contract, --fork
# forks a new one), and every invocation must attach the same resolved id
printf 'productive\nproductive\nok\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5)
pc run -n 3 full ride >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "the full ride finishes" || bad "the full ride finishes"
assert_eq "all three sessions ran" "3" "$(fake_calls)"
for never in --session-id --continue --resume --no-session --fork; do
	assert_not_contains "no invocation ever passed $never" "$(cat "$FAKE_STATE/args")" "$never"
done
for never in -c -r; do
	if grep -Eq "$(printf '(^|\t)%s(\t|$)' "$never")" "$FAKE_STATE/args"; then
		bad "no invocation ever passed $never"
	else
		ok "no invocation ever passed $never"
	fi
done
assert_eq "every invocation attached the same resolved session id" "$(ride_id)" \
	"$(awk -F'\t' '{for (i = 1; i <= NF; i++) if ($i == "--session") { print $(i+1); break }}' "$FAKE_STATE/args" | sort -u)"
echo "== run --follow: consumed flag, Ctrl-C kills the follower only =="
fresh follow
printf 'slow\n' >"$FAKE_STATE/plan"
follow_out="$ROOT/follow/follow.out"
if ((${#reset_int[@]})); then
	"${reset_int[@]}" env PI_CONTINUE_BIN="$FAKE" PI_CONTINUE_STATE_DIR="$STATE" \
		PI_CODING_AGENT_SESSION_DIR="$SESSIONS" FAKE_SLOW=6 \
		"$PC" run --model zhipu/glm-5.3 --follow -n 2 ship it >"$follow_out" 2>&1 &
else
	env PI_CONTINUE_BIN="$FAKE" PI_CONTINUE_STATE_DIR="$STATE" \
		PI_CODING_AGENT_SESSION_DIR="$SESSIONS" FAKE_SLOW=6 \
		"$PC" run --model zhipu/glm-5.3 --follow -n 2 ship it >"$follow_out" 2>&1 &
fi
follower=$!
wait_for 10 grep -q "following live output" "$follow_out" \
	&& ok "launcher announces follow mode" || bad "launcher announces follow mode"
engine_pid="$(cat "$STATE/run.pid" 2>/dev/null)"
[[ "$engine_pid" =~ ^[0-9]+$ ]] && ok "engine armed its pid" || bad "engine armed its pid"
wait_for 10 grep -q "slow line one" "$follow_out" \
	&& ok "follower tails the live engine output" || bad "follower tails the live engine output"
assert_invocation "--follow and -n are consumed after a passthrough flag, never forwarded" 1 \
	-p --session "$(ride_id)" --model zhipu/glm-5.3 -- "$(with_marker "ship it")"
sess="$(ps -o sess= -p "$engine_pid" 2>/dev/null | tr -d '[:space:]')"
assert_eq "engine runs in its own session, out of terminal signal reach" "$engine_pid" "$sess"
if ((${#reset_int[@]})); then
	kill -INT "$follower"
	follower_sig="INT"
else
	kill -TERM "$follower"
	follower_sig="TERM"
	skip_test "true Ctrl-C delivery (no perl or python3 to restore SIGINT)"
fi
wait "$follower" 2>/dev/null
follower_rc=$?
if (( follower_rc != 0 )); then
	ok "$follower_sig to the follower kills the follower ($follower_sig exit)"
else
	bad "$follower_sig to the follower kills the follower (rc 0)"
fi
sleep 0.3
if kill -0 "$engine_pid" 2>/dev/null; then
	ok "engine keeps running after the follower died"
else
	bad "engine keeps running after the follower died"
fi
st="$(pc status | head -1)"
assert_contains "status still shows the run after follower death" "$st" "running (pid"
stop_out="$(pc stop)"
assert_contains "stop still cancels the engine" "$stop_out" "stopped (pid"
wait_for 5 proc_gone "$engine_pid" && ok "stopped engine process is gone" \
	|| bad "stopped engine process is gone"
follower=""

echo "== passthrough isolation =="
fresh pass_known
pc run -n 1 --provider openai --model gpt-4o-mini --tools 'read,edit' -e ./ext.js --thinking high \
	fix it now >/dev/null 2>&1
wait_for 10 engine_idle && ok "flag-heavy run completes" || bad "flag-heavy run completes"
assert_invocation "value flags pair with their tokens, long and short forms alike" 1 \
	-p --session "$(ride_id)" --provider openai --model gpt-4o-mini --tools read,edit \
	-e ./ext.js --thinking high -- "$(with_marker "fix it now")"

fresh pass_equals
pc run -n 1 --model=zhipu/glm fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "equals-form run completes" || bad "equals-form run completes"
assert_invocation "an equals-form table flag canonicalizes to the two-token wire form" 1 \
	-p --session "$(ride_id)" --model zhipu/glm -- "$(with_marker fix)"
assert_not_contains "no table flag ever rides the wire as an =-form" \
	"$(cat "$FAKE_STATE/args")" "--model="

fresh pass_equals_short
pc run -n 1 -e=./ext.js fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "equals-form short-flag run completes" \
	|| bad "equals-form short-flag run completes"
assert_invocation "an equals-form short flag canonicalizes to two tokens" 1 \
	-p --session "$(ride_id)" -e ./ext.js -- "$(with_marker fix)"

fresh pass_after
# a synchronous case must never carry --follow: the launcher execs into
# tail -F and would hang the suite, so bool-after-passthrough coverage
# lives in the backgrounded follower scenario above and this pins the
# trailing declared value flag instead, through the same dispatch arm
printf 'productive\nok\n' >"$FAKE_STATE/plan"
# timing invariant: the armed-pidfile window (park plus the two session
# durations) must reach into the launcher's poll grid (READY_POLLS x
# READY_POLL_INTERVAL in the script); a single instant-ok plan or a park
# under ~0.2s would reintroduce poll-grid misses and flake "failed to
# start" on slow machines
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=1)
pass_out="$(pc run --model zhipu/glm-5.3 -n 3 fix it 2>&1)"
PC_ENV=()
assert_contains "declared-after-passthrough launcher detaches cleanly" "$pass_out" "detached (pid"
wait_for 10 engine_idle && ok "declared-after-passthrough run completes" \
	|| bad "declared-after-passthrough run completes"
assert_invocation "a trailing declared value flag after a passthrough flag is consumed with its pair" 1 \
	-p --session "$(ride_id)" --model zhipu/glm-5.3 -- "$(with_marker "fix it")"

fresh pass_unknown
pc run -n 1 --bogus --nonsense=1 fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "unknown-flag run completes" || bad "unknown-flag run completes"
assert_invocation "unknown dash tokens pass through verbatim" 1 \
	-p --session "$(ride_id)" --bogus --nonsense=1 -- "$(with_marker fix)"

fresh pass_unknown_val
pc run -n 1 --flavor spicy fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "unknown bare-flag run completes" \
	|| bad "unknown bare-flag run completes"
assert_invocation "unknown bare flags do not steal the next token" 1 \
	-p --session "$(ride_id)" --flavor -- "$(with_marker "spicy fix")"

fresh pass_dashdash
pc run -n 1 -- --weird -n 2 >/dev/null 2>&1
wait_for 10 engine_idle && ok "dash-forced prompt run completes" \
	|| bad "dash-forced prompt run completes"
assert_invocation "bare -- forces everything after it to be prompt" 1 \
	-p --session "$(ride_id)" -- "$(with_marker "--weird -n 2")"

fresh pass_mode_hazard
# pins the parser-trap guard: a rejection-hazard token after a bare --
# rides as prompt text instead of tripping the preflight rejection
pc run -n 1 -- --mode json fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "dash-forced rejection-hazard prompt run completes" \
	|| bad "dash-forced rejection-hazard prompt run completes"
assert_invocation "a --mode json after bare -- rides as prompt text" 1 \
	-p --session "$(ride_id)" -- "$(with_marker "--mode json fix")"

fresh pass_prompt_first
pc run -n 1 fix --session ID >/dev/null 2>&1
wait_for 10 engine_idle && ok "prompt-first run completes" || bad "prompt-first run completes"
assert_invocation "flags after the first prompt word stay prompt" 1 \
	-p --session "$(ride_id)" -- "$(with_marker "fix --session ID")"

fresh pass_default
pc run >/dev/null 2>&1
wait_for 10 engine_idle && ok "default-prompt run completes" || bad "default-prompt run completes"
assert_invocation "no prompt falls back to the truthful default, sent without any marker protocol" 1 \
	-p --session "$(ride_id)" -- "$default_prompt"
assert_not_contains "the ride default never claims your quota is fresh" \
	"$(invocation_args 1)" "your quota is fresh"

fresh pass_mode_text
# --mode text is legal: the output shape the classifiers assume
pc run -n 1 --mode text fix it >/dev/null 2>&1
wait_for 10 engine_idle && ok "text-mode passthrough run completes" \
	|| bad "text-mode passthrough run completes"
assert_invocation "--mode text pairs with its value and forwards" 1 \
	-p --session "$(ride_id)" --mode text -- "$(with_marker "fix it")"

echo "== no model injection =="
fresh model_absent
pc run -n 1 pin me >/dev/null 2>&1
wait_for 10 engine_idle && ok "default run completes" || bad "default run completes"
assert_not_contains "no model flag is ever injected by the supervisor" \
	"$(invocation_args 1)" "--model"

fresh model_explicit
pc run -n 1 --model other/model pin me >/dev/null 2>&1
wait_for 10 engine_idle && ok "explicit-model run completes" || bad "explicit-model run completes"
assert_eq "an explicit --model passes through exactly once, never duplicated" \
	"$(printf '%s\n' --model other/model)" \
	"$(invocation_args 1 | grep -A1 '^--model$')"

fresh model_explicit_equals
pc run -n 1 --model=other/model pin me >/dev/null 2>&1
wait_for 10 engine_idle && ok "equals-form explicit-model run completes" \
	|| bad "equals-form explicit-model run completes"
assert_eq "an equals-form --model canonicalizes exactly once, never duplicated" \
	"$(printf '%s\n' --model other/model)" \
	"$(invocation_args 1 | grep -A1 '^--model$')"

echo "== refusals =="
fresh refuse_usage
refuse "run refuses a non-numeric budget" run -n abc fix it
refuse "run refuses a valueless trailing -n" run -n
refuse "run refuses a valueless trailing --model" run --model
err="$(pc run -n abc fix it 2>&1 >/dev/null || true)"
assert_contains "non-numeric budget refusal says why" "$err" "-n needs a number"
assert_eq "usage refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "usage refusals arm no pid file" \
	|| bad "usage refusals arm no pid file"

fresh refuse_adjacent_short
# an adjacent spelling of the declared short value flag (-n3, -n=3)
# misses the exact-match split and would forward verbatim, dying
# detached as a pi unknown option; refuse before detaching (pi spells
# session naming --name, -n, and on overlap the supervisor wins, so
# -n-prefixed tokens belong to the supervisor's namespace)
printf 'fail\n' >"$FAKE_STATE/plan"
refuse_rc 2 "an adjacent -n3 spelling refuses" run -n3 fix it
refuse_rc 2 "an adjacent -n=3 spelling refuses" run -n=3 fix it
err="$(pc run -n3 fix it 2>&1 >/dev/null || true)"
assert_contains "the adjacent-spelling refusal points at the separate value" "$err" \
	"takes its value as a separate argument"
assert_eq "the adjacent-spelling refusals spawned no invocation" "" \
	"$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the adjacent-spelling refusals armed no pid file" \
	|| bad "the adjacent-spelling refusals armed no pid file"

fresh refuse_empty_equals
# an =-form with an empty value would canonicalize to a flag holding an
# empty string, a value the caller cannot have meant pi to receive:
# refuse with the needs-a-value message instead of forwarding the
# misrepresentation
refuse_rc 2 "an empty equals-form table flag refuses" run --model= fix it
refuse_rc 2 "an empty equals-form short flag refuses" run -e= fix it
refuse_rc 2 "an empty equals-form --session-dir refuses" run --session-dir= fix it
err="$(pc run --model= fix it 2>&1 >/dev/null || true)"
assert_contains "the empty equals-form refusal names the bare flag" "$err" "--model needs a value"
assert_eq "the empty equals-form refusals spawned no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the empty equals-form refusals armed no pid file" \
	|| bad "the empty equals-form refusals armed no pid file"

fresh refuse_modes
# Pins the hazard's enforcement split: the preflight rejects --mode
# json/rpc outright, while after a bare `--` it stays prompt text (the
# pass_mode_hazard case above).
refuse_rc 2 "run rejects --mode json" run --mode json fix it
refuse_rc 2 "run rejects --mode=json" run --mode=json fix it
refuse_rc 2 "run rejects --mode rpc" run --mode rpc fix it
refuse_rc 2 "run rejects --mode=rpc" run --mode=rpc fix it
refuse_rc 2 "run rejects --mode mid-passthrough" run --provider openai --mode json fix it
refuse_rc 2 "run rejects a bare trailing --mode" run --mode
err="$(pc run --mode json fix it 2>&1 >/dev/null || true)"
assert_contains "mode refusal names the output-shape hazard" "$err" \
	"non-text modes change the output shape"
assert_eq "mode refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "mode refusals arm no pid file" \
	|| bad "mode refusals arm no pid file"

fresh refuse_session
refuse_rc 2 "run rejects --fork X" run --fork X fix it
refuse_rc 2 "run rejects --fork=X" run --fork=X fix it
refuse_rc 2 "run rejects --fork mid-passthrough" run --provider openai --fork X fix it
refuse_rc 2 "run rejects --session-id Y" run --session-id Y fix it
refuse_rc 2 "run rejects --session-id=Y" run --session-id=Y fix it
refuse_rc 2 "run rejects -c" run -c
refuse_rc 2 "run rejects --continue" run --continue fix it
refuse_rc 2 "run rejects --continue=1" run --continue=1 fix it
refuse_rc 2 "run rejects -r" run -r
refuse_rc 2 "run rejects --resume" run --resume fix it
refuse_rc 2 "run rejects --resume=1" run --resume=1 fix it
refuse_rc 2 "run rejects --no-session" run --no-session fix it
refuse_rc 2 "run rejects --no-session=1" run --no-session=1 fix it
refuse_rc 2 "run rejects -p" run -p fix it
err="$(pc run --session-id Y fix it 2>&1 >/dev/null || true)"
assert_contains "session-identity refusal names the never-create invariant" "$err" \
	"never creates sessions"
err="$(pc run --fork X fix it 2>&1 >/dev/null || true)"
assert_contains "fork refusal names the new-session hazard" "$err" \
	"forking creates a new session"
err="$(pc run -p fix it 2>&1 >/dev/null || true)"
assert_contains "print-mode refusal names the forced print invocation" "$err" \
	"already invokes pi in print mode"
assert_eq "session-identity refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "session-identity refusals arm no pid file" \
	|| bad "session-identity refusals arm no pid file"

fresh refuse_limit_env
# the consecutive-count limit env seams feed zsh arithmetic under the
# script's set -u, where a garbage value errors the check itself
# (parameter not set, bad math expression), so the bound silently
# disables: the degenerate clean-turn ride the cap exists to throttle
# spins back-to-back unbounded, and a quota-windowed ride never
# concludes. A leading zero drops into zsh's octal reading (08 errors,
# 075 shifts value). Both seams refuse before detaching.
printf 'fail\nfail\nfail\nfail\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_CLEAN_TURN_LIMIT=abc)
refuse_rc 2 "a garbage clean-turn limit refuses the launch" run silent loop
err="$(pc run silent loop 2>&1 >/dev/null || true)"
assert_contains "the clean-turn limit refusal names the variable and the value" "$err" \
	"PI_CONTINUE_CLEAN_TURN_LIMIT needs a nonnegative integer (got 'abc')"
PC_ENV=(PI_CONTINUE_NO_PROGRESS_LIMIT=abc)
refuse_rc 2 "a garbage no-progress limit refuses the launch" run fix it
err="$(pc run fix it 2>&1 >/dev/null || true)"
assert_contains "the no-progress limit refusal names the variable and the value" "$err" \
	"PI_CONTINUE_NO_PROGRESS_LIMIT needs a nonnegative integer (got 'abc')"
PC_ENV=()
assert_eq "the limit refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the limit refusals arm no pid file" \
	|| bad "the limit refusals arm no pid file"

fresh refuse_limit_env_engine
# a directly invoked engine bypasses the launcher's validation, so the
# engine refuses the same garbage at its own start: the debug path
# must not lose its bounds to a value the launcher would have refused
printf 'fail\nfail\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_DETACHED=1 PI_CONTINUE_CLEAN_TURN_LIMIT=abc)
engine_rc=0; err="$(pc run silent loop 2>&1 >/dev/null)" || engine_rc=$?
assert_eq "a directly invoked engine refuses a garbage clean-turn limit" "2" "$engine_rc"
assert_contains "the engine's clean-turn limit refusal names the variable and the value" "$err" \
	"PI_CONTINUE_CLEAN_TURN_LIMIT needs a nonnegative integer (got 'abc')"
PC_ENV=(PI_CONTINUE_DETACHED=1 PI_CONTINUE_NO_PROGRESS_LIMIT=abc)
engine_rc=0; err="$(pc run fix it 2>&1 >/dev/null)" || engine_rc=$?
PC_ENV=()
assert_eq "a directly invoked engine refuses a garbage no-progress limit" "2" "$engine_rc"
assert_contains "the engine's no-progress limit refusal names the variable and the value" "$err" \
	"PI_CONTINUE_NO_PROGRESS_LIMIT needs a nonnegative integer (got 'abc')"
assert_eq "the engine limit refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "the engine limit refusals arm no pid file" \
	|| bad "the engine limit refusals arm no pid file"

fresh limit_zero_accepted
# zero is a legitimate nonnegative limit (a no-tolerance bound: the
# first no-progress hit ends the ride), so the numeric guard accepts
# it and the bound behaves unchanged
printf 'quota\n' >"$FAKE_STATE/plan"
PC_ENV=(PI_CONTINUE_WAIT_SECONDS=0.5 PI_CONTINUE_NO_PROGRESS_LIMIT=0)
pc run -n 3 zero tolerance >/dev/null 2>&1
PC_ENV=()
wait_for 15 engine_idle && ok "a zero no-progress limit starts the ride" \
	|| bad "a zero no-progress limit starts the ride"
assert_eq "the zero-limit ride ends at the first no-progress hit" "1" "$(fake_calls)"
assert_contains "the zero-limit end is the never-reset bound" "$(cat "$STATE/engine.log")" \
	"no-progress quota hit 1 consecutive; limit never reset, quitting"

echo "== live-pi parser probe: the divergence canonicalization defends against =="
# Hermetic against real storage: both probes pass --session-dir temp
# roots and no message, so pi never calls a model (print mode with no
# message prompts nothing) and creates nothing beyond the empty root
# dir. Probe 1 pins that the two-token form resolves as a session id and
# hard-errors on an unknown pin; probe 2 pins that the =-form is NOT a
# --session for pi's parser at all — it lands in pi's unknown flags and
# exits 1 as an unknown option before any session resolution — which is
# why split_run_args canonicalizes the pin instead of forwarding it.
if real_pi="$(command -v pi)"; then
	probe_root="$ROOT/live-probe"
	mkdir -p "$probe_root/two-token" "$probe_root/equals" "$probe_root/model-equals" "$probe_root/model-two-token"
	live_rc=0
	timeout 60 "$real_pi" -p --session live-probe-no-such-session --session-dir "$probe_root/two-token" \
		</dev/null >/dev/null 2>"$probe_root/pin.err" || live_rc=$?
	assert_eq "live pi's two-token --session hard-errors on an unknown pin" "1" "$live_rc"
	assert_contains "live pi's refusal names the unknown pin" "$(cat "$probe_root/pin.err")" \
		"No session found matching 'live-probe-no-such-session'"
	if find "$probe_root/two-token" -name '*.jsonl' | grep -q .; then
		bad "live pi's two-token refusal creates nothing"
	else
		ok "live pi's two-token refusal creates nothing"
	fi
	live_rc=0
	timeout 60 "$real_pi" -p --session=live-probe-no-such-session --session-dir "$probe_root/equals" \
		</dev/null >/dev/null 2>"$probe_root/equals.err" || live_rc=$?
	assert_eq "live pi's =-form --session never reaches session resolution" "1" "$live_rc"
	assert_contains "live pi rejects the =-form as an unknown option, not a session id" \
		"$(cat "$probe_root/equals.err")" "Unknown option: --session"
	assert_not_contains "live pi's =-form rejection never names the pin as a session id" \
		"$(cat "$probe_root/equals.err")" "No session found matching"
	if find "$probe_root/equals" -name '*.jsonl' | grep -q .; then
		bad "live pi's =-form rejection creates nothing"
	else
		ok "live pi's =-form rejection creates nothing"
	fi
	live_rc=0
	timeout 60 "$real_pi" -p --model=zhipu/glm-5.3 --session-dir "$probe_root/model-equals" \
		</dev/null >/dev/null 2>"$probe_root/model-equals.err" || live_rc=$?
	assert_eq "live pi's =-form --model never reaches session resolution" "1" "$live_rc"
	assert_contains "live pi rejects the =-form --model as an unknown option" \
		"$(cat "$probe_root/model-equals.err")" "Unknown option: --model"
	if find "$probe_root/model-equals" -name '*.jsonl' | grep -q .; then
		bad "live pi's =-form --model rejection creates nothing"
	else
		ok "live pi's =-form --model rejection creates nothing"
	fi
	live_rc=0
	timeout 60 "$real_pi" -p --model zhipu/glm-5.3 --session live-probe-no-such-session --session-dir "$probe_root/model-two-token" \
		</dev/null >/dev/null 2>"$probe_root/model-two-token.err" || live_rc=$?
	assert_eq "live pi's two-token --model parses the flag zone and fails on the pin" "1" "$live_rc"
	assert_contains "the two-token --model refusal names the pin, not the flag" \
		"$(cat "$probe_root/model-two-token.err")" "No session found matching 'live-probe-no-such-session'"
	assert_not_contains "the canonical wire shape never dies Unknown option on real pi" \
		"$(cat "$probe_root/model-two-token.err")" "Unknown option"
	if find "$probe_root/model-two-token" -name '*.jsonl' | grep -q .; then
		bad "live pi's two-token --model refusal creates nothing"
	else
		ok "live pi's two-token --model refusal creates nothing"
	fi
else
	skip_test "live-pi parser probe (no real pi on PATH)"
fi

echo "== value-flag parity against the real pi binary =="
if real_pi="$(command -v pi)"; then
	# pi help layout, pinned to live `pi --help`: one option per line,
	# long flag first with an optional `, -x` short after it, then for
	# value-taking options a <...> placeholder (pi prints bare names for
	# booleans and [brackets] for optional values, and --list-models'
	# optional search stays boolean for pairing).
	opt_re='^[[:space:]]*(--[a-zA-Z0-9-]+)(,[[:space:]]+(-[a-zA-Z0-9]+))?([[:space:]]+(<[^>]+>))?'
	declare -A opt_takes_value=() opt_short=()
	opt_order=()
	while IFS= read -r line; do
		# user extension flags register below their own boundary and must
		# not pollute the documented set
		[[ "$line" == "Extension CLI Flags:"* ]] && break
		[[ "$line" =~ $opt_re ]] || continue
		cur="${BASH_REMATCH[1]}"
		[[ -z "${opt_takes_value[$cur]+x}" ]] && opt_order+=("$cur")
		opt_short["$cur"]="${BASH_REMATCH[3]:-}"
		if [[ -n "${BASH_REMATCH[5]:-}" ]]; then
			opt_takes_value["$cur"]=1
		else
			opt_takes_value["$cur"]=0
		fi
	done < <("$real_pi" --help 2>&1)
	# An unrecognized help layout must fail loudly here, never pass
	# vacuously through an empty derived set.
	(( ${#opt_order[@]} > 0 )) || bad "help parses to a non-empty option set"
	# Sentinels for the drift classes parity cannot see: it proves table
	# equals derived, never derived equals the truth.
	for sentinel in --model --session-id --extension; do
		[[ "${opt_takes_value[$sentinel]:-}" == 1 ]] && ok "derived set keeps $sentinel as value-taking" \
			|| bad "derived set lost $sentinel as value-taking; help layout or placeholder vocabulary drifted"
	done
	[[ "${opt_takes_value[--list-models]:-}" == 0 ]] \
		&& ok "derived set keeps optional-value --list-models boolean (the pairing contract)" \
		|| bad "derived set flipped optional-value --list-models to value-taking; the pairing contract drifted"
	# The -n carve-out's target: pi spells session naming --name, -n, and
	# on overlap the supervisor wins, so -n stays out of PI_VALUE_FLAGS.
	[[ "${opt_short[--name]:-}" == "-n" ]] \
		&& ok "pi still spells session naming --name, -n (the carve-out's target)" \
		|| bad "pi's session-naming short is no longer -n (got [${opt_short[--name]:-}]); the -n carve-out needs retraining"
	derived_value=()
	derived_all=()
	for opt in "${opt_order[@]}"; do
		derived_all+=("$opt")
		[[ -n "${opt_short[$opt]}" ]] && derived_all+=("${opt_short[$opt]}")
		if [[ "${opt_takes_value[$opt]}" == 1 ]]; then
			derived_value+=("$opt")
			[[ -n "${opt_short[$opt]}" ]] && derived_value+=("${opt_short[$opt]}")
		fi
	done
	carved_value=()
	for flag in "${derived_value[@]}"; do
		[[ "$flag" == "-n" ]] || carved_value+=("$flag")
	done
	script_value_flags="$(sed -n 's/^PI_VALUE_FLAGS=(\(.*\))$/\1/p' "$PC" \
		| tr ' ' '\n' | sed '/^$/d' | LC_ALL=C sort)"
	assert_eq "PI_VALUE_FLAGS equals the help-derived value-taking set minus the -n carve-out" \
		"$(printf '%s\n' "${carved_value[@]}" | LC_ALL=C sort)" "$script_value_flags"
	run_value_line="$(sed -n 's/^PI_RUN_VALUE_FLAGS=(\(.*\))$/\1/p' "$PC")"
	run_bool_line="$(sed -n 's/^PI_RUN_BOOL_FLAGS=(\(.*\))$/\1/p' "$PC")"
	assert_eq "declared value table is exactly the supervisor's -n" "-n" "$run_value_line"
	assert_eq "declared bool table is exactly --follow" "--follow" "$run_bool_line"
	declare -A documented=()
	for flag in "${derived_all[@]}"; do documented["$flag"]=1; done
	overlap=""
	for flag in $run_value_line $run_bool_line; do
		[[ -n "${documented[$flag]+x}" ]] && overlap="$overlap $flag"
	done
	assert_eq "the declared tables overlap the documented pi set in exactly the -n carve-out" \
		" -n" "$overlap"
else
	skip_test "PI_VALUE_FLAGS parity (no real pi on PATH)"
	skip_test "declared-table disjointness (no real pi on PATH)"
fi

print_result
((fail == 0)) || exit 1
