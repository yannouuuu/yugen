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
| LSP | **eglot** (lightweight client) — C, Python, TS/JS, Java, PostgreSQL |
| Terminal | [ghostel](https://github.com/dakra/ghostel) (Ghostty's VT engine) |
| Git | magit + forge |
| File tree | treemacs |
| Productivity | Org — agenda (`SPC o a`), capture (`SPC X`), TODO/NEXT/WAIT |
| Java | jdtls via eglot (JDK installed by the installer; jdtls via AUR on Arch) |
| Theme | delegated to Omarchy, or standalone rose-tinted theme |

## Installation

Arch / Omarchy, Debian / Ubuntu and Fedora. One command, no clone needed:

```bash
curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash
```

The script is a single file: it downloads yugen into `~/.local/share/yugen/repo`
(kept up to date on each run), then starts the installer. Options go after
`-s --`:

```bash
curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash -s -- --no-sudo
```

To hack on the configuration, clone the repository and run the same script from
it:

```bash
git clone https://github.com/yannouuuu/yugen
cd yugen
./install.sh
```

The installer first asks **how** to install, then how to handle the theme
when relevant. GNU Emacs ≥ 29.1 is required; system mode installs it if
missing, while user mode reports it.

| Mode | What it does |
|---|---|
| **User** | everything in your home directory (`~/.config`, `~/.local`, `~/org`), **no sudo at all** |
| **System** | packages through `pacman` / `apt` / `dnf` (sudo required; run the installer as your user, it calls sudo itself) |

Both are available as flags: `./install.sh --no-sudo` and `./install.sh --system`.

Whatever the mode, the installer:

- never deletes anything without an explicit yes — existing configurations are
  moved to a timestamped backup under `~/.local/share/yugen/backups/`;
- detects Omarchy and runs `omarchy-emacs-setup` when the package is
  available, otherwise applies the standalone yugen theme; if the
  integration is missing, the standalone theme is used as a fallback;
- runs `doom sync` and leaves you with a clean screen.

### Interface

The default interface is a full-screen wizard built with
[OpenTUI](https://opentui.com/) (`tui/`, TypeScript). It walks through five
steps — environment, install mode, theme, **packages**, summary — then shows
the installation as a live list of steps with its warnings, and ends with a
recap. Nothing is dumped raw in the terminal; logs stay in a directory that is
shown at the end.

The **packages** step lists what the installer can set up (base tools, Emacs,
each language server, the font, formatters) with its current status — already
installed, to install, or root required — and lets you tick exactly what you
want with `space` (`a` selects all, `n` none). Required items stay checked.

OpenTUI needs Bun ≥ 1.3.14 or Node.js ≥ 26.4. On a machine without either, the
installer offers to download Bun into `~/.local/share/yugen` (no sudo, about
45 MB). If you decline, or pass `--no-download`, the built-in pure-bash
interface takes over with the same questions, so `install.sh` runs on any PC.
`--ui=gum` keeps the original gum skin and `--ui=plain` produces line-by-line
output for logs or CI.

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
- `~/.local/bin` appended to your bash, zsh or fish rc files (once, idempotently).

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
| `--ui=opentui\|tui\|gum\|plain` | interface: OpenTUI wizard, pure-bash TUI, gum, or plain lines (default: OpenTUI when a runtime is available, else `tui`) |
| `--gum` / `--no-gum` | shortcuts for `--ui=gum` / `--ui=plain` |
| `-y`, `--yes` | answer yes to every question (user mode by default; use `--system` to force system) |
| `--check` | environment diagnostic — installs nothing |
| `--skip-sync` | do not run `doom sync` |
| `--no-download` | forbid every download (font, binaries, npm) |
| `-h`, `--help` | usage |

## Layout

```
yugen/
├── install.sh        # installer — questions, packages, installation
├── tui/              # OpenTUI wizard (TypeScript, @opentui/core)
│   ├── src/          # screens, progress, protocol with install.sh
│   └── test/         # in-memory rendering tests (bun test)
├── doom/             # symlinked to ~/.config/doom
│   ├── init.el       # modules
│   ├── packages.el   # extra packages
│   └── config.el     # conditional UI, ghostel, eglot
└── omarchy/          # omarchy-emacs integration notes
```

## License

MIT — see [LICENSE](LICENSE).
