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
| LSP | **eglot** (client léger) — C, Python, TS/JS, Java, PostgreSQL |
| Terminal | [ghostel](https://github.com/dakra/ghostel) (moteur VT de Ghostty) |
| Git | magit + forge |
| Arborescence | treemacs |
| Productivité | Org — agenda (`SPC o a`), captures (`SPC X`), TODO/NEXT/WAIT |
| Java | jdtls via eglot (JDK installé par l'installeur ; jdtls via AUR sur Arch) |
| Thème | délégué à Omarchy, ou filtre rosé autonome |

## Installation

Arch / Omarchy, Debian / Ubuntu et Fedora. Une seule commande, sans rien cloner :

```bash
curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash
```

Le script tient en un seul fichier : il télécharge yugen dans
`~/.local/share/yugen/repo` (mis à jour à chaque lancement), puis démarre
l'installeur. Les options se placent après `-s --` :

```bash
curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash -s -- --no-sudo
```

Pour modifier la configuration, clonez le dépôt et lancez le même script depuis
celui-ci :

```bash
git clone https://github.com/yannouuuu/yugen
cd yugen
./install.sh
```

L'installeur demande d'abord **comment** installer, puis comment gérer le
thème lorsque c'est pertinent. GNU Emacs ≥ 29.1 est requis ; le mode système
l'installe s'il manque, le mode utilisateur le signale.

| Mode | Ce qu'il fait |
|---|---|
| **Utilisateur** | tout dans votre dossier personnel (`~/.config`, `~/.local`, `~/org`), **aucun sudo** |
| **Système** | paquets via `pacman` / `apt` / `dnf` (sudo requis ; lancez l'installeur en utilisateur, il appelle sudo lui-même) |

Les deux sont accessibles en option : `./install.sh --no-sudo` et
`./install.sh --system`.

Quel que soit le mode, l'installeur :

- ne supprime jamais rien sans un accord explicite — les configurations
  existantes sont déplacées vers une sauvegarde horodatée sous
  `~/.local/share/yugen/backups/` ;
- détecte Omarchy et exécute `omarchy-emacs-setup` lorsque le paquet est
  disponible, sinon applique le thème autonome yugen ; si l'intégration
  manque, le thème autonome sert de repli ;
- exécute `doom sync` et vous laisse devant un écran propre.

### Interface

L'interface par défaut est un assistant plein écran bâti avec
[OpenTUI](https://opentui.com/) (`tui/`, TypeScript). Il traverse cinq étapes —
environnement, mode d'installation, thème, **paquets**, récapitulatif — puis
montre l'installation comme une liste d'étapes animée avec ses avertissements,
et termine par un bilan. Rien n'est déversé brut dans le terminal ; les
journaux restent dans un dossier dont le chemin est affiché à la fin.

L'étape **paquets** liste ce que l'installeur peut mettre en place (outils de
base, Emacs, chaque serveur LSP, la police, les formateurs) avec son statut
actuel — installé, à installer ou root requis — et se coche au choix avec
`espace` (`a` pour tout, `n` pour aucun). Les éléments indispensables restent
cochés.

OpenTUI demande Bun ≥ 1.3.14 ou Node.js ≥ 26.4. Sur une machine sans l'un ni
l'autre, l'installeur propose de télécharger Bun dans `~/.local/share/yugen`
(sans sudo, environ 45 Mo). Si vous refusez, ou avec `--no-download`,
l'interface en bash pur prend le relais avec les mêmes questions :
`install.sh` fonctionne donc sur n'importe quel PC. `--ui=gum` conserve
l'habillage gum d'origine et `--ui=plain` produit une sortie ligne à ligne pour
les journaux ou la CI.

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
- `~/.local/bin` ajouté à vos fichiers rc bash, zsh ou fish (une seule fois,
  de façon idempotente).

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
| `--ui=opentui\|tui\|gum\|plain` | interface : assistant OpenTUI, TUI bash pur, gum ou lignes simples (par défaut : OpenTUI si un runtime est disponible, sinon `tui`) |
| `--gum` / `--no-gum` | raccourcis pour `--ui=gum` / `--ui=plain` |
| `-y`, `--yes` | répondre oui à toutes les questions (mode utilisateur par défaut ; `--system` pour forcer le système) |
| `--check` | diagnostic de l'environnement — n'installe rien |
| `--skip-sync` | ne pas exécuter `doom sync` |
| `--no-download` | interdire tout téléchargement (police, binaires, npm) |
| `-h`, `--help` | aide |

## Layout

```
yugen/
├── install.sh        # installeur — questions, paquets, installation
├── tui/              # assistant OpenTUI (TypeScript, @opentui/core)
│   ├── src/          # écrans, progression, protocole avec install.sh
│   └── test/         # rendu des écrans en mémoire (bun test)
├── doom/             # symlinké vers ~/.config/doom
│   ├── init.el       # modules
│   ├── packages.el   # paquets additionnels
│   └── config.el     # UI conditionnelle, ghostel, eglot
└── omarchy/          # notes d'intégration omarchy-emacs
```

## Licence

MIT — voir [LICENSE](LICENSE).
