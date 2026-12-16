# qd-base

Piezas compartidas del stack de agentes de Quebracho Digital.

| Pieza | Qué hace |
|---|---|
| `bin/qd-idle-hook` | Hook: `stop` marca quieta la sesión de este pane de tmux, `prompt` la marca ocupada. Fuera de tmux no hace nada. Registrado en `hooks/hooks.json` (Stop y UserPromptSubmit). |
| `bin/qd-clear <destino-tmux> [segundos]` | Espera a que la sesión esté quieta, le pide un traspaso, espera el archivo, manda `/clear` y le pide seguir desde el traspaso. Si el traspaso no llega, no limpia y sale con error. |
| `bin/qd-guard` | Hook PreToolUse: Write/Edit solo dentro de `QD_ROOT`; bloquea docker con verbos que cambian algo sobre los proyectos de `QD_GUARD_PROJECTS`. **No está registrado** en `hooks.json`, para no frenar sesiones de otras máquinas: cada máquina lo activa en su `settings.json` (abajo). |

Los scripts se usan desde el plugin con `${CLAUDE_PLUGIN_ROOT}/bin/...`; no hace
falta copiarlos a `~/.local/bin`. `qd-clear` se corre a mano o desde cron,
con la ruta del plugin instalado.

## Variables

Ver `machine.env.example` en la raíz del repo. Las que usa este plugin:
`QD_ROOT`, `QD_GUARD_PROJECTS`, `QD_HANDOFF_DIR`, `QD_STATE_DIR`, `QD_NOTIFY`.
`qd-idle-hook` y `qd-clear` tienen que ver el mismo `QD_STATE_DIR`.

## Activar el guard en una máquina

En el `.claude/settings.json` del directorio del agente:

```json
"PreToolUse": [{ "matcher": "Write|Edit|MultiEdit|NotebookEdit|Bash",
  "hooks": [{ "type": "command", "command": "<ruta del plugin>/bin/qd-guard", "timeout": 10 }] }]
```

El guard frena Write y Edit, no lo que un comando de Bash escriba por su cuenta.
