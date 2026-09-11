<div align="center">

# yugen · 幽玄

**Une configuration Doom Emacs sobre, subtile et distribuable.**

Un filtre rosé, une typographie soignée, zéro fioriture.
L'élégance de ce qui ne se montre pas.

[English](README.md) · **Français**

</div>

---

## Stack

| Domaine | Choix |
|---|---|
| Éditeur | [Doom Emacs](https://github.com/doomemacs/doomemacs) |
| LSP | **eglot** (client léger) — C, Python, TS/JS, PostgreSQL |
| Terminal | [ghostel](https://github.com/dakra/ghostel) (moteur VT de Ghostty) |
| Git | magit + forge |
| Arborescence | treemacs |
| Productivité | Org — agenda (`SPC o a`), captures (`SPC X`), TODO/NEXT/WAIT |
| Java | jdtls via eglot (JDK installé par l'installeur) |
| Thème | délégué à Omarchy, ou filtre rosé autonome |

## Installation

Arch / Omarchy, Debian / Ubuntu et Fedora.

```bash
git clone https://github.com/yannouuuu/yugen
cd yugen
./install.sh
```

L'installeur pose d'abord une seule question : **comment** installer.

| Mode | Ce qu'il fait |
|---|---|
| **Utilisateur** | tout dans `~/.local`, **aucun sudo** |
| **Système** | paquets via `pacman` / `apt` / `dnf` (sudo requis) |

Les deux sont accessibles en option : `./install.sh --no-sudo` et
`./install.sh --system`.

Quel que soit le mode, l'installeur :

- ne supprime jamais rien sans un accord explicite — les configurations
  existantes sont déplacées vers une sauvegarde horodatée sous
  `~/.local/share/yugen/backups/` ;
- détecte Omarchy et délègue le thème à
  [omarchy-emacs](https://github.com/scottjones/omarchy-emacs),
  sinon applique le thème autonome yugen ;
- exécute `doom sync` et vous laisse devant un écran propre.

### Interface

L'installeur embarque sa propre interface terminal — flèches, `j`/`k`,
chiffres, Entrée, indicateurs animés, encadrés — écrite en bash pur.
**Aucune dépendance : gum n'est pas nécessaire.** gum reste utilisable comme
habillage optionnel (`--ui=gum`), et `--ui=plain` produit une sortie ligne à
ligne pour les journaux ou la CI.

### Pas de sudo ? Le mode utilisateur

```bash
./install.sh --no-sudo
```

Tout reste dans votre dossier personnel :

- Doom dans `~/.config/emacs`, configuration liée à `~/.config/doom` ;
- `ripgrep` et `fd` en binaires statiques dans `~/.local/bin` ;
- serveurs LSP (`pyright`, `typescript-language-server`) installés avec
  `npm --prefix ~/.local/share/npm`, puis liés dans `~/.local/bin` ;
- `sqls` (LSP PostgreSQL) compilé avec `go install` si Go est présent ;
- JetBrainsMono Nerd Font téléchargée dans `~/.local/share/fonts` ;
- `~/.local/bin` ajouté à vos fichiers rc de shell (une seule fois, de façon
  idempotente).

`doom/config.el` ajoute `~/.local/bin` et `~/.local/share/npm/bin` à
`exec-path` : eglot trouve ces serveurs même avant que le shell ne recharge
son PATH.

Ce qui exige réellement un administrateur — Emacs lui-même, un compilateur C,
Node.js — est signalé avec la commande exacte à transmettre à votre
administrateur. Si Emacs est absent, `doom sync` est simplement reporté.

### Options

| Option | Effet |
|---|---|
| `--no-sudo`, `--user` | installation utilisateur, sans privilèges |
| `--system` | installation via le gestionnaire de paquets |
| `--ui=tui\|gum\|plain` | interface (par défaut : `tui`) |
| `--gum` / `--no-gum` | raccourcis pour `--ui=gum` / `--ui=plain` |
| `-y`, `--yes` | accepter toutes les valeurs par défaut, ne rien demander |
| `--check` | diagnostic de l'environnement — n'installe rien |
| `--skip-sync` | ne pas exécuter `doom sync` |
| `--no-download` | interdire tout téléchargement (police, binaires, npm) |
| `-h`, `--help` | aide |

## Layout

```
yugen/
├── install.sh        # installeur — TUI intégrée, gum optionnel
├── doom/             # symlinké vers ~/.config/doom
│   ├── init.el       # modules
│   ├── packages.el   # paquets additionnels
│   └── config.el     # UI conditionnelle, ghostel, eglot
└── omarchy/          # notes d'intégration omarchy-emacs
```

## Licence

MIT — voir [LICENSE](LICENSE).
