#!/usr/bin/env bash
# Tests for qd-clear, qd-idle-hook and qd-ctx-hook against tmux sessions running
# `cat`: cat stands in for Claude Code, and the test plays the hooks and the
# status line. Needs bash, tmux and python3. Takes about a minute.
#
#   plugins/qd-base/tests/run.sh
#
# Each check prints PASS or FAIL; the exit code is the number of failures.
# For a run against a real Claude Code session, see "How to test" in the README.
set -u
B=$(cd "$(dirname "$0")/../bin" && pwd)
T=$(mktemp -d)
export QD_HANDOFF_DIR=$T/handoff QD_STATE_DIR=$T/idle QD_CTX_DIR=$T/ctx QD_CTX_WAIT=3
unset QD_CTX_THRESHOLD QD_AUTO_CLEAR QD_NOTIFY QD_CTX_DEBUG
mkdir -p "$QD_HANDOFF_DIR" "$QD_STATE_DIR" "$QD_CTX_DIR"
PREFIX=qdtest$$
failures=0
sessions=()

check() {  # check <name> <expected> <actual>
  if [[ $2 == "$3" ]]; then echo "PASS  $1"; else echo "FAIL  $1 (expected $2, got $3)"; failures=$((failures + 1)); fi
}
new() {  # new <name>: a tmux session running cat; prints its pane id
  local s=$PREFIX-$1
  tmux new-session -d -s "$s" -x 250 -y 50 cat
  sessions+=("$s")
  tmux display-message -p -t "$s" '#{pane_id}'
}
sent() {  # sent <name> <line>: how many times qd-clear sent that line (cat echoes each once more)
  local n
  n=$(tmux capture-pane -p -J -t "$PREFIX-$1" | grep -c -- "$2")
  echo $(( (n + 1) / 2 ))
}
handoff_path() { tmux capture-pane -p -J -t "$PREFIX-$1" | grep -o "$QD_HANDOFF_DIR/[^:]*\.md" | head -1; }
mark() { TMUX_PANE=$1 "$B/qd-idle-hook" stop; }
answer() {  # answer <name> <pane> <mark yes|no>: plays the session answering the handoff request
  local f=""
  for _ in $(seq 1 30); do f=$(handoff_path "$1"); [[ -n $f ]] && break; sleep 1; done
  sleep 1; printf 'test handoff\n' > "$f"
  if [[ $3 == yes ]]; then sleep 1; mark "$2"; fi
}
ctx() { printf '{"session_id":"%s","used_tokens":%s,"red_tokens":%s}' "$1" "$2" "$3" > "$QD_CTX_DIR/$1.json"; }
stop_hook() { echo "{\"session_id\":\"$1\"}" | env TMUX_PANE="$2" "${@:3}" "$B/qd-ctx-hook"; }
has_lock() { [[ -e $QD_STATE_DIR/clear-$1 ]] && echo yes || echo no; }

echo "== qd-idle-hook"
p=$(new idle)
echo '{}' | env -u TMUX_PANE "$B/qd-idle-hook" stop
check "outside tmux: no mark" 0 "$(find "$QD_STATE_DIR" -type f | wc -l)"
mark "$p"; check "stop: mark created" yes "$([[ -e $QD_STATE_DIR/${p#%} ]] && echo yes || echo no)"
TMUX_PANE=$p "$B/qd-idle-hook" prompt; check "prompt: mark removed" no "$([[ -e $QD_STATE_DIR/${p#%} ]] && echo yes || echo no)"

echo "== qd-clear"
p=$(new A); "$B/qd-clear" "$PREFIX-A" 4 2>/dev/null; rc=$?
check "A. not idle: exit 1" 1 $rc; check "A. not idle: no /clear" 0 "$(sent A '^/clear$')"

p=$(new B); mark "$p"; answer B "$p" yes & "$B/qd-clear" "$PREFIX-B" 30 >/dev/null; rc=$?; wait
check "B. full cycle: exit 0" 0 $rc; check "B. full cycle: one /clear" 1 "$(sent B '^/clear$')"
check "B. full cycle: resume message" 1 "$(sent B '^Read the handoff in')"

p=$(new C); mark "$p"; "$B/qd-clear" "$PREFIX-C" 4 2>/dev/null; rc=$?
check "C. no handoff: exit 1" 1 $rc; check "C. no handoff: no /clear" 0 "$(sent C '^/clear$')"

p=$(new D); mark "$p"; answer D "$p" no & "$B/qd-clear" "$PREFIX-D" 6 2>/dev/null; rc=$?; wait
check "D. stale mark only: exit 1" 1 $rc; check "D. stale mark only: no /clear" 0 "$(sent D '^/clear$')"

echo "== qd-ctx-hook"
ctx sE 500000 120000; echo '{"session_id":"sE"}' | env -u TMUX_PANE "$B/qd-ctx-hook"; sleep 5
check "E. outside tmux: no lock" no "$(has_lock sE)"
p=$(new F); ctx sF 50000 120000; stop_hook sF "$p"; sleep 5
check "F. under the red threshold: no lock" no "$(has_lock sF)"; check "F. no request" 0 "$(sent F '^A /clear is coming')"
p=$(new G); ctx sG 130000 120000; mark "$p"; stop_hook sG "$p"
for _ in $(seq 1 15); do [[ $(sent G '^A /clear is coming') -ge 1 ]] && break; sleep 1; done
check "G. over the red threshold: lock" yes "$(has_lock sG)"; check "G. qd-clear started: one request" 1 "$(sent G '^A /clear is coming')"
stop_hook sG "$p"; sleep 5
check "H. second Stop, same session: still one request" 1 "$(sent G '^A /clear is coming')"
answer G "$p" yes
for _ in $(seq 1 15); do [[ $(sent G '^/clear$') -ge 1 ]] && break; sleep 1; done
check "G. cycle ends with one /clear" 1 "$(sent G '^/clear$')"
p=$(new I); ctx sI 5000 120000; stop_hook sI "$p" QD_CTX_THRESHOLD=1000; sleep 5
check "I. QD_CTX_THRESHOLD overrides: lock" yes "$(has_lock sI)"
p=$(new J); ctx sJ 500000 120000; stop_hook sJ "$p" QD_AUTO_CLEAR=0; sleep 5
check "J. QD_AUTO_CLEAR=0: no lock" no "$(has_lock sJ)"
p=$(new K); stop_hook sK "$p"; sleep 5
check "K. no status line file: no lock" no "$(has_lock sK)"

sleep 1; pkill -f "$B/qd-clear $PREFIX" 2>/dev/null
for s in "${sessions[@]}"; do tmux kill-session -t "$s" 2>/dev/null; done
rm -rf "$T"
echo "== $failures failure(s)"
exit "$failures"
