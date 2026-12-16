# qd-stack

A Claude Code plugin marketplace with the pieces of Quebracho Digital's agent stack.

- `plugins/qd-base/`: what every machine shares: idle marks for sessions in tmux
  (`qd-idle-hook`), `qd-clear` to clear a session after it writes its handoff,
  and `qd-guard`, a write and staging guard each machine turns on itself.
  Its README has the details, the variables and how to test it.
- `plugins/qd-private/`: skeleton for the private pieces; empty for now.
- `machine.env.example`: the per-machine variables; copy it to `machine.env`,
  which is not committed.
- `CLAUDE.md`: instructions for agents working on this repository.

## Requirements

bash, tmux and python3 on each machine; shellcheck for development.

## Install

```
claude plugin marketplace add <path of the repository>
claude plugin install qd-base@qd-stack
```

## How to test

See "How to test" in `plugins/qd-base/README.md`: a quick run against `cat`
in tmux, and a run against a real Claude Code session.
