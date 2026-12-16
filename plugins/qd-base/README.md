# qd-base

Shared pieces of Quebracho Digital's agent stack.

| Piece | What it does |
|---|---|
| `bin/qd-idle-hook` | Hook: `stop` marks the session in this tmux pane idle, `prompt` marks it busy. Outside tmux it does nothing. Registered in `hooks/hooks.json` (Stop and UserPromptSubmit). |
| `bin/qd-clear <tmux-target> [seconds]` | Waits until the session is idle, asks it for a handoff, waits for the file and for the answer to end, sends `/clear`, then asks it to resume from the handoff. Without the handoff it does not clear and exits 1. Default timeout: 600 s per wait. |
| `bin/qd-guard` | PreToolUse hook: Write/Edit only inside `QD_ROOT`; blocks docker commands with a changing verb (up, down, restart, exec, rm…) on the compose projects listed in `QD_GUARD_PROJECTS`. **Not registered** in `hooks.json`: a machine turns it on in its own settings (below). |

The scripts run from the plugin as `${CLAUDE_PLUGIN_ROOT}/bin/...`; nothing is
copied to `~/.local/bin`. Run `qd-clear` by hand or from cron, with the path of
the installed plugin.

## How qd-clear decides the session answered

The idle mark is a file per tmux pane in `QD_STATE_DIR`. Right after sending
the handoff request, `qd-clear` removes the mark, so an old mark cannot count:
only the Stop hook of the answer sets it again. It clears when that new mark
exists and the handoff file is not empty. If `QD_NOTIFY` is set, it runs it
with the failure message; a notifier that fails does not change the exit code.

## Variables

See `machine.env.example` at the repository root. This plugin uses:

| Variable | Default | Used by |
|---|---|---|
| `QD_ROOT` | `/srv/qd` | qd-guard: the only place Write/Edit may touch |
| `QD_GUARD_PROJECTS` | `$QD_ROOT/agent/guard-projects.txt` | qd-guard: protected compose projects, one per line (project name or compose path; `#` comments). Without the file, none is protected. |
| `QD_STATE_DIR` | `~/.local/state/qd/idle` | qd-idle-hook and qd-clear: both must see the same value |
| `QD_HANDOFF_DIR` | `~/.local/state/qd/handoff` | qd-clear |
| `QD_NOTIFY` | unset | qd-clear: command run on failure, with the message as `$1` |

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

- bash and tmux (qd-clear, qd-idle-hook); python3 (qd-guard).
- Development: shellcheck, run on `bin/qd-clear` and `bin/qd-idle-hook` before each commit.

## How to test

With `cat` (no Claude Code; the test plays the hook):

```bash
export QD_STATE_DIR=$(mktemp -d) QD_HANDOFF_DIR=$(mktemp -d)
tmux new-session -d -s qdt cat
pane=$(tmux display-message -p -t qdt '#{pane_id}')
bin/qd-clear qdt 4                                   # no idle mark: exits 1, no /clear
TMUX_PANE=$pane bin/qd-idle-hook stop; bin/qd-clear qdt 4   # mark, no handoff: exits 1
# Full run: start qd-clear, then write the handoff file it names in the pane and
# run `TMUX_PANE=$pane bin/qd-idle-hook stop`; it sends /clear and exits 0.
tmux kill-session -t qdt
```

With a real session:

1. In a new tmux session, in an empty folder:
   `QD_STATE_DIR=… QD_HANDOFF_DIR=… claude --plugin-dir <repo>/plugins/qd-base --permission-mode acceptEdits`
   (the same two variables as in the shell that will run qd-clear).
2. Send any prompt. When it answers, a mark appears in `QD_STATE_DIR`; while it
   works, the mark is gone.
3. From another shell: `<repo>/plugins/qd-base/bin/qd-clear <session> 180`.
4. Check: the session writes the handoff, gets `/clear`, reads the handoff and
   carries on; qd-clear prints the handoff path and exits 0.
5. Close the session with `/exit` and delete the two folders.

## Install

```
claude plugin marketplace add <path of the repository>
claude plugin install qd-base@qd-stack
```
