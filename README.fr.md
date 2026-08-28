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

L'installeur (gum) :

- installe les dépendances (paquets, serveurs LSP, Nerd Fonts) ;
- propose une sauvegarde horodatée des configs existantes ;
- détecte Omarchy et délègue le thème à
  [omarchy-emacs](https://github.com/scottjones/omarchy-emacs),
  sinon applique le thème autonome yugen ;
- exécute `doom sync` et vous laisse devant un écran propre.

## Layout

```
yugen/
├── install.sh        # installeur interactif (gum)
├── doom/             # symlinké vers ~/.config/doom
│   ├── init.el       # modules
│   ├── packages.el   # paquets additionnels
│   └── config.el     # UI conditionnelle, ghostel, eglot
└── omarchy/          # notes d'intégration omarchy-emacs
```

## Licence

MIT — voir [LICENSE](LICENSE).
