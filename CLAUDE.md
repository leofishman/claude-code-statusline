# Working on qd-stack

Hablale a Leo en castellano; código, comentarios, commits y docs en inglés.

- Before each commit: shellcheck on `plugins/qd-base/bin/qd-clear`,
  `bin/qd-idle-hook` and `tests/run.sh`; `claude plugin validate .`; and
  `plugins/qd-base/tests/run.sh`.
- For changes to the automatic clear, also run the real-session test in
  "How to test" in `plugins/qd-base/README.md`.
- No real IPs, hostnames, home paths or keys: the repository may be public.
  Use `example.org` and placeholders.
- Push only with Leo's OK, and never to `main` without his review.
