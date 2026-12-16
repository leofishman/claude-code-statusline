# qd-base

Shared pieces of Quebracho Digital's agent stack.

| Piece | What it does |
|---|---|
| `bin/qd-idle-hook` | Hook: `stop` marks the session in this tmux pane idle, `prompt` marks it busy. Outside tmux it does nothing. Registered in `hooks/hooks.json` (Stop and UserPromptSubmit). |
| `bin/qd-clear <tmux-target> [seconds]` | Waits until the session is idle, asks it for a handoff, waits for the file and for the answer to end, sends `/clear`, then asks it to resume from the handoff. Without the handoff it does not clear and exits 1. Default timeout: 600 s per wait. |
| `bin/qd-ctx-hook` | Stop hook: when the session's context reaches the status line's red threshold, starts `qd-clear` for its tmux pane, once per session. Registered in `hooks/hooks.json`. |
| `bin/qd-guard` | PreToolUse hook: Write/Edit only inside `QD_ROOT`; blocks docker commands with a changing verb (up, down, restart, exec, rm…) on the compose projects listed in `QD_GUARD_PROJECTS`. **Not registered** in `hooks.json`: a machine turns it on in its own settings (below). |
| `tests/run.sh` | Tests for the three tmux pieces, against `cat` sessions. |

The scripts run from the plugin as `${CLAUDE_PLUGIN_ROOT}/bin/...`; nothing is
copied to `~/.local/bin`. `qd-clear` can also be run by hand, with the path of
the installed plugin.

## How qd-clear decides the session answered

The idle mark is a file per tmux pane in `QD_STATE_DIR`. Right after sending
the handoff request, `qd-clear` removes the mark, so an old mark cannot count:
only the Stop hook of the answer sets it again. It clears when that new mark
exists and the handoff file is not empty. If `QD_NOTIFY` is set, it runs it
with the failure message; a notifier that fails does not change the exit code.

## Automatic clear: qd-ctx-hook and the status line

No cron: Claude Code starts the clear itself.

1. The status line of claude-code-statusline (`statusline.sh`, at the root of
   the repository that publishes this marketplace) already colours the context by absolute tokens,
   with a red threshold per model (e.g. 300k for Opus, 120k for Haiku). Inside
   tmux it also writes `QD_CTX_DIR/<session_id>.json` with the tokens in
   context and that red threshold.
2. On every Stop, `qd-ctx-hook` starts a detached check and returns at once.
   At Stop, neither the hook's input nor the transcript has the final answer's
   token count yet, so the check waits (up to `QD_CTX_WAIT` seconds) for the
   status line to rewrite the file, then compares.
3. At or over the threshold it takes a lock for the session
   (`QD_STATE_DIR/clear-<session_id>`) and runs `qd-clear` for the pane, which
   waits for the session to be idle. Later Stops of the same session find the
   lock and do nothing. `/clear` starts a new session id, which starts with no
   lock, so the next session can be cleared again when it grows.
4. The cycle's output goes to `QD_HANDOFF_DIR/qd-clear-<session_id>.log`.

It needs the status line configured as Claude Code's `statusLine` on the
machine; without its file, the hook does nothing. Files older than 7 days are
pruned from the state folders.

## Variables

See `machine.env.example` at the repository root. This plugin uses:

| Variable | Default | Used by |
|---|---|---|
| `QD_ROOT` | `/srv/qd` | qd-guard: the only place Write/Edit may touch |
| `QD_GUARD_PROJECTS` | `$QD_ROOT/agent/guard-projects.txt` | qd-guard: protected compose projects, one per line (project name or compose path; `#` comments). Without the file, none is protected. |
| `QD_STATE_DIR` | `~/.local/state/qd/idle` | qd-idle-hook, qd-clear, qd-ctx-hook: all must see the same value |
| `QD_HANDOFF_DIR` | `~/.local/state/qd/handoff` | qd-clear, qd-ctx-hook (cycle logs) |
| `QD_NOTIFY` | unset | qd-clear: command run on failure, with the message as `$1` |
| `QD_CTX_DIR` | `~/.local/state/qd/ctx` | statusline.sh writes, qd-ctx-hook reads |
| `QD_CTX_THRESHOLD` | the status line's red threshold | qd-ctx-hook: tokens that start the clear |
| `QD_AUTO_CLEAR` | `1` | qd-ctx-hook: `0` turns the automatic clear off |
| `QD_CTX_WAIT` | `20` | qd-ctx-hook: seconds to wait for the status line after a Stop |
| `QD_CTX_DEBUG` | unset | qd-ctx-hook: `1` logs each check to `QD_CTX_DIR/debug.log` |

Claude Code passes its environment to hooks and to the status line, so set
these where the `claude` process starts (e.g. `tmux new-session -e VAR=…`).

## Turning qd-guard on for one machine

In the agent directory's `.claude/settings.json`:

```json
{
  "hooks": {
    "PreToolUse": [{
      "matcher": "Write|Edit|MultiEdit|NotebookEdit|Bash",
      "hooks": [{ "type": "command", "command": "<plugin path>/bin/qd-guard", "timeout": 10 }]
    }]
  }
}
```

The guard stops Write and Edit; it does not see what a Bash command writes on its own.

## Requirements

- bash, tmux and python3.
- For the automatic clear: `statusline.sh` from this repository as the
  `statusLine` in Claude Code's settings.
- Development: shellcheck on `bin/qd-clear`, `bin/qd-idle-hook` and
  `tests/run.sh` before each commit.

## How to test

Against `cat` sessions (about a minute; prints PASS/FAIL per check):

```bash
plugins/qd-base/tests/run.sh
```

Against a real Claude Code session, with a low threshold:

1. Make an empty folder with a long text file in it (e.g. 70 KB, about 20k
   tokens), and pick a threshold a bit over a fresh session's context (a fresh
   session is about 34k tokens with Haiku; 45000 works).
2. Start a session in tmux, in that folder:
   ```bash
   tmux new-session -d -s qdreal -e QD_STATE_DIR=… -e QD_HANDOFF_DIR=… -e QD_CTX_DIR=… \
     -e QD_CTX_THRESHOLD=45000 -e QD_CTX_DEBUG=1 \
     "claude --plugin-dir <repo>/plugins/qd-base --permission-mode acceptEdits --model haiku \
       --settings '{\"statusLine\":{\"type\":\"command\",\"command\":\"<repo>/statusline.sh\"}}'"
   ```
3. Send a short prompt: the context stays under the threshold, nothing happens.
4. Ask it to read the long file: on that turn's Stop the check sees the context
   over the threshold and starts qd-clear. The session writes the handoff, gets
   `/clear`, reads the handoff and carries on, now with a new session id under
   the threshold. `QD_CTX_DIR/debug.log` and `QD_HANDOFF_DIR/qd-clear-*.log`
   show each step.
5. Close the session with `/exit` and delete the folders.

To run qd-clear by hand on a session instead: `<repo>/plugins/qd-base/bin/qd-clear <session> 180`.

## Install

```
claude plugin marketplace add <path of the repository>
claude plugin install qd-base@qd-stack
```
