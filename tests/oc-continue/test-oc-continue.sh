#!/usr/bin/env bash
#
# Tests for the oc-continue runner. Self-contained: a fake opencode binary
# (invocation recorder with a scripted outcome plan) drives the engine
# through the OC_BIN / OC_STATE_DIR / OC_WAIT_SECONDS /
# OC_MIN_PROGRESS_SECONDS seams, asserting productive-cycle budget
# counting across quota hits (no-progress re-parks, the never-reset
# bound, and the wall-time fallback included), cycle-differentiated
# prompts and the completion-claim challenge cycle, park math,
# per-session retention, the --follow launch-plus-tail contract, and
# flag passthrough isolation. When the real opencode is on PATH,
# OC_VALUE_FLAGS is additionally pinned against live
# `opencode run --help` and the declared flag table checked for overlap
# with the documented set; without it those checks skip.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OC="$REPO_ROOT/agents/.local/bin/oc-continue"

source "$REPO_ROOT/tests/lib/harness.sh"

# Prompt constants extracted from the engine under test, so assertions
# track the source instead of restating it; the marker rides to the fake
# through the environment.
complete_marker="$(sed -n "s/^COMPLETE_MARKER='\(.*\)'$/\1/p" "$OC")"
marker_instruction="$(sed -n "s/^MARKER_INSTRUCTION='\(.*\)'$/\1/p" "$OC")"
default_prompt="$(sed -n "s/^DEFAULT_PROMPT='\(.*\)'$/\1/p" "$OC")"
resume_note="$(sed -n "s/^RESUME_NOTE='\(.*\)'$/\1/p" "$OC")"
resume_prompt="${resume_note} ${marker_instruction}"
challenge_prompt="$(sed -n "s/^CHALLENGE_PROMPT='\(.*\)'$/\1/p" "$OC")"
default_model="$(sed -n "s/^DEFAULT_MODEL='\(.*\)'$/\1/p" "$OC")"
export OC_FAKE_MARKER="$complete_marker"
with_marker() { # first-line; the cycle-1 ride prompt with the marker line appended
	printf '%s\n%s' "$1" "$marker_instruction"
}

refuse() { # label; rest is the command to attempt
	local label="$1"; shift
	if oc "$@" </dev/null >/dev/null 2>&1; then bad "$label"; else ok "$label"; fi
}

refuse_rc() { # expected_status label; rest is the command to attempt
	local want="$1" label="$2"; shift 2
	local rc=0
	oc "$@" </dev/null >/dev/null 2>&1 || rc=$?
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

FAKE="$ROOT/fake-opencode"
cat >"$FAKE" <<'EOF'
#!/usr/bin/env bash
# Recorder fake: appends this invocation's argv to $FAKE_STATE/args
# (tab-separated, one record per invocation; a prompt carrying the
# appended marker line spans physical lines, and every record starts
# with a tab), counts calls in $FAKE_STATE/count, and follows
# $FAKE_STATE/plan line N for call N:
# quota (noise prologue, then an immediate quota fail: no progress),
# productive (the same noise prologue, then one blockquote-shaped
# assistant line without the · separator, whose survival against the
# banner exclusion pins its both-markers rule, then a quota fail),
# slowquota (the noise prologue, a FAKE_SLOW wait, then a quota fail),
# complete (a work line, then the completion marker as the final line),
# complete_ansi (the marker wrapped in ANSI escape sequences),
# complete_quota (quota text with the marker still last, so the completion
# claim has to fire before quota classification),
# marker_mid_quota (a bare marker line mid-output, which must not stop
# the ride), fail, slow, or ok by default. The noise prologue is the real
# transcript's opening: an escape-only line, the run banner, and a
# second escape-only line; none of it may read as progress.
n=$(( $(cat "$FAKE_STATE/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$FAKE_STATE/count"
{ printf '\t%s' "$@"; printf '\n'; } >>"$FAKE_STATE/args"
mode="$(sed -n "${n}p" "$FAKE_STATE/plan" 2>/dev/null)"
esc_reset=$'\e[0m'
banner='> build · glm-5.3'
quota_noise() { printf '%s\n' "$esc_reset" "$banner" "$esc_reset"; }
quota_fail() { echo "Error 429: rate limit exceeded"; echo "stderr: quota window active" >&2; exit 1; }
case "${mode:-ok}" in
	quota)      quota_noise; quota_fail ;;
	productive) quota_noise; echo "> quoted remark"; quota_fail ;;
	slowquota)  quota_noise; sleep "${FAKE_SLOW:-5}"; quota_fail ;;
	complete)   quota_noise; echo "wrapped up the remaining work"; printf '%s\n' "$OC_FAKE_MARKER"; exit 0 ;;
	complete_ansi) quota_noise; printf '\e[32m%s\e[0m\n' "$OC_FAKE_MARKER"; exit 0 ;;
	complete_quota) quota_noise; echo "Error 429: rate limit exceeded"; printf '%s\n' "$OC_FAKE_MARKER"; exit 1 ;;
	marker_mid_quota) quota_noise; printf '%s\n' "$OC_FAKE_MARKER"; echo "more work continues past the mention"; quota_fail ;;
	fail)       echo "fake session $n start"; echo "fatal: unrecoverable failure"; exit 3 ;;
	slow)       echo "slow line one"; sleep "${FAKE_SLOW:-5}"; echo "slow line two"; exit 0 ;;
	*)          echo "fake session $n start"; echo "fake session $n done"; exit 0 ;;
esac
EOF
chmod +x "$FAKE"

fresh() { # name; new isolated state dir and fake control files
	STATE="$ROOT/$1/state"
	FAKE_STATE="$ROOT/$1/fake"
	mkdir -p "$STATE" "$FAKE_STATE"
	: >"$FAKE_STATE/args"
	: >"$FAKE_STATE/count"
	: >"$FAKE_STATE/plan"
	# exported live: the engine and its fake are grandchildren that must
	# see the current scenario's control files
	export FAKE_STATE
}

OC_ENV=()
oc() { # oc-continue under test, seams wired for the current scenario
	env OC_BIN="$FAKE" OC_STATE_DIR="$STATE" ${OC_ENV[@]+"${OC_ENV[@]}"} "$OC" "$@"
}

# The engine is a zsh script; a parse slip would surface as confusing
# per-test failures long before their cause, so pin the syntax upfront.
# stderr is captured for the failure message; stdout stays clean either way.
zsh_parse_err="$(zsh -n "$OC" 2>&1 >/dev/null)" \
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
OC_ENV=(OC_WAIT_SECONDS=0.3)
out="$(oc run -n 3 ship the feature)"
OC_ENV=()
assert_contains "launcher detaches immediately" "$out" "detached (pid"
wait_for 15 engine_idle && ok "engine rides two quota windows and finishes" \
	|| bad "engine rides two quota windows and finishes"
assert_eq "three sessions ran under a three-session budget" "3" "$(fake_calls)"
assert_contains "the engine log names each invoking opencode run" "$(cat "$STATE/engine.log")" \
	"session 1: invoking opencode run"
assert_contains "engine log records the clean completion" "$(cat "$STATE/engine.log")" \
	"session 3: run completed cleanly"
assert_contains "engine log records the OC_WAIT_SECONDS park" "$(cat "$STATE/engine.log")" \
	"parking 0.3s"
assert_invocation "the final session resumes with only the resumption prompt" 3 \
	run --continue --auto --model "$default_model" "$resume_prompt"

fresh spent
printf 'productive\nproductive\nproductive\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run -n 2 keep going >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "budget-spent run parks once then quits" \
	|| bad "budget-spent run parks once then quits"
assert_eq "budget spent stops at the second hit" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "engine log records the spent budget" "$log" "budget spent"
assert_contains "the quit fires on the Nth productive hit" "$log" \
	"productive quota hit 2 of budget 2; budget spent, quitting"

fresh hardfail
printf 'fail\n' >"$FAKE_STATE/plan"
oc run one shot only >/dev/null 2>&1
wait_for 10 engine_idle && ok "non-quota failure ends the run" \
	|| bad "non-quota failure ends the run"
assert_eq "non-quota failure is not retried" "1" "$(fake_calls)"
assert_contains "engine log records the non-quota failure" "$(cat "$STATE/engine.log")" \
	"non-quota failure rc=3"

fresh oneshot
printf 'quota\n' >"$FAKE_STATE/plan"
oc in 0 --fork --title ride do it >/dev/null 2>&1
wait_for 10 engine_idle && ok "one-shot completes its single run" \
	|| bad "one-shot completes its single run"
assert_invocation "one-shot forwards oc flags after its duration" 1 \
	run --continue --auto --fork --title ride --model "$default_model" "do it"
assert_contains "the one-shot engine log names its invoking opencode run" \
	"$(cat "$STATE/engine.log")" "one-shot: invoking opencode run"
assert_contains "one-shot quota hit is not retried" "$(cat "$STATE/engine.log")" \
	"one-shot: quota hit"
[[ -f "$STATE/last.1.out" ]] && ok "one-shot run retains its session output" \
	|| bad "one-shot run retains its session output"
assert_contains "one-shot output opens with the timestamped session stamp" \
	"$(head -n 1 "$STATE/last.1.out")" "oc-continue: invoking opencode run (session 1, "

echo "== no-progress re-parks and the never-reset bound =="
fresh budget_free
# productive cycles count toward the budget while a no-progress attempt
# leaves it untouched: the quit fires on the Nth productive hit, not the
# Nth invocation
printf 'quota\nproductive\nproductive\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=3)
oc run -n 2 try again >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a no-progress fail followed by two productive hits ends on the budget" \
	|| bad "a no-progress fail followed by two productive hits ends on the budget"
assert_eq "the no-progress attempt ran but spent no budget unit" "3" "$(fake_calls)"
assert_contains "the fake's banner noise reached the retained session output" \
	"$(cat "$STATE/last.1.out")" "> build · glm-5.3"
log="$(cat "$STATE/engine.log")"
assert_contains "the banner-noise prologue alone classifies no progress" "$log" \
	"no-progress quota hit 1 of 3 consecutive; no budget consumed"
assert_contains "the budget still quits on the second productive hit" "$log" \
	"productive quota hit 2 of budget 2; budget spent, quitting"

fresh repark
# an immediate quota fail right after a park means the reset never took:
# the engine re-parks on the same math without consuming budget and can
# still finish cleanly later
printf 'quota\nquota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run -n 2 keep trying >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "two no-progress fails re-park and a later session finishes cleanly" \
	|| bad "two no-progress fails re-park and a later session finishes cleanly"
assert_eq "both re-parks retried without spending the two-session budget" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the run ends cleanly rather than on the budget" "$log" "run completed cleanly"
assert_not_contains "no productive cycle was ever spent" "$log" "budget spent"
for n in 1 2 3; do
	[[ -f "$STATE/last.$n.out" ]] && ok "retry session $n keeps its own last.$n.out" \
		|| bad "retry session $n keeps its own last.$n.out"
done

fresh neverreset
# three consecutive no-progress attempts mean the window never opened:
# the bound quit fires even though the budget is far from spent
printf 'quota\nquota\nquota\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=3)
oc run -n 5 still trying >/dev/null 2>&1
OC_ENV=()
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
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=3)
oc run -n 2 push through >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a productive session lets the run survive later no-progress streaks" \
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
# 2 and up only the resumption prompt; the plan ends ok so the ride
# stops cleanly after three invocations
printf 'productive\nproductive\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run ship the feature >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a caller-prompt ride completes" \
	|| bad "a caller-prompt ride completes"
assert_invocation "cycle 1 sends the caller's prompt with the marker line appended" 1 \
	run --continue --auto --model "$default_model" "$(with_marker "ship the feature")"
assert_invocation "cycle 2 re-sends only the resumption prompt" 2 \
	run --continue --auto --model "$default_model" "$resume_prompt"
assert_invocation "cycle 3 still never sees the caller's original prompt" 3 \
	run --continue --auto --model "$default_model" "$resume_prompt"

fresh no_progress_repeats_prompt
# a no-progress attempt spends no cycle, so the retry re-sends the
# caller's prompt: the model may never have consumed the words, and the
# resumption note would claim a window reset that never happened
printf 'quota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run ship it >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a ride past a no-progress attempt finishes" \
	|| bad "a ride past a no-progress attempt finishes"
assert_invocation "the no-progress retry re-sends the caller's prompt with the marker line" 2 \
	run --continue --auto --model "$default_model" "$(with_marker "ship it")"

fresh productive_switches_to_resume
# a genuinely productive cycle is what switches later invocations to the
# resumption note
printf 'productive\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run ship it >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a ride past a productive cycle finishes" \
	|| bad "a ride past a productive cycle finishes"
assert_invocation "the first productive cycle switches the next invocation to the resumption note" 2 \
	run --continue --auto --model "$default_model" "$resume_prompt"

fresh marker_in_prompt
# the append skips when the caller's own words already carry the marker
printf 'ok\n' >"$FAKE_STATE/plan"
oc run "wrap up; end with $complete_marker when finished" >/dev/null 2>&1
wait_for 10 engine_idle && ok "a self-marking prompt run completes" \
	|| bad "a self-marking prompt run completes"
assert_invocation "a caller prompt already carrying the marker is sent verbatim" 1 \
	run --continue --auto --model "$default_model" "wrap up; end with $complete_marker when finished"

fresh marker_last
# a first completion claim no longer stops the ride: it arms exactly one
# challenge session, and only the challenge's own marker ends it
printf 'complete\ncomplete\n' >"$FAKE_STATE/plan"
oc run finish the lot >/dev/null 2>&1
wait_for 10 engine_idle && ok "a confirming challenge ends the ride" \
	|| bad "a confirming challenge ends the ride"
assert_eq "the ride ended on the challenge, after two sessions" "2" "$(fake_calls)"
assert_invocation "the challenge session runs the enumeration prompt" 2 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
log="$(cat "$STATE/engine.log")"
assert_contains "the confirming stop carries the challenge-confirmed wording and the child's rc" "$log" \
	"session 2: work complete (OC-CONTINUE: COMPLETE, rc=0, challenge confirmed)"
assert_not_contains "no clean-exit line rides on a challenge-confirmed stop" "$log" "completed cleanly"

fresh marker_ansi
# ANSI escapes are stripped before the last-line comparison, so an
# ANSI-wrapped marker still read as the terminal line and still earns
# its challenge
printf 'complete_ansi\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run finish in color >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "an ANSI-wrapped marker still earns its challenge" \
	|| bad "an ANSI-wrapped marker still earns its challenge"
assert_contains "the wrapped marker read as the terminal line" "$(cat "$STATE/engine.log")" \
	"completion marker claimed; challenging the claim in session 2"

fresh marker_quota
# the marker check runs before quota classification: a session whose
# last line is the marker despite a quota fail still earns its
# challenge, and the confirming challenge never reaches the park logic
printf 'complete_quota\ncomplete\n' >"$FAKE_STATE/plan"
oc run finish through the hit >/dev/null 2>&1
wait_for 10 engine_idle && ok "a marker under a quota fail still earns its challenge" \
	|| bad "a marker under a quota fail still earns its challenge"
log="$(cat "$STATE/engine.log")"
assert_contains "the claim fired before quota classification" "$log" \
	"completion marker claimed; challenging the claim in session 2"
assert_not_contains "the quota hit never reached the park logic" "$log" "parking"

fresh marker_mid
# a bare marker line mid-output is a mention, not a stop: the ride
# continues, spends a productive cycle, and finishes cleanly
printf 'marker_mid_quota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run mention and keep going >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a mid-output marker mention does not stop the ride" \
	|| bad "a mid-output marker mention does not stop the ride"
assert_eq "the ride continued past the mention to a second session" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the mention session spent a productive cycle" "$log" \
	"session 1: productive quota hit 1; unbounded ride continues"
assert_not_contains "no complete report for a mid-output mention" "$log" "work complete"

echo "== the challenge cycle: one challenge per completion claim =="
fresh challenge_first_claim
# the first marker never ends the ride: exactly one challenge session
# follows it, running the enumeration prompt, and the ride goes on
printf 'complete\nok\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run claim and get challenged >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "the ride continues past a challenged claim" \
	|| bad "the ride continues past a challenged claim"
assert_invocation "the first marker arms one challenge running the enumeration prompt" 2 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
assert_eq "exactly one challenge followed the first claim" "1" \
	"$(grep -c 'completion marker claimed' "$STATE/engine.log")"
assert_eq "the challenge counted no session beyond its own" "3" "$(fake_calls)"

fresh challenge_finds_work
# the challenge ends rc 0 without the marker: the model found remaining
# work, so the ride continues on the normal resumption prompt without a
# park; the park length stays pinned to prove the transition parks
# nothing
printf 'complete\nok\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run challenged with work left >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a work-finding challenge continues the ride without parking" \
	|| bad "a work-finding challenge continues the ride without parking"
assert_eq "the ride reached three sessions with no park in between" "3" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the work-finding challenge spent a productive cycle" "$log" \
	"session 2: productive challenge 1; unbounded ride continues; work found, continuing immediately with session 3"
assert_not_contains "the work-found transition parks nothing" "$log" "; parking "
assert_invocation "the session after a work-finding challenge resumes the normal cycle immediately" 3 \
	run --continue --auto --model "$default_model" "$resume_prompt"
assert_contains "the continued ride finished cleanly" "$log" "run completed cleanly"
assert_not_contains "work found is never read as completion" "$log" "work complete"

fresh challenge_budget
# the same work-found continuation under -n: the challenge's cycle still
# spends the budget and the budget quit still outranks the continuation;
# with no park length pinned the default 600s park would outlast the
# engine_idle wait, so a clean finish proves no park ran
printf 'complete\nok\nproductive\n' >"$FAKE_STATE/plan"
oc run -n 2 challenged on a budget >/dev/null 2>&1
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
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run challenged through a window >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a quota-hit challenge parks and the ride continues" \
	|| bad "a quota-hit challenge parks and the ride continues"
assert_invocation "the quota-hit challenge ran the enumeration prompt" 2 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
assert_invocation "the session after the progress-making quota challenge resumes the normal cycle" 3 \
	run --continue --auto --model "$default_model" "$resume_prompt"
log="$(cat "$STATE/engine.log")"
assert_contains "the challenge's quota hit keeps the existing parking rules" "$log" \
	"session 2: productive quota hit 1; unbounded ride continues"
assert_contains "the quota-hit challenge parked before resuming" "$log" "parking 0.2s"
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
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=5)
oc run claim challenged through a dead window >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a quota-eaten challenge re-parks with the claim still challenged" \
	|| bad "a quota-eaten challenge re-parks with the claim still challenged"
assert_invocation "the quota-eaten challenge ran the enumeration prompt" 2 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
assert_invocation "the retry after the quota-eaten challenge re-asks the enumeration" 3 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
log="$(cat "$STATE/engine.log")"
assert_contains "the quota-eaten challenge re-parked as no progress" "$log" \
	"session 2: no-progress quota hit 1 of 5 consecutive"
assert_contains "the ride ended cleanly only after the re-asked challenge" "$log" \
	"session 4: run completed cleanly"

fresh challenge_zeroes_streak
# a claim session is productive (marker content ends it, whatever the
# child's rc), so it zeroes the no-progress streak: the quota hit eating
# its challenge starts a fresh count instead of extending the pre-claim
# streak, and the never-reset bound does not fire early
printf 'quota\nquota\ncomplete\nquota\ncomplete\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=3)
oc run claim after a streak >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a claim after no-progress hits restarts the streak" \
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
oc run claim confirmed through a hit >/dev/null 2>&1
wait_for 10 engine_idle && ok "a challenge ending in the marker under a quota fail ends the ride" \
	|| bad "a challenge ending in the marker under a quota fail ends the ride"
assert_invocation "the confirming challenge ran the enumeration prompt" 2 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
assert_contains "the confirmed stop carries the challenge's non-zero rc" \
	"$(cat "$STATE/engine.log")" \
	"work complete (OC-CONTINUE: COMPLETE, rc=1, challenge confirmed)"

fresh challenge_reset
# challenged resets on any session that does not end in the marker, so
# a second fresh claim earns a second challenge
printf 'complete\nok\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
oc run claim, challenged, claim again >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a second fresh claim earns a second challenge" \
	|| bad "a second fresh claim earns a second challenge"
assert_eq "both fresh claims were challenged" "2" \
	"$(grep -c 'completion marker claimed' "$STATE/engine.log")"
assert_invocation "the first claim's challenge ran the enumeration prompt" 2 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
assert_invocation "the second claim's challenge ran the enumeration prompt again" 4 \
	run --continue --auto --model "$default_model" "$challenge_prompt"
assert_eq "the second challenge confirmed and ended the ride" "4" "$(fake_calls)"
assert_contains "the ride ended on the second challenge's confirmation" \
	"$(cat "$STATE/engine.log")" "challenge confirmed"

echo "== unbounded ride =="
fresh unbounded
# no -n: the ride outlasts the old two-session default and ends on a
# challenge-confirmed marker, never on a budget report
printf 'productive\nproductive\nproductive\ncomplete\ncomplete\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2)
out="$(oc run ride it out)"
OC_ENV=()
wait_for 15 engine_idle && ok "the unbounded ride ends on the confirmed marker" \
	|| bad "the unbounded ride ends on the confirmed marker"
assert_contains "the launcher detached the unbounded engine" "$out" "detached (pid"
assert_eq "the ride outlasted the old two-session default budget" "5" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the engine logs the ride as unbounded, until the marker" "$log" \
	"unbounded, until OC-CONTINUE: COMPLETE"
assert_contains "the ride quits with the confirmed complete report, not a budget line" "$log" \
	"work complete (OC-CONTINUE: COMPLETE, rc=0, challenge confirmed)"
assert_not_contains "an unbounded ride never reports a spent budget" "$log" "budget spent"
assert_contains "productive hits on an unbounded ride just re-park" "$log" \
	"unbounded ride continues"

fresh unbounded_neverreset
# the never-reset bound stays active without -n
printf 'quota\nquota\nquota\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=3)
oc run ride a dead window >/dev/null 2>&1
OC_ENV=()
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
# floor, which OC_MIN_PROGRESS_SECONDS pins low enough to test
printf 'slowquota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 FAKE_SLOW=1.2 OC_MIN_PROGRESS_SECONDS=1)
oc run -n 2 grind it out >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a slow quota fail at or over the floor counts as productive" \
	|| bad "a slow quota fail at or over the floor counts as productive"
assert_eq "the slow fail ran once and the run resumed past it" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the at-floor slow fail spent a productive cycle" "$log" \
	"productive quota hit 1 of budget 2; parking 0.2s"
assert_contains "the run finished cleanly after the fallback hit" "$log" "run completed cleanly"

fresh fallback_under
# under the floor the same fail is no-progress: the engine re-parks
# without spending budget and still finishes cleanly
printf 'slowquota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 FAKE_SLOW=1.2 OC_MIN_PROGRESS_SECONDS=5 OC_NO_PROGRESS_LIMIT=3)
oc run -n 2 slow start >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a slow quota fail under the floor is no progress" \
	|| bad "a slow quota fail under the floor is no progress"
assert_eq "the sub-floor fail re-parked instead of spending budget" "2" "$(fake_calls)"
log="$(cat "$STATE/engine.log")"
assert_contains "the sub-floor fail logged a no-progress re-park" "$log" \
	"no-progress quota hit 1 of 3 consecutive; no budget consumed"
assert_not_contains "no productive cycle was recorded" "$log" "productive quota hit"

echo "== park math =="
park_default="$(sed -n 's/^PARK_SECONDS=\([0-9]\+\).*/\1/p' "$OC")"
limit_default="$(sed -n 's/^NO_PROGRESS_LIMIT="${OC_NO_PROGRESS_LIMIT:-\([0-9]\+\)}"$/\1/p' "$OC")"
assert_eq "PARK_SECONDS defaults to 600" "600" "$park_default"
assert_eq "NO_PROGRESS_LIMIT defaults to 90" "90" "$limit_default"
epoch_fn="$(awk '/^epoch_of\(\)/{f=1} f{print} f&&/^}/{exit}' "$OC")"
park_fn="$(awk '/^park_seconds\(\)/{f=1} f{print} f&&/^}/{exit}' "$OC")"
zsh_park() {
	env "$@" zsh -c "PARK_SECONDS=$park_default
$epoch_fn
$park_fn
park_seconds"
}
assert_eq "OC_WAIT_SECONDS pins the park length" "7" "$(zsh_park OC_WAIT_SECONDS=7)"
assert_eq "no override parks the observed default" "$park_default" \
	"$(zsh_park -u OC_WAIT_SECONDS -u OC_WAIT_UNTIL)"
assert_eq "a past OC_WAIT_UNTIL floors to a minute" "60" \
	"$(zsh_park OC_WAIT_UNTIL=yesterday)"
future_park="$(zsh_park OC_WAIT_UNTIL='+90 seconds')"
if [[ "$future_park" =~ ^[0-9]+$ ]] && (( future_park >= 85 && future_park <= 90 )); then
	ok "a future OC_WAIT_UNTIL parks exactly the remaining seconds ($future_park)"
else
	bad "a future OC_WAIT_UNTIL parks exactly the remaining seconds (got [$future_park])"
fi
if zsh_park OC_WAIT_UNTIL='not a time' >/dev/null 2>&1; then
	bad "an unparseable OC_WAIT_UNTIL fails"
else
	ok "an unparseable OC_WAIT_UNTIL fails"
fi

echo "== session-start stamp classification =="
stamp_lib="$ROOT/stamp-lib.zsh"
{
	printf 'TAIL_LINES=%s\n' "$(sed -n 's/^TAIL_LINES=\([0-9]\+\)$/\1/p' "$OC")"
	printf "QUOTA_REGEX='%s'\n" "$(sed -n "s/^QUOTA_REGEX='\(.*\)'$/\1/p" "$OC")"
	printf "BANNER_REGEX='%s'\n" "$(sed -n "s/^BANNER_REGEX='\(.*\)'$/\1/p" "$OC")"
	printf "SESSION_START_REGEX='%s'\n" "$(sed -n "s/^SESSION_START_REGEX='\(.*\)'$/\1/p" "$OC")"
	printf 'ANSI_ESC=%s\n' "$(sed -n 's/^ANSI_ESC=\(.*\)$/\1/p' "$OC")"
	printf "COMPLETE_MARKER='%s'\n" "$complete_marker"
	printf 'MIN_PROGRESS_SECONDS=%s\n' "$(sed -n 's/^MIN_PROGRESS_SECONDS="${OC_MIN_PROGRESS_SECONDS:-\([0-9]\+\)}"$/\1/p' "$OC")"
	for fn in looks_like_quota made_progress session_completed; do
		awk -v fn="$fn" '$0 ~ "^" fn "\\(\\)" {f=1} f{print} f && /^}/{exit}' "$OC"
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
printf 'oc-continue: invoking opencode run (session 429, 2026-01-01T00:00:00+00:00)\n' \
	>"$stamp_dir/only"
assert_eq "a lone session-429 stamp is neither quota nor progress" \
	"quota:0 progress:0 complete:0" "$(stamp_probe "$stamp_dir/only" 0)"
printf 'oc-continue: invoking opencode run (session 7, 2026-01-01T00:00:00+00:00)\n> build · glm-5.3\n' \
	>"$stamp_dir/banner"
assert_eq "stamp plus banner noise alone is still no progress" \
	"quota:0 progress:0 complete:0" "$(stamp_probe "$stamp_dir/banner" 0)"
printf 'oc-continue: invoking opencode run (session 7, 2026-01-01T00:00:00+00:00)\nError 429: rate limit exceeded\n' \
	>"$stamp_dir/quota"
assert_eq "the stamp never masks a real quota signal" \
	"quota:1 progress:0 complete:0" "$(stamp_probe "$stamp_dir/quota" 0)"
printf 'oc-continue: invoking opencode run (session 7, 2026-01-01T00:00:00+00:00)\nwrapped up the remaining work\n%s\n' \
	"$complete_marker" >"$stamp_dir/marker"
assert_eq "the stamp never breaks marker detection" \
	"quota:0 progress:1 complete:1" "$(stamp_probe "$stamp_dir/marker" 0)"

echo "== failed-run counter =="
fresh failedcount
# two no-progress attempts, a productive cycle, then one more
# no-progress, then a clean finish: the persisted count mirrors only the
# consecutive no-progress streak, so the productive session zeroes it
# mid-ride and the next attempt starts the streak over at one
printf 'quota\nquota\nproductive\nquota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=0.2 OC_NO_PROGRESS_LIMIT=5)
oc run -n 2 count the failures >/dev/null 2>&1
OC_ENV=()
wait_for 15 engine_idle && ok "a mixed ride with no-progress attempts finishes on the budget" \
	|| bad "a mixed ride with no-progress attempts finishes on the budget"
log="$(cat "$STATE/engine.log")"
assert_contains "the post-reset attempt starts the streak over at one of the limit" "$log" \
	"session 4: no-progress quota hit 1 of 5 consecutive"
assert_not_contains "no cumulative failed total rides anywhere in the log" "$log" "(failed total"
assert_eq "the persisted streak reads zero after the clean finish" "0" \
	"$(cat "$STATE/failed.count")"
st="$(oc status)"
assert_contains "idle status still reports the reset failed count" "$st" "failed runs: 0"

fresh failedstatus
# parked mid-ride behind no-progress attempts: status must show the
# live streak while the engine still runs
printf 'quota\nquota\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=3 OC_NO_PROGRESS_LIMIT=5)
oc run -n 1 stall and watch >/dev/null 2>&1
OC_ENV=()
wait_for 10 grep -q "no-progress quota hit 2" "$STATE/engine.log" \
	&& ok "the ride parks behind two no-progress attempts" \
	|| bad "the ride parks behind two no-progress attempts"
st="$(oc status)"
assert_contains "status names the running engine" "$st" "running (pid"
assert_contains "running status reports the live failed streak" "$st" "failed runs: 2"
assert_eq "the persisted count reads two mid-ride" "2" "$(cat "$STATE/failed.count")"
oc stop >/dev/null 2>&1
wait_for 5 engine_idle && ok "the stalled ride stops on request" \
	|| bad "the stalled ride stops on request"

fresh failedrestart
# a fresh run zeroes the stale count from an earlier killed ride
printf 'ok\n' >"$FAKE_STATE/plan"
printf '%s\n' 7 >"$STATE/failed.count"
oc run reopen cleanly >/dev/null 2>&1
wait_for 10 engine_idle && ok "the reopening run completes" \
	|| bad "the reopening run completes"
assert_eq "the fresh start zeroed the stale failed count" "0" \
	"$(cat "$STATE/failed.count")"

echo "== per-session retention =="
fresh retain
printf 'productive\nok\n' >"$FAKE_STATE/plan"
OC_ENV=(OC_WAIT_SECONDS=2)
oc run -n 2 keep going >/dev/null 2>&1
OC_ENV=()
# waiting on the fake's stderr line proves the merged 2>&1 stream, not
# just stdout, lands live in last.out through the multios tee
wait_for 10 grep -q "stderr: quota window active" "$STATE/last.out" \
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
	"$(head -n 1 "$STATE/last.1.out")" "oc-continue: invoking opencode run (session 1, "
stamp_line="$(head -n 1 "$STATE/last.2.out")"
assert_contains "retained session 2 opens with its own session stamp" \
	"$stamp_line" "oc-continue: invoking opencode run (session 2, "
if [[ "$stamp_line" =~ ^oc-continue:\ invoking\ opencode\ run\ \(session\ 2,\ [0-9]{4}-[0-9]{2}-[0-9]{2}T ]]; then
	ok "the session stamp carries an ISO-8601 timestamp"
else
	bad "the session stamp carries an ISO-8601 timestamp (got [$stamp_line])"
fi
st="$(oc status)"
assert_contains "status lists the retained outputs" "$st" \
	"retained session output: last.1.out last.2.out"
clean_out="$(oc clean)"
assert_contains "clean reports the wiped state" "$clean_out" "cleaned"
[[ ! -d "$STATE" ]] && ok "clean removes the retained set with the state dir" \
	|| bad "clean removes the retained set with the state dir"

fresh prune
: >"$STATE/last.2.out"
oc run -n 1 fresh start >/dev/null 2>&1
wait_for 10 engine_idle && ok "prune-probe run completes" || bad "prune-probe run completes"
st="$(oc status)"
assert_contains "status presents the new run's session" "$st" "retained session output: last.1.out"
assert_not_contains "a stale longer run's sessions are pruned at start" "$st" "last.2.out"
[[ ! -f "$STATE/last.2.out" ]] && ok "the stale last.2.out is gone from the state dir" \
	|| bad "the stale last.2.out is gone from the state dir"

echo "== run --follow: consumed flag, Ctrl-C kills the follower only =="
fresh follow
printf 'slow\n' >"$FAKE_STATE/plan"
follow_out="$ROOT/follow/follow.out"
if ((${#reset_int[@]})); then
	"${reset_int[@]}" env OC_BIN="$FAKE" OC_STATE_DIR="$STATE" FAKE_SLOW=6 \
		"$OC" run --model zhipu/glm-5.3 --follow -n 2 ship it >"$follow_out" 2>&1 &
else
	env OC_BIN="$FAKE" OC_STATE_DIR="$STATE" FAKE_SLOW=6 \
		"$OC" run --model zhipu/glm-5.3 --follow -n 2 ship it >"$follow_out" 2>&1 &
fi
follower=$!
wait_for 10 grep -q "following live output" "$follow_out" \
	&& ok "launcher announces follow mode" || bad "launcher announces follow mode"
engine_pid="$(cat "$STATE/run.pid" 2>/dev/null)"
[[ "$engine_pid" =~ ^[0-9]+$ ]] && ok "engine armed its pid" || bad "engine armed its pid"
wait_for 10 grep -q "slow line one" "$follow_out" \
	&& ok "follower tails the live engine output" || bad "follower tails the live engine output"
assert_invocation "--follow and -n are consumed after a passthrough flag, never forwarded" 1 \
	run --continue --auto --model zhipu/glm-5.3 "$(with_marker "ship it")"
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
st="$(oc status | head -1)"
assert_contains "status still shows the run after follower death" "$st" "running (pid"
stop_out="$(oc stop)"
assert_contains "stop still cancels the engine" "$stop_out" "stopped (pid"
wait_for 5 proc_gone "$engine_pid" && ok "stopped engine process is gone" \
	|| bad "stopped engine process is gone"
follower=""

echo "== passthrough isolation =="
fresh pass_known
oc run --session sess-1 --server http://localhost:4096 --log-level DEBUG --print-logs --fork \
	--model=zhipu/glm -m other/model fix it now >/dev/null 2>&1
wait_for 10 engine_idle && ok "flag-heavy run completes" || bad "flag-heavy run completes"
assert_invocation "value flags pair with their tokens, equals forms stay intact" 1 \
	run --continue --auto --session sess-1 --server http://localhost:4096 --log-level DEBUG \
	--print-logs --fork --model=zhipu/glm -m other/model "$(with_marker "fix it now")"

fresh pass_after
# a synchronous case must never carry --follow: the launcher execs into
# tail -F and would hang the suite, so bool-after-passthrough coverage
# lives in the backgrounded follower scenario above and this pins the
# trailing declared value flag instead, through the same dispatch arm
printf 'productive\nok\n' >"$FAKE_STATE/plan"
# timing invariant: the armed-pidfile window (park plus the two session
# durations) must outlast the launcher's poll grid (READY_POLLS x
# READY_POLL_INTERVAL in the script); a single-ok plan or a park under
# ~0.2s would reintroduce poll-grid misses and flake "failed to start"
# on slow machines
OC_ENV=(OC_WAIT_SECONDS=1)
pass_out="$(oc run --model zhipu/glm-5.3 -n 3 fix it 2>&1)"
OC_ENV=()
assert_contains "declared-after-passthrough launcher detaches cleanly" "$pass_out" "detached (pid"
wait_for 10 engine_idle && ok "declared-after-passthrough run completes" \
	|| bad "declared-after-passthrough run completes"
assert_invocation "a trailing declared value flag after a passthrough flag is consumed with its pair" 1 \
	run --continue --auto --model zhipu/glm-5.3 "$(with_marker "fix it")"

fresh pass_unknown
oc run --bogus --nonsense=1 fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "unknown-flag run completes" || bad "unknown-flag run completes"
assert_invocation "unknown dash tokens pass through verbatim" 1 \
	run --continue --auto --bogus --nonsense=1 --model "$default_model" "$(with_marker fix)"

fresh pass_unknown_val
oc run --flavor spicy fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "unknown bare-flag run completes" \
	|| bad "unknown bare-flag run completes"
assert_invocation "unknown bare flags do not steal the next token" 1 \
	run --continue --auto --flavor --model "$default_model" "$(with_marker "spicy fix")"

fresh pass_dashdash
oc run -- --weird -n 2 >/dev/null 2>&1
wait_for 10 engine_idle && ok "dash-forced prompt run completes" \
	|| bad "dash-forced prompt run completes"
assert_invocation "bare -- forces everything after it to be prompt" 1 \
	run --continue --auto --model "$default_model" "$(with_marker "--weird -n 2")"

fresh pass_format_dashdash
oc run -- --format json fix >/dev/null 2>&1
wait_for 10 engine_idle && ok "dash-forced --format prompt run completes" \
	|| bad "dash-forced --format prompt run completes"
assert_invocation "a --format after bare -- rides as prompt text" 1 \
	run --continue --auto --model "$default_model" "$(with_marker "--format json fix")"

fresh pass_prompt_first
oc run fix --session ID >/dev/null 2>&1
wait_for 10 engine_idle && ok "prompt-first run completes" || bad "prompt-first run completes"
assert_invocation "flags after the first prompt word stay prompt" 1 \
	run --continue --auto --model "$default_model" "$(with_marker "fix --session ID")"

fresh pass_default
oc run >/dev/null 2>&1
wait_for 10 engine_idle && ok "default-prompt run completes" || bad "default-prompt run completes"
assert_invocation "no prompt falls back to the truthful default plus the marker line" 1 \
	run --continue --auto --model "$default_model" "$(with_marker "$default_prompt")"
assert_not_contains "the ride default never claims your quota is fresh" \
	"$(invocation_args 1)" "your quota is fresh"

fresh model_default
oc run pin me >/dev/null 2>&1
wait_for 10 engine_idle && ok "default-model run completes" || bad "default-model run completes"
assert_invocation "no model flag pins the GLM 5.3 default after passthrough flags" 1 \
	run --continue --auto --model "$default_model" "$(with_marker "pin me")"

fresh model_env
OC_ENV=(OC_MODEL=other/model)
oc run pin me >/dev/null 2>&1
OC_ENV=()
wait_for 10 engine_idle && ok "OC_MODEL run completes" || bad "OC_MODEL run completes"
assert_invocation "OC_MODEL overrides the default model" 1 \
	run --continue --auto --model other/model "$(with_marker "pin me")"

fresh model_empty
OC_ENV=(OC_MODEL=)
oc run pin me >/dev/null 2>&1
OC_ENV=()
wait_for 10 engine_idle && ok "empty-OC_MODEL run completes" || bad "empty-OC_MODEL run completes"
assert_invocation "empty OC_MODEL disables the default injection" 1 \
	run --continue --auto "$(with_marker "pin me")"

fresh model_explicit
oc run -m other/model pin me >/dev/null 2>&1
wait_for 10 engine_idle && ok "explicit-model run completes" || bad "explicit-model run completes"
assert_invocation "an explicit -m wins over the default, never duplicated" 1 \
	run --continue --auto -m other/model "$(with_marker "pin me")"

fresh model_explicit_equals
oc run -m=other/model pin me >/dev/null 2>&1
wait_for 10 engine_idle && ok "short-equals explicit-model run completes" \
	|| bad "short-equals explicit-model run completes"
assert_invocation "an explicit -m=<value> wins over the default, never appended to" 1 \
	run --continue --auto -m=other/model "$(with_marker "pin me")"

fresh refuse_usage
refuse "run refuses a non-numeric budget" run -n abc fix it
refuse "run refuses a valueless trailing -n" run -n
refuse "run refuses a valueless trailing --model" run --model
err="$(oc run -n abc fix it 2>&1 >/dev/null || true)"
assert_contains "non-numeric budget refusal says why" "$err" "-n needs a number"
assert_eq "usage refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "usage refusals arm no pid file" \
	|| bad "usage refusals arm no pid file"

fresh refuse_format
# Pins the hazard's enforcement split: the preflight rejects --format
# outright, while after a bare `--` it stays prompt text (the
# pass_format_dashdash case above).
refuse_rc 2 "run rejects --format json" run --format json fix it
refuse_rc 2 "run rejects --format=json" run --format=json fix it
refuse_rc 2 "run rejects --format mid-passthrough" run --session sess-9 --format json fix it
refuse_rc 2 "run rejects a bare trailing --format" run --format
err="$(oc run --format json fix it 2>&1 >/dev/null || true)"
assert_contains "format refusal names the header hazard" "$err" "Hazard note in the header"
assert_eq "format refusals spawn no invocation" "" "$(cat "$FAKE_STATE/args")"
[[ ! -f "$STATE/run.pid" ]] && ok "format refusals arm no pid file" \
	|| bad "format refusals arm no pid file"

echo "== value-flag parity against the real opencode binary =="
if real_oc="$(command -v opencode)"; then
	# v2 help layout, pinned to live `opencode run --help`: one option per
	# line, long flag first with an optional `, -x` short after it, then for
	# value-taking options a type token: a bare word (string, choice) in the
	# FLAGS section, a <...> placeholder in the GLOBAL FLAGS section.
	opt_re='^[[:space:]]*(--[a-zA-Z0-9-]+)(,[[:space:]]+-([a-zA-Z0-9]))?([[:space:]]+([^[:space:]]+))?'
	declare -A opt_takes_value=() opt_short=()
	opt_order=()
	while IFS= read -r line; do
		[[ "$line" =~ $opt_re ]] || continue
		cur="${BASH_REMATCH[1]}"
		[[ -z "${opt_takes_value[$cur]+x}" ]] && opt_order+=("$cur")
		opt_short["$cur"]="${BASH_REMATCH[3]:-}"
		token="${BASH_REMATCH[5]:-}"
		if [[ "$token" == '<'* || "$token" == 'string' || "$token" == 'choice' ]]; then
			opt_takes_value["$cur"]=1
		else
			opt_takes_value["$cur"]=0
		fi
	done < <("$real_oc" run --help 2>&1)
	# An unrecognized help layout must fail loudly here, never pass
	# vacuously through an empty derived set.
	(( ${#opt_order[@]} > 0 )) || bad "help parses to a non-empty option set"
	derived_value=()
	derived_all=()
	for opt in "${opt_order[@]}"; do
		derived_all+=("$opt")
		[[ -n "${opt_short[$opt]}" ]] && derived_all+=("-${opt_short[$opt]}")
		if [[ "${opt_takes_value[$opt]}" == 1 ]]; then
			derived_value+=("$opt")
			[[ -n "${opt_short[$opt]}" ]] && derived_value+=("-${opt_short[$opt]}")
		fi
	done
	# Sentinels for the drift classes parity cannot see: it proves table
	# equals derived, never derived equals the truth.
	for sentinel in --session --model --server; do
		[[ "${opt_takes_value[$sentinel]:-}" == 1 ]] && ok "derived set keeps $sentinel as value-taking" \
			|| bad "derived set lost $sentinel as value-taking; help layout or type vocabulary drifted"
	done
	script_value_flags="$(sed -n 's/^OC_VALUE_FLAGS=(\(.*\))$/\1/p' "$OC" \
		| tr ' ' '\n' | sed '/^$/d' | LC_ALL=C sort)"
	assert_eq "OC_VALUE_FLAGS equals the help-derived value-taking set" \
		"$(printf '%s\n' "${derived_value[@]}" | LC_ALL=C sort)" "$script_value_flags"
	run_value_line="$(sed -n 's/^OC_RUN_VALUE_FLAGS=(\(.*\))$/\1/p' "$OC")"
	run_bool_line="$(sed -n 's/^OC_RUN_BOOL_FLAGS=(\(.*\))$/\1/p' "$OC")"
	assert_contains "declared value table extracted from the script" "$run_value_line" "-n"
	assert_contains "declared bool table extracted from the script" "$run_bool_line" "--follow"
	declare -A documented=()
	for flag in "${derived_all[@]}"; do documented["$flag"]=1; done
	overlap=""
	for flag in $run_value_line $run_bool_line; do
		[[ -n "${documented[$flag]+x}" ]] && overlap="$overlap $flag"
	done
	assert_eq "declared flags stay disjoint from the documented opencode set" "" "$overlap"
else
	skip_test "OC_VALUE_FLAGS parity (no real opencode on PATH)"
	skip_test "declared-table disjointness (no real opencode on PATH)"
fi

print_result
((fail == 0)) || exit 1
