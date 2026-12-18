#!/bin/sh
# Claude Code statusline (runs locally, does NOT consume plan tokens).
# Displays: host · folder · model/effort · context usage · cost · plan usage (5h / 7d).
# Uses python3 (/usr/bin/python3) to robustly parse the JSON from stdin.
input=$(cat)
CLAUDE_STATUSLINE_JSON="$input" /usr/bin/python3 - <<'PY'
import sys, json, time, os

try:
    d = json.loads(os.environ.get("CLAUDE_STATUSLINE_JSON", "") or "{}")
except Exception:
    d = {}

# --- ANSI colors ---
RESET = "\033[0m"
BLUE  = "\033[01;34m"
CYAN  = "\033[0;36m"
DIM   = "\033[02;37m"
def by_pct(p):
    # green < 50, yellow < 80, red >= 80
    if p is None:   return "\033[0;37m"
    if p < 50:      return "\033[0;32m"
    if p < 80:      return "\033[0;33m"
    return "\033[0;31m"

# "Dumb zone" thresholds in ABSOLUTE TOKENS, per model.
# Degradation depends on actual token count, not window %; more capable models
# tolerate slightly more context before getting confused. Matched by
# model.id substring (e.g. "claude-opus-4-8" → "opus"). Fable included for
# when it becomes available again.
CTX_THRESHOLDS = (
    # (model.id substring, yellow, red)
    ("fable",  150_000, 350_000),
    ("opus",   150_000, 300_000),
    ("sonnet", 120_000, 250_000),
    ("haiku",   60_000, 120_000),
)
CTX_DEFAULT = (100_000, 200_000)

def ctx_thresholds(model_id):
    mid = (model_id or "").lower()
    for key, y, r in CTX_THRESHOLDS:
        if key in mid:
            return y, r
    return CTX_DEFAULT

def ctx_color(used_tok, yellow, red):
    # green < yellow, yellow < red, red above
    if used_tok is None:   return "\033[0;37m"
    if used_tok < yellow:  return "\033[0;32m"
    if used_tok < red:     return "\033[0;33m"
    return "\033[0;31m"

def ctx_bar(p, color, width=10):
    # bar fills based on window %; color is passed by the caller
    p = max(0.0, min(100.0, float(p)))
    eighths = round(p / 100.0 * width * 8)
    full, rem = eighths // 8, eighths % 8
    filled = "█" * full
    if rem and full < width:
        filled += " ▏▎▍▌▋▊▉"[rem]
    empty = "░" * (width - len(filled))
    return f"{color}{filled}{DIM}{empty}{RESET}"

def human(n):
    try:
        n = float(n)
    except (TypeError, ValueError):
        return "?"
    if n >= 1_000_000:
        return f"{n/1_000_000:.1f}M".replace(".0M", "M")
    if n >= 1_000:
        return f"{n/1_000:.0f}k"
    return f"{n:.0f}"

def reset_in(ts):
    if not ts:
        return ""
    delta = int(ts) - int(time.time())
    if delta <= 0:
        return "done"
    h, m = delta // 3600, (delta % 3600) // 60
    return f"{h}h{m:02d}m" if h else f"{m}m"

parts = []

# --- host (+ roles): which machine this session runs on ---
# QD_HOST_LABEL overrides the short hostname; QD_HOST_COLOR picks its color
# (red, green, yellow, blue, magenta, cyan, white, gray, or a raw SGR such as
# 1;31; brightblack is the gray tmux also understands for the pane border),
# so each machine can be told apart at a glance. QD_ROLE is shown after it.
COLORS = {"red": "1;31", "green": "1;32", "yellow": "1;33", "blue": "1;34",
          "magenta": "1;35", "cyan": "1;36", "white": "1;37",
          "gray": "1;90", "grey": "1;90", "brightblack": "1;90"}
host = os.environ.get("QD_HOST_LABEL") or os.uname().nodename.split(".")[0]
hc = os.environ.get("QD_HOST_COLOR", "magenta").strip().lower()
hc = COLORS.get(hc, hc if hc.replace(";", "").isdigit() else "1;35")
role = os.environ.get("QD_ROLE", "").strip()
parts.append(f"\033[{hc}m{host}{RESET}" + (f"{DIM}[{role}]{RESET}" if role else ""))

# --- folder (cwd with ~, shortened if too long) ---
cwd = d.get("cwd") or d.get("workspace", {}).get("current_dir") or os.getcwd()
home = os.path.expanduser("~")
if cwd == home or cwd.startswith(home + "/"):
    cwd = "~" + cwd[len(home):]
if len(cwd) > 28:
    segs = cwd.split("/")
    cwd = "…/" + "/".join(segs[-2:]) if len(segs) > 2 else cwd
# git branch (+ * if the tree has uncommitted changes)
try:
    import subprocess
    cdir = d.get("cwd") or d.get("workspace", {}).get("current_dir") or os.getcwd()
    br = subprocess.run(["git", "-C", cdir, "branch", "--show-current"], capture_output=True, text=True, timeout=1).stdout.strip()
    if br:
        dirty = subprocess.run(["git", "-C", cdir, "status", "--porcelain", "-uno"], capture_output=True, text=True, timeout=1).stdout.strip()
        cwd += f" {CYAN}{br}{'*' if dirty else ''}"
except Exception:
    pass
parts.append(f"{BLUE}{cwd}{RESET}")

# --- model · effort (+ ⚡ if fast mode) ---
model = (d.get("model") or {}).get("display_name")
if model:
    effort = (d.get("effort") or {}).get("level")
    tag = model + (f"·{effort}" if effort else "")
    if d.get("fast_mode"):
        tag += "⚡"
    parts.append(f"{CYAN}{tag}{RESET}")

# --- context usage (color by absolute tokens, threshold per model) ---
cw = d.get("context_window") or {}
pct = cw.get("used_percentage")
size = cw.get("context_window_size")
if pct is not None:
    # Real tokens from current_usage: context_window_size may not match the
    # window used_percentage is computed over (seen 2026-12: size=1M while the
    # % was over 400k, so the bar showed 160k instead of 64k).
    cu = cw.get("current_usage") or {}
    real = sum(cu.get(k) or 0 for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
    if real and pct:
        size = real * 100.0 / pct  # window implied by the %
    used_tok = real if real else ((pct / 100.0) * size if size else None)
    yellow, red = ctx_thresholds((d.get("model") or {}).get("id"))
    col = ctx_color(used_tok, yellow, red)
    tok_str = f" {human(used_tok)}/{human(size)}" if used_tok is not None else ""
    parts.append(f"{DIM}ctx{RESET} {ctx_bar(pct, col)} {col}{pct:.0f}%{RESET}{DIM}{tok_str}{RESET}")
    # Optional export for qd-stack's qd-ctx-hook: when QD_CTX_DIR is set and the
    # session runs in tmux, leave this session's context and red threshold there,
    # so a Stop hook can clear the session past it. Off unless QD_CTX_DIR is set.
    cdir = os.environ.get("QD_CTX_DIR")
    sid = "".join(c for c in str(d.get("session_id") or "") if c.isalnum() or c in "-_")
    if cdir and os.environ.get("TMUX_PANE") and sid and used_tok is not None:
        try:
            os.makedirs(cdir, exist_ok=True)
            tmp = os.path.join(cdir, f".{sid}.tmp")
            with open(tmp, "w") as f:
                json.dump({"session_id": sid, "pane": os.environ["TMUX_PANE"],
                           "used_tokens": int(used_tok), "red_tokens": red,
                           "used_percentage": pct, "model": (d.get("model") or {}).get("id"),
                           "at": int(time.time())}, f)
            os.replace(tmp, os.path.join(cdir, sid + ".json"))
        except Exception:
            pass

# --- session cost (+ lines added/removed) ---
cost_d = d.get("cost") or {}
cost = cost_d.get("total_cost_usd")
if cost is not None:
    seg = f"${cost:.2f}"
    added = cost_d.get("total_lines_added") or 0
    removed = cost_d.get("total_lines_removed") or 0
    if added or removed:
        seg += f" +{added}/-{removed}"
    parts.append(f"{DIM}{seg}{RESET}")

# --- plan usage (rate limits) ---
rl = d.get("rate_limits") or {}
plan_bits = []
for key, label in (("five_hour", "5h"), ("seven_day", "7d")):
    w = rl.get(key) or {}
    wp = w.get("used_percentage")
    if wp is None:
        continue
    ts = w.get("resets_at")
    r = ""
    if ts:
        delta = int(ts) - int(time.time())
        lt = time.localtime(int(ts))
        if delta <= 0:
            r = "done"
        else:
            # countdown plus the local clock time of the reset
            r = f"{reset_in(ts)} ({time.strftime('%H:%M', lt)})"
    if key == "seven_day":
        # the weekly reset is always the same day and time: show how much of
        # the week is used instead, as a bar like the context one
        plan_bits.append(f"{label} {ctx_bar(wp, by_pct(wp))} {by_pct(wp)}{wp:.0f}%{RESET}")
        continue
    seg = f"{label} {wp:.0f}%"
    if r:
        seg += f" {DIM}↻ {r}{RESET}"
    plan_bits.append(f"{by_pct(wp)}{seg}{RESET}")
if plan_bits:
    parts.extend(plan_bits)

sys.stdout.write(f" {DIM}│{RESET} ".join(parts))
PY
