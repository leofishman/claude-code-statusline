#!/bin/sh
# Statusline para Claude Code (se ejecuta localmente, NO consume tokens del plan).
# Muestra: carpeta · modelo/esfuerzo · uso del contexto · coste · uso del plan (5h / 7d).
# Usa python3 (/usr/bin/python3) para parsear el JSON de stdin de forma robusta.
input=$(cat)
CLAUDE_STATUSLINE_JSON="$input" /usr/bin/python3 - <<'PY'
import sys, json, time, os

try:
    d = json.loads(os.environ.get("CLAUDE_STATUSLINE_JSON", "") or "{}")
except Exception:
    d = {}

# --- colores ANSI ---
RESET = "\033[0m"
BLUE  = "\033[01;34m"
CYAN  = "\033[0;36m"
DIM   = "\033[02;37m"
def by_pct(p):
    # verde < 50, amarillo < 80, rojo >= 80
    if p is None:   return "\033[0;37m"
    if p < 50:      return "\033[0;32m"
    if p < 80:      return "\033[0;33m"
    return "\033[0;31m"

# Umbrales de "dumb zone" en TOKENS ABSOLUTOS, por modelo.
# La degradación depende de los tokens reales, no del % de ventana; los modelos
# más capaces aguantan algo más de contexto antes de despistarse. Se matchea por
# substring del model.id (p. ej. "claude-opus-4-8" → "opus"). Fable incluido para
# cuando vuelva a estar disponible.
CTX_THRESHOLDS = (
    # (substring de model.id, amarillo, rojo)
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
    # verde < amarillo, amarillo < rojo, rojo por encima
    if used_tok is None:   return "\033[0;37m"
    if used_tok < yellow:  return "\033[0;32m"
    if used_tok < red:     return "\033[0;33m"
    return "\033[0;31m"

def ctx_bar(p, color, width=10):
    # la barra se llena según el % de ventana; el color lo pasa quien la llama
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
        return "ya"
    h, m = delta // 3600, (delta % 3600) // 60
    return f"{h}h{m:02d}m" if h else f"{m}m"

parts = []

# --- carpeta (cwd con ~, acortada si es muy larga) ---
cwd = d.get("cwd") or d.get("workspace", {}).get("current_dir") or os.getcwd()
home = os.path.expanduser("~")
if cwd.startswith(home):
    cwd = "~" + cwd[len(home):]
if len(cwd) > 28:
    segs = cwd.split("/")
    cwd = "…/" + "/".join(segs[-2:]) if len(segs) > 2 else cwd
parts.append(f"{BLUE}{cwd}{RESET}")

# --- modelo · esfuerzo (+ ⚡ si fast mode) ---
model = (d.get("model") or {}).get("display_name")
if model:
    effort = (d.get("effort") or {}).get("level")
    tag = model + (f"·{effort}" if effort else "")
    if d.get("fast_mode"):
        tag += "⚡"
    parts.append(f"{CYAN}{tag}{RESET}")

# --- uso de contexto (color por tokens absolutos, umbral según modelo) ---
cw = d.get("context_window") or {}
pct = cw.get("used_percentage")
size = cw.get("context_window_size")
if pct is not None:
    used_tok = (pct / 100.0) * size if size else None
    yellow, red = ctx_thresholds((d.get("model") or {}).get("id"))
    col = ctx_color(used_tok, yellow, red)
    tok_str = f" {human(used_tok)}/{human(size)}" if used_tok is not None else ""
    parts.append(f"{DIM}ctx{RESET} {ctx_bar(pct, col)} {col}{pct:.0f}%{RESET}{DIM}{tok_str}{RESET}")

# --- coste de la sesión (+ líneas añadidas/borradas) ---
cost_d = d.get("cost") or {}
cost = cost_d.get("total_cost_usd")
if cost is not None:
    seg = f"${cost:.2f}"
    added = cost_d.get("total_lines_added") or 0
    removed = cost_d.get("total_lines_removed") or 0
    if added or removed:
        seg += f" +{added}/-{removed}"
    parts.append(f"{DIM}{seg}{RESET}")

# --- uso del plan (rate limits) ---
rl = d.get("rate_limits") or {}
plan_bits = []
for key, label in (("five_hour", "5h"), ("seven_day", "7d")):
    w = rl.get(key) or {}
    wp = w.get("used_percentage")
    if wp is None:
        continue
    r = reset_in(w.get("resets_at"))
    r = f"↻{r}" if r else ""
    plan_bits.append(f"{by_pct(wp)}{label} {wp:.0f}%{r}{RESET}")
if plan_bits:
    parts.append(" ".join(plan_bits))

sys.stdout.write(f" {DIM}│{RESET} ".join(parts))
PY
