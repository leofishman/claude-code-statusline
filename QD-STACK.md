# qd-stack

Marketplace de plugins de Claude Code con las piezas del stack de agentes
de Quebracho Digital.

- `plugins/qd-base/`: lo compartido por todas las máquinas (traspaso y `/clear`
  en tmux, marcas de quieta, guard de escritura y staging).
- `plugins/qd-private/`: esqueleto para lo privado.
- `machine.env.example`: las variables de cada máquina; se copia a
  `machine.env`, que no se commitea.

Instalar desde un clon local:

    claude plugin marketplace add <ruta del clon>
    claude plugin install qd-base@qd-stack
