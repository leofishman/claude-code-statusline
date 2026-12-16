# qd-stack

A Claude Code plugin marketplace with the pieces of Quebracho Digital's agent stack.

- `plugins/qd-base/`: what every machine shares: idle marks for sessions in tmux
  (`qd-idle-hook`), `qd-clear` to clear a session after it writes its handoff,
  `qd-ctx-hook` to start it when the context passes the status line's threshold,
  and `qd-guard`, a write and staging guard each machine turns on itself.
  Its README has the details, the variables and how to test it.
- `plugins/qd-private/`: skeleton for the private pieces; empty for now.
- `machine.env.example`: the per-machine variables; copy it to `machine.env`,
  which is not committed.
- `CLAUDE.md`: instructions for agents working on this repository.

## How it works

Each machine that runs agents (a staging server, a laptop, a CI box) installs
the same marketplace and keeps its own `machine.env`. The plugin brings the
hooks; the machine decides what is optional.

```mermaid
flowchart LR
  subgraph config["Set per machine"]
    env["machine.env<br/>QD_ROLE e.g. staging,llm<br/>QD_ROOT, QD_STATE_DIR,<br/>QD_HANDOFF_DIR, QD_CTX_DIR,<br/>QD_LLM_URL, QD_WDD_URL"]
    settings["The machine's own<br/>.claude/settings.json"]
  end
  subgraph base["Plugin qd-base"]
    idle["qd-idle-hook<br/>always on: in hooks.json"]
    ctxhook["qd-ctx-hook<br/>always on: in hooks.json"]
    clear["qd-clear<br/>started by qd-ctx-hook,<br/>or run by hand"]
    guard["qd-guard<br/>optional: off until a machine turns it on"]
  end
  subgraph run["At run time"]
    claude["Claude Code session<br/>inside tmux"]
    status["statusline.sh<br/>(the status line)"]
    ctxfile[("Context file<br/>tokens + red threshold")]
    marks[("Idle mark<br/>one file per tmux pane")]
    handoffs[("Handoff file")]
  end

  env -. "variables" .-> base
  settings -. "statusLine" .-> status
  settings -. "turns on" .-> guard
  claude -- "renders" --> status
  status -- "writes" --> ctxfile
  claude -- "Stop / UserPromptSubmit" --> idle
  idle -- "creates / deletes" --> marks
  claude -- "Stop" --> ctxhook
  ctxhook -- "reads" --> ctxfile
  ctxhook -- "over the threshold:<br/>starts, once per session" --> clear
  clear -- "checks" --> marks
  clear -- "asks for a handoff, then /clear" --> claude
  claude -- "writes" --> handoffs
  clear -- "waits for" --> handoffs
  guard -. "PreToolUse: allow or block" .-> claude
```

- **`qd-idle-hook`** keeps one mark per tmux pane: present while the session
  waits for input, absent while it works. Claude Code runs it on every Stop and
  UserPromptSubmit once the plugin is installed. Outside tmux it does nothing.
- **`qd-clear`** clears a session's context without losing its thread: the
  session writes a handoff first, and reads it back after `/clear`.
- **`qd-ctx-hook`** makes that automatic, with no cron. The status line already
  knows the context size and a red threshold per model; inside tmux it leaves
  them in a small file per session. On each Stop the hook checks that file
  (after the status line has updated it) and, past the threshold, starts
  `qd-clear` once for that session. `/clear` opens a new session, which starts
  small, so the cycle does not repeat until the context grows again.
- **`qd-guard`**, when a machine turns it on, lets Write and Edit touch only
  `QD_ROOT`, and stops docker commands that would change a protected compose
  project (the list is in `QD_GUARD_PROJECTS`). It is off by default so that
  installing the plugin never restricts a developer's own machine.
- **`QD_ROLE`, `QD_LLM_URL` and `QD_WDD_URL`** describe the machine (its roles,
  its local model, its wdd for memory). No script reads them yet; they are
  there for the pieces that come next.

### The qd-clear cycle and its safe cut

```mermaid
sequenceDiagram
  participant Op as qd-ctx-hook or operator
  participant QC as qd-clear
  participant S as Claude Code session
  participant M as Idle mark
  participant H as Handoff file

  Op->>QC: started by qd-ctx-hook (or by hand)
  QC->>M: wait until the mark exists (session idle)
  Note over QC,M: never cuts a turn in half.<br/>Not idle in time: exit 1, nothing sent
  QC->>S: "A /clear is coming. Write the handoff to FILE"
  QC->>M: delete the mark (an old mark must not count)
  S->>H: writes the handoff
  S->>M: Stop hook creates a new mark
  QC->>H: wait until the file exists and is not empty
  QC->>M: and the new mark exists
  Note over QC,H: either missing in time: exit 1,<br/>no /clear, QD_NOTIFY is told
  QC->>S: /clear
  QC->>S: "Read the handoff in FILE and carry on"
  QC->>Op: prints the handoff path, exit 0
```

The cut is safe because `/clear` is only sent when two things are true: the
handoff file has content, and the session finished the turn in which it wrote
it. If either is missing when the time is up, the session keeps its context.

## Requirements

bash, tmux and python3 on each machine; for the automatic clear, `statusline.sh`
(claude-code-statusline) as Claude Code's status line; shellcheck for development.

## Install

```
claude plugin marketplace add <path of the repository>
claude plugin install qd-base@qd-stack
```

## How to test

`plugins/qd-base/tests/run.sh` runs the checks against `cat` sessions in tmux.
"How to test" in `plugins/qd-base/README.md` adds a run against a real Claude
Code session with a low threshold.
