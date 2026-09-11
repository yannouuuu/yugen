<div align="center">

# yugen · 幽玄

**A sober, subtle and distributable Doom Emacs configuration.**

A rose tint, careful typography, zero ornament.
The elegance of what does not show.

**English** · [Français](README.fr.md)

</div>

---

## Stack

| Area | Choice |
|---|---|
| Editor | [Doom Emacs](https://github.com/doomemacs/doomemacs) |
| LSP | **eglot** (lightweight client) — C, Python, TS/JS, PostgreSQL |
| Terminal | [ghostel](https://github.com/dakra/ghostel) (Ghostty's VT engine) |
| Git | magit + forge |
| File tree | treemacs |
| Productivity | Org — agenda (`SPC o a`), capture (`SPC X`), TODO/NEXT/WAIT |
| Java | jdtls via eglot (JDK installed by the installer) |
| Theme | delegated to Omarchy, or standalone rose-tinted theme |

## Installation

Arch / Omarchy, Debian / Ubuntu and Fedora.

```bash
git clone https://github.com/yannouuuu/yugen
cd yugen
./install.sh
```

The installer asks a single question first: **how** to install.

| Mode | What it does |
|---|---|
| **User** | everything in `~/.local`, **no sudo at all** |
| **System** | packages through `pacman` / `apt` / `dnf` (sudo required) |

Both are available as flags: `./install.sh --no-sudo` and `./install.sh --system`.

Whatever the mode, the installer:

- never deletes anything without an explicit yes — existing configurations are
  moved to a timestamped backup under `~/.local/share/yugen/backups/`;
- detects Omarchy and delegates theming to
  [omarchy-emacs](https://github.com/scottjones/omarchy-emacs),
  otherwise applies the standalone yugen theme;
- runs `doom sync` and leaves you with a clean screen.

### Interface

The installer embeds its own terminal UI — arrow keys, `j`/`k`, digits, Enter,
animated spinners, framed panels — written in pure bash. **It has no
dependency: gum is not required.** gum remains available as an optional skin
(`--ui=gum`), and `--ui=plain` produces line-by-line output for logs or CI.

### No sudo? Use the user mode

```bash
./install.sh --no-sudo
```

Everything stays inside your home directory:

- Doom in `~/.config/emacs`, configuration symlinked to `~/.config/doom`;
- `ripgrep` and `fd` as static binaries in `~/.local/bin`;
- LSP servers (`pyright`, `typescript-language-server`) installed with
  `npm --prefix ~/.local/share/npm`, then linked into `~/.local/bin`;
- `sqls` (PostgreSQL LSP) compiled with `go install` when Go is available;
- JetBrainsMono Nerd Font downloaded into `~/.local/share/fonts`;
- `~/.local/bin` appended to your shell rc files (once, idempotently).

`doom/config.el` adds `~/.local/bin` and `~/.local/share/npm/bin` to
`exec-path`, so eglot finds those servers even before the shell reloads.

Anything that genuinely requires an administrator — Emacs itself, a C compiler,
Node.js — is reported with the exact command to hand to your admin. If Emacs is
missing, `doom sync` is simply deferred until you have it.

### Options

| Flag | Effect |
|---|---|
| `--no-sudo`, `--user` | user-only installation, no privileges |
| `--system` | installation through the package manager |
| `--ui=tui\|gum\|plain` | interface (default: `tui`) |
| `--gum` / `--no-gum` | shortcuts for `--ui=gum` / `--ui=plain` |
| `-y`, `--yes` | accept every default, ask nothing |
| `--check` | environment diagnostic — installs nothing |
| `--skip-sync` | do not run `doom sync` |
| `--no-download` | forbid every download (font, binaries, npm) |
| `-h`, `--help` | usage |

## Layout

```
yugen/
├── install.sh        # installer — built-in TUI, gum optional
├── doom/             # symlinked to ~/.config/doom
│   ├── init.el       # modules
│   ├── packages.el   # extra packages
│   └── config.el     # conditional UI, ghostel, eglot
└── omarchy/          # omarchy-emacs integration notes
```

## License

MIT — see [LICENSE](LICENSE).
