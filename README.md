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

The installer (gum):

- installs dependencies (packages, LSP servers, Nerd Fonts) ;
- offers a timestamped backup of existing configurations ;
- detects Omarchy and delegates theming to
  [omarchy-emacs](https://github.com/scottjones/omarchy-emacs),
  otherwise applies the standalone yugen theme ;
- runs `doom sync` and leaves you with a clean screen.

## Layout

```
yugen/
├── install.sh        # interactive installer (gum)
├── doom/             # symlinked to ~/.config/doom
│   ├── init.el       # modules
│   ├── packages.el   # extra packages
│   └── config.el     # conditional UI, ghostel, eglot
└── omarchy/          # omarchy-emacs integration notes
```

## License

MIT — see [LICENSE](LICENSE).
