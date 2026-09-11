#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────
#  yugen · 幽玄 — installateur Doom Emacs
#
#  Deux modes d'installation :
#    système      paquets via le gestionnaire de la distribution (sudo)
#    utilisateur  tout dans ~/.local — aucun sudo requis
#
#  Interface : TUI intégrée, sans aucune dépendance externe.
#  gum reste utilisable mais uniquement sur demande (--ui=gum).
#
#  Distributions reconnues : Arch / Omarchy (pacman), Debian / Ubuntu
#  (apt), Fedora (dnf). Le mode utilisateur fonctionne aussi sur les
#  distributions non reconnues.
#
#  Usage : ./install.sh [options]        —        ./install.sh --help
# ─────────────────────────────────────────────────────────────────────

set -Eeuo pipefail
IFS=$'\n\t'

# ── Chemins & valeurs par défaut ────────────────────────────────────
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
DOOM_DIR="$HOME/.config/emacs"
DOOM_D="$HOME/.config/doom"
ENV_FILE="$DOOM_D/.yugen-env"
BACKUP_DIR="$HOME/.local/share/yugen/backups/$(date +%Y%m%d-%H%M%S)"
LOG_DIR="$(mktemp -d)"

USER_PREFIX="$HOME/.local"
USER_BIN="$USER_PREFIX/bin"
NPM_PREFIX="$USER_PREFIX/share/npm"
FONT_DIR="$USER_PREFIX/share/fonts"

YUGEN_ENV="standalone"     # omarchy | standalone
INSTALL_MODE="system"      # system | user
MODE_LOCKED=0              # 1 si --system / --no-sudo a été passé
UI_MODE="tui"              # tui | gum | plain
ASSUME_YES=0
CHECK_ONLY=0
SKIP_SYNC=0
NO_DOWNLOAD=0
PKG_MANAGER=""
HAS_GUM=0
SUDO=()
UI_OUT="/dev/stderr"

# Ligne écrite dans les fichiers rc de l'utilisateur — littérale, $HOME
# doit rester non développé ici (il le sera au chargement du shell).
# shellcheck disable=SC2016
YUGEN_PATH_LINE='export PATH="$HOME/.local/bin:$PATH"'
PATH_MARKER='# >>> yugen >>>'

# ── Couleurs (désactivées hors terminal) ────────────────────────────
if [[ -t 1 ]] || { true >/dev/tty; } 2>/dev/null; then
  R=$'\e[0m' BOLD=$'\e[1m' DIM=$'\e[2m'
  GREEN=$'\e[32m' YELLOW=$'\e[33m' CYAN=$'\e[36m' RED=$'\e[31m'
  ROSE=$'\e[38;5;175m'
else
  R='' BOLD='' DIM='' GREEN='' YELLOW='' CYAN='' RED='' ROSE=''
fi

# ── Journalisation ──────────────────────────────────────────────────
info() { printf '%s▸%s %s\n' "$CYAN"   "$R" "$*"; }
ok()   { printf '%s✔%s %s\n' "$GREEN"  "$R" "$*"; }
warn() { printf '%s●%s %s\n' "$YELLOW" "$R" "$*" >&2; }
die()  { printf '%s✘ %s%s\n' "$RED"    "$*" "$R" >&2; exit 1; }
section() { printf '\n%s%s── %s%s\n' "$BOLD" "$ROSE" "$*" "$R"; }

# La locale doit être UTF-8 : l'encadré compte les caractères, pas les octets.
if ! locale charmap 2>/dev/null | grep -qi utf-8; then
  for _loc in C.UTF-8 en_US.UTF-8 fr_FR.UTF-8; do
    if LC_ALL=$_loc locale charmap >/dev/null 2>&1; then export LC_ALL=$_loc; break; fi
  done
  unset _loc
fi

# ── Options de la ligne de commande ─────────────────────────────────
usage() {
  cat <<'EOF'
yugen · 幽玄 — installateur Doom Emacs

Usage : ./install.sh [options]

Mode d'installation
  --no-sudo, --user   Installation utilisateur : rien hors de ~/.local,
                      aucune élévation de privilèges. Idéal sans accès root.
  --system            Installation système : paquets via pacman/apt/dnf
                      (sudo requis). Sélectionné par défaut si sudo existe.

Interface
  --ui=tui            Interface intégrée en bash pur (défaut, sans dépendance).
  --ui=gum            Utilise gum si installé (esthétique d'origine).
  --ui=plain          Sortie ligne à ligne, sans couleur ni interaction.
  --gum               Raccourci pour --ui=gum.
  --no-gum            Raccourci pour --ui=plain.

Comportement
  -y, --yes           Ne rien demander : accepte toutes les valeurs par défaut.
  --check             Diagnostic de l'environnement, sans rien installer.
  --skip-sync         N'exécute pas « doom sync » à la fin.
  --no-download       Interdit tout téléchargement (police, binaires, npm).
  -h, --help          Affiche cette aide.

Exemples
  ./install.sh --no-sudo          # tout dans ~/.local, sans sudo
  ./install.sh --check            # que me manque-t-il ?
  ./install.sh --no-sudo -y       # installation utilisateur non interactive
EOF
}

parse_args() {
  while (($#)); do
    case $1 in
      --no-sudo|--user|--user-install) INSTALL_MODE=user; MODE_LOCKED=1 ;;
      --system|--system-install)       INSTALL_MODE=system; MODE_LOCKED=1 ;;
      --ui=*)                          UI_MODE=${1#*=} ;;
      --ui)                            UI_MODE=${2:-tui}; shift ;;
      --gum)                           UI_MODE=gum ;;
      --no-gum|--plain)                UI_MODE=plain ;;
      -y|--yes|--non-interactive)      ASSUME_YES=1 ;;
      --check|--dry-run)               CHECK_ONLY=1 ;;
      --skip-sync)                     SKIP_SYNC=1 ;;
      --no-download)                   NO_DOWNLOAD=1 ;;
      -h|--help)                       usage; exit 0 ;;
      *) die "Option inconnue : « $1 » — voir ./install.sh --help" ;;
    esac
    shift
  done
  case $UI_MODE in
    tui|gum|plain) ;;
    *) die "Interface inconnue : « $UI_MODE » (tui, gum ou plain)." ;;
  esac
  return 0
}

# ── Terminal ────────────────────────────────────────────────────────
ui_tty_ok() { { true >/dev/tty; } 2>/dev/null; }

ui_cols() {
  local c=${COLUMNS:-}
  if [[ ! $c =~ ^[0-9]+$ ]] && command -v tput >/dev/null 2>&1; then
    c=$(tput cols 2>/dev/null || true)
  fi
  [[ $c =~ ^[0-9]+$ ]] || c=80
  printf '%s' "$c"
}

ui_rep() { # ui_rep '─' 12
  local c=$1 n=$2 s='' i
  for ((i = 0; i < n; i++)); do s+=$c; done
  printf '%s' "$s"
}

# Largeur réelle à l'écran : les idéogrammes CJK (幽玄) occupent deux
# colonnes, les diacritiques combinants zéro.
ui_dwidth() {
  local s=$1 i c cp w=0
  for ((i = 0; i < ${#s}; i++)); do
    c=${s:i:1}
    cp=$(printf '%d' "'$c" 2>/dev/null) || cp=63
    if ((cp >= 0x0300 && cp <= 0x036F)); then
      continue
    elif ((cp >= 0x1100 && (cp <= 0x115F || cp == 0x2329 || cp == 0x232A ||
             (cp >= 0x2E80 && cp <= 0xA4CF && cp != 0x303F) ||
             (cp >= 0xAC00 && cp <= 0xD7A3) ||
             (cp >= 0xF900 && cp <= 0xFAFF) ||
             (cp >= 0xFE30 && cp <= 0xFE6F) ||
             (cp >= 0xFF00 && cp <= 0xFF60) ||
             (cp >= 0xFFE0 && cp <= 0xFFE6) ||
             (cp >= 0x20000 && cp <= 0x3FFFD)))); then
      w=$((w + 2))
    else
      w=$((w + 1))
    fi
  done
  printf '%s' "$w"
}

ui_pad() { # ui_pad "texte" largeur → texte complété à droite
  local t=$1 w=$2 n
  n=$((w - $(ui_dwidth "$t")))
  if ((n < 0)); then n=0; fi
  printf '%s%s' "$t" "$(ui_rep ' ' "$n")"
}

ui_cursor_hide() { printf '\e[?25l' >"$UI_OUT" 2>/dev/null || true; }
ui_cursor_show() { printf '\e[?25h' >"$UI_OUT" 2>/dev/null || true; }
ui_restore_term() { ui_cursor_show; }

ui_init() {
  case $UI_MODE in
    gum)
      if command -v gum >/dev/null 2>&1; then
        HAS_GUM=1
      else
        warn "gum est introuvable — interface intégrée utilisée à la place."
        UI_MODE=tui
      fi
      ;;
  esac
  if [[ $UI_MODE == tui ]] && ! ui_tty_ok; then UI_MODE=plain; fi
  if [[ $UI_MODE == plain ]]; then
    R='' BOLD='' DIM='' GREEN='' YELLOW='' CYAN='' RED='' ROSE=''
  fi
  if ui_tty_ok; then UI_OUT=/dev/tty; UI_IN=/dev/tty; else UI_OUT=/dev/stderr; UI_IN=/dev/stdin; fi
  # Entrée ouverte une seule fois sur un descripteur dédié : les lectures
  # successives de touches ne repartent pas du début du flux.
  if ! { exec {UI_FD}<"$UI_IN"; } 2>/dev/null; then UI_FD=0; fi
  trap ui_restore_term EXIT
}

# Lit une touche. Résultat dans UI_KEY : up down left right enter space esc
# other, ou le caractère brut.
ui_key() {
  UI_KEY=''
  local k rest
  IFS= read -rsn1 k <&"$UI_FD" 2>/dev/null || { UI_KEY='esc'; return 0; }
  case $k in
    $'\e')
      if IFS= read -rsn1 -t 0.05 rest <&"$UI_FD" 2>/dev/null && [[ $rest == '[' ]]; then
        if IFS= read -rsn1 -t 0.05 rest <&"$UI_FD" 2>/dev/null; then
          case $rest in
            A) UI_KEY=up ;;
            B) UI_KEY=down ;;
            C) UI_KEY=right ;;
            D) UI_KEY=left ;;
            *) UI_KEY=other ;;
          esac
        else
          UI_KEY=esc
        fi
      else
        UI_KEY=esc
      fi
      ;;
    ''|$'\n'|$'\r') UI_KEY=enter ;;
    ' ')            UI_KEY=space ;;
    *)              UI_KEY=$k ;;
  esac
  return 0
}

ui_truncate() { # ui_truncate "texte" largeur_max (en colonnes)
  local s=$1 max=$2 t='' i
  for ((i = 0; i < ${#s}; i++)); do
    t+=${s:i:1}
    if (($(ui_dwidth "$t") > max)); then
      t=${t:0:$(( ${#t} - 1 ))}
      break
    fi
  done
  printf '%s' "$t"
}

# ── Encadré ─────────────────────────────────────────────────────────
ui_box() { # ui_box "titre" "ligne" …
  local title=$1; shift
  local -a all=("$title" "$@")
  local cols max w=0 l dw pad i=0
  cols=$(ui_cols)
  max=$((cols - 6))
  if ((max < 24)); then max=24; fi
  for l in "${all[@]}"; do
    dw=$(ui_dwidth "$l")
    if ((dw > w)); then w=$dw; fi
  done
  if ((w > max)); then w=$max; fi
  local hr; hr=$(ui_rep '─' $((w + 2)))
  printf '%s╭%s╮%s\n' "$ROSE" "$hr" "$R" >"$UI_OUT"
  for l in "${all[@]}"; do
    dw=$(ui_dwidth "$l")
    if ((dw > w)); then l=$(ui_truncate "$l" "$w"); dw=$w; fi
    pad=$(ui_rep ' ' $((w - dw)))
    if ((i == 0)); then
      printf '%s│ %s%s%s%s%s │%s\n' "$ROSE" "$BOLD" "$l" "$R" "$pad" "$ROSE" "$R" >"$UI_OUT"
    else
      printf '%s│ %s%s%s │%s\n' "$ROSE" "$l" "$pad" "$ROSE" "$R" >"$UI_OUT"
    fi
    i=$((i + 1))
  done
  printf '%s╰%s╯%s\n' "$ROSE" "$hr" "$R" >"$UI_OUT"
}

banner() {
  if ((HAS_GUM)); then
    gum style --border double --border-foreground 212 --foreground 218 \
      --align center --padding "1 4" "yugen" "幽玄 · configuration Doom Emacs"
    return 0
  fi
  if [[ $UI_MODE == plain ]]; then
    echo "=== yugen · 幽玄 — configuration Doom Emacs ==="
    return 0
  fi
  ui_box "yugen · 幽玄" \
    "Configuration Doom Emacs — sobre, subtile, distribuable." \
    "Aucune dépendance requise pour cette interface."
}

# ── Dialogue ────────────────────────────────────────────────────────
ui_confirm() { # ui_confirm "question" [y|n]   → 0 si oui
  local q=$1 def=${2:-n}
  if ((ASSUME_YES)); then return 0; fi
  if ((HAS_GUM)); then
    local aff neg
    if [[ $def == y ]]; then aff="Oui (défaut)"; neg="Non"; else aff="Oui"; neg="Non (défaut)"; fi
    gum confirm --affirmative "$aff" --negative "$neg" "$q"
    return
  fi
  if [[ $UI_MODE == plain ]] || ! ui_tty_ok; then
    local hint reply
    if [[ $def == y ]]; then hint='O/n'; else hint='y/N'; fi
    printf '%s [%s] ' "$q" "$hint" >&2
    IFS= read -r reply || reply=$def
    if [[ -z $reply ]]; then reply=$def; fi
    if [[ $reply =~ ^([OoYy]) ]]; then return 0; else return 1; fi
  fi
  local hint
  if [[ $def == y ]]; then hint='O/n'; else hint='y/N'; fi
  printf '%s▸%s %s %s[%s]%s ' "$ROSE" "$R" "$q" "$DIM" "$hint" "$R" >"$UI_OUT"
  ui_key
  local k=$UI_KEY
  case $k in
    ''|enter) k=$def ;;
  esac
  case $k in
    o|O|y|Y) printf '%sOui%s\n' "$GREEN" "$R" >"$UI_OUT"; return 0 ;;
    *)       printf '%sNon%s\n' "$DIM" "$R" >"$UI_OUT"; return 1 ;;
  esac
}

ui_input() { # ui_input "invite" "défaut"  → valeur sur stdout
  local prompt=$1 def=${2:-} reply=''
  if ((HAS_GUM)); then gum input --placeholder "$prompt" --value "$def"; return; fi
  if [[ $UI_MODE == plain ]] || ! ui_tty_ok; then
    printf '%s [%s] ' "$prompt" "$def" >&2
    IFS= read -r reply || reply=''
    if [[ -z $reply ]]; then reply=$def; fi
    printf '%s\n' "$reply"
    return 0
  fi
  printf '%s▸%s %s %s(%s)%s ' "$ROSE" "$R" "$prompt" "$DIM" "$def" "$R" >"$UI_OUT"
  IFS= read -r reply <&"$UI_FD" || reply=''
  if [[ -z $reply ]]; then reply=$def; fi
  printf '%s\n' "$reply"
}

ui_choose() { # choice=$(ui_choose "entête" option…)  → option choisie sur stdout
  local header=$1; shift
  local -a opts=("$@")
  local n=${#opts[@]}
  ((n > 0)) || return 1

  if ((ASSUME_YES)); then printf '%s\n' "${opts[0]}"; return 0; fi

  if ((HAS_GUM)); then gum choose --header "$header" "${opts[@]}"; return 0; fi

  if [[ $UI_MODE == plain ]] || ! ui_tty_ok; then
    local i reply
    printf '%s\n' "$header" >&2
    for ((i = 0; i < n; i++)); do printf '  %d) %s\n' "$((i + 1))" "${opts[i]}" >&2; done
    while :; do
      printf 'Choix [1-%d] (1) : ' "$n" >&2
      IFS= read -r reply || reply=''
      if [[ -z $reply ]]; then reply=1; fi
      if [[ $reply =~ ^[0-9]+$ ]] && ((reply >= 1 && reply <= n)); then
        printf '%s\n' "${opts[$((reply - 1))]}"
        return 0
      fi
      printf 'Réponse invalide.\n' >&2
    done
  fi

  # ── Menu navigable (flèches / j k / chiffres / Entrée) ──
  local cur=0 drawn=0 i key
  printf '%s%s%s%s\n' "$ROSE" "$BOLD" "$header" "$R" >"$UI_OUT"
  ui_cursor_hide
  while :; do
    if ((drawn)); then printf '\e[%dA\e[J' "$drawn" >"$UI_OUT"; fi
    for ((i = 0; i < n; i++)); do
      if ((i == cur)); then
        printf '  %s❯ %s%s%s\n' "$ROSE" "$BOLD" "${opts[i]}" "$R" >"$UI_OUT"
      else
        printf '    %s\n' "${opts[i]}" >"$UI_OUT"
      fi
    done
    drawn=$n
    ui_key
    key=$UI_KEY
    case $key in
      up|k)   cur=$(((cur - 1 + n) % n)) ;;
      down|j) cur=$(((cur + 1) % n)) ;;
      enter|space|right) break ;;
      esc|q|Q)
        printf '\e[%dA\e[J' "$n" >"$UI_OUT"
        ui_cursor_show
        return 1
        ;;
      [1-9])
        if ((key >= 1 && key <= n)); then cur=$((key - 1)); break; fi
        ;;
    esac
  done
  printf '\e[%dA\e[J' "$n" >"$UI_OUT"
  for ((i = 0; i < n; i++)); do
    if ((i == cur)); then
      printf '  %s✔%s %s%s%s\n' "$GREEN" "$R" "$BOLD" "${opts[i]}" "$R" >"$UI_OUT"
    else
      printf '    %s%s%s\n' "$DIM" "${opts[i]}" "$R" >"$UI_OUT"
    fi
  done
  ui_cursor_show
  printf '%s\n' "${opts[cur]}"
}

ui_spin() { # ui_spin "titre" "fichier.log" commande…
  local title=$1 logfile=$2; shift 2
  if ((HAS_GUM)); then
    gum spin --spinner dot --title "$title" -- "$@"
    return
  fi
  if [[ $UI_MODE == plain ]] || ! ui_tty_ok; then
    info "$title"
    "$@" >"$logfile" 2>&1
    return
  fi
  "$@" >"$logfile" 2>&1 &
  local pid=$! rc=0 i=0
  local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  ui_cursor_hide
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r%s%s%s %s' "$ROSE" "${frames[i]}" "$R" "$title" >"$UI_OUT"
    i=$(((i + 1) % ${#frames[@]}))
    sleep 0.08
  done
  wait "$pid" || rc=$?
  ui_cursor_show
  printf '\r\e[K' >"$UI_OUT"
  if ((rc != 0)); then
    printf '%s✘ %s%s\n' "$RED" "$title" "$R" >&2
    [[ -s $logfile ]] && tail -n 20 "$logfile" >&2
    return "$rc"
  fi
  printf '%s✔%s %s\n' "$GREEN" "$R" "$title"
}

# ── Gestion des erreurs ─────────────────────────────────────────────
on_error() {
  set +e
  ui_cursor_show
  printf '%s✘ Échec à la ligne %s — journaux : %s%s\n' "$RED" "$1" "$LOG_DIR" "$R" >&2
  printf '  Rien ne sera supprimé sans votre accord.\n' >&2
  exit 1
}
trap 'on_error $LINENO' ERR

# ── Détection de l'environnement ────────────────────────────────────
detect_pkg_manager() {
  if command -v pacman >/dev/null 2>&1; then PKG_MANAGER=pacman
  elif command -v apt-get >/dev/null 2>&1; then PKG_MANAGER=apt
  elif command -v dnf >/dev/null 2>&1; then PKG_MANAGER=dnf
  else PKG_MANAGER=unknown; fi
  if [[ $PKG_MANAGER == unknown ]]; then
    warn "Distribution non reconnue (ni pacman, ni apt-get, ni dnf)."
    warn "Le mode utilisateur reste disponible : ./install.sh --no-sudo"
  else
    ok "Gestionnaire de paquets : $PKG_MANAGER"
  fi
}

is_omarchy() {
  if grep -qi omarchy /etc/os-release 2>/dev/null; then return 0; fi
  [[ -d $HOME/.config/omarchy || -d $HOME/.local/share/omarchy ]]
}

has_sudo() {
  [[ $EUID -eq 0 ]] || command -v sudo >/dev/null 2>&1
}

choose_install_mode() {
  if ((MODE_LOCKED)); then
    ok "Mode d'installation : $INSTALL_MODE"
    return 0
  fi
  if ! has_sudo; then
    INSTALL_MODE=user
    warn "sudo indisponible — bascule automatique en mode utilisateur (aucun privilège requis)."
    return 0
  fi
  if ((ASSUME_YES)); then
    ok "Mode d'installation : $INSTALL_MODE (par défaut)"
    return 0
  fi
  section "Mode d'installation"
  local choice
  choice=$(ui_choose "Comment installer yugen ?" \
    "Utilisateur — tout dans ~/.local, aucun sudo (recommandé sans accès root)" \
    "Système — paquets via $PKG_MANAGER, sudo requis") || die "Installation annulée."
  if [[ $choice == Utilisateur* ]]; then INSTALL_MODE=user; else INSTALL_MODE=system; fi
  ok "Mode d'installation : $INSTALL_MODE"
}

detect_environment() {
  if is_omarchy; then
    local choice
    choice=$(ui_choose "Omarchy détecté — comment gérer le thème ?" \
      "Intégration native Omarchy (omarchy-emacs)" \
      "Thème autonome yugen (filtre rosé)") || die "Installation annulée."
    if [[ $choice == Intégration* ]]; then YUGEN_ENV=omarchy; fi
  elif ((ASSUME_YES)); then
    YUGEN_ENV=standalone
  else
    local choice
    choice=$(ui_choose "Environnement détecté : $PKG_MANAGER." \
      "Thème autonome yugen (recommandé)" \
      "Forcer l'intégration Omarchy") || die "Installation annulée."
    if [[ $choice == Forcer* ]]; then YUGEN_ENV=omarchy; fi
  fi
  ok "Thème : $YUGEN_ENV"
}

# ── Mode système : paquets de la distribution ───────────────────────
install_deps_pacman() {
  local pkgs=(
    git ripgrep fd clang make                 # base Doom
    pyright typescript-language-server        # LSP Python / TS-JS
    jdk-openjdk jdtls                         # Java (compilation + LSP)
    python-pip                                # tooling Python
    ttf-jetbrains-mono-nerd                   # typographie
  )
  "${SUDO[@]}" pacman -Syu --needed --noconfirm --noprogressbar "${pkgs[@]}" \
    >"$LOG_DIR/pacman.log" 2>&1 || { tail -n 30 "$LOG_DIR/pacman.log" >&2; die "pacman a échoué."; }
}

install_deps_apt() {
  local pkgs=(git ripgrep fd-find clang make python3-pip nodejs npm default-jdk)
  # Police JetBrains Mono packagée si disponible (sinon Nerd Font téléchargée plus bas).
  if apt-cache show fonts-jetbrains-mono >/dev/null 2>&1; then pkgs+=(fonts-jetbrains-mono); fi
  "${SUDO[@]}" apt-get update >"$LOG_DIR/apt-update.log" 2>&1 \
    || { tail -n 30 "$LOG_DIR/apt-update.log" >&2; die "apt-get update a échoué."; }
  "${SUDO[@]}" DEBIAN_FRONTEND=noninteractive apt-get install -y "${pkgs[@]}" \
    >"$LOG_DIR/apt.log" 2>&1 || { tail -n 30 "$LOG_DIR/apt.log" >&2; die "apt-get install a échoué."; }
}

install_deps_dnf() {
  local pkgs=(git ripgrep fd-find clang make python3-pip nodejs npm java-21-openjdk-devel)
  # pyright et typescript-language-server sont packagés sur les Fedora récentes.
  if dnf -q list available pyright >/dev/null 2>&1; then pkgs+=(pyright); fi
  if dnf -q list available typescript-language-server >/dev/null 2>&1; then pkgs+=(typescript-language-server); fi
  "${SUDO[@]}" dnf install -y "${pkgs[@]}" \
    >"$LOG_DIR/dnf.log" 2>&1 || { tail -n 30 "$LOG_DIR/dnf.log" >&2; die "dnf install a échoué."; }
}

# LSP non packagés partout : on complète via npm si un binaire manque.
ensure_npm_lsps_system() {
  local -a need=()
  command -v pyright-langserver >/dev/null 2>&1 || need+=(pyright)
  command -v typescript-language-server >/dev/null 2>&1 || need+=(typescript-language-server)
  ((${#need[@]})) || return 0
  if ! command -v npm >/dev/null 2>&1; then
    warn "npm absent — LSP Python/TS dégradés (${need[*]} non installés)."
    return 0
  fi
  "${SUDO[@]}" npm install -g "${need[@]}" >"$LOG_DIR/npm-lsp.log" 2>&1 \
    || warn "Échec de l'installation npm de ${need[*]} — LSP Python/TS dégradés."
}

ensure_sqls_system() {
  # sqls (LSP PostgreSQL) : uniquement via AUR, jamais en silencieux.
  if [[ $PKG_MANAGER != pacman ]]; then
    warn "sqls n'est pas packagé sur cette distribution — le LSP SQL sera dégradé."
    return 0
  fi
  local helper
  for helper in paru yay; do command -v "$helper" >/dev/null 2>&1 && break; done
  if command -v "${helper:-}" >/dev/null 2>&1 \
     && ui_confirm "Installer le serveur LSP SQL (sqls, AUR) via $helper ?"; then
    ui_spin "Compilation de sqls depuis AUR…" "$LOG_DIR/sqls.log" "$helper" -S --needed sqls \
      || warn "sqls non installé — le LSP SQL sera dégradé."
  else
    warn "sqls non installé — le LSP SQL sera dégradé."
  fi
}

# fd s'appelle fdfind sur Debian/Ubuntu : on restaure le binaire `fd`.
ensure_fd() {
  if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
    mkdir -p "$USER_BIN"
    ln -sf "$(command -v fdfind)" "$USER_BIN/fd"
    warn "fd-find détecté : lien $USER_BIN/fd créé (vérifiez que $USER_BIN est dans votre PATH)."
  fi
}

# Nerd Font : packagée sous Arch (mode système), téléchargée sinon.
# $1 = 1 pour forcer le téléchargement dans ~/.local (mode utilisateur).
ensure_nerd_font() {
  local force=${1:-0}
  if ((!force)) && [[ $PKG_MANAGER == pacman ]]; then return 0; fi
  if command -v fc-list >/dev/null 2>&1 && fc-list 2>/dev/null | grep -qi "JetBrainsMono Nerd"; then
    return 0
  fi
  if ((NO_DOWNLOAD)); then
    warn "Téléchargements désactivés — installez JetBrainsMono Nerd Font manuellement."
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl absent — installez JetBrainsMono Nerd Font manuellement."
    return 0
  fi
  local dest="$FONT_DIR/JetBrainsMono"
  mkdir -p "$dest"
  if curl -fsSL -o "$dest/JetBrainsMono.tar.xz" \
      https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz \
     && tar -xJf "$dest/JetBrainsMono.tar.xz" -C "$dest" \
     && rm -f "$dest/JetBrainsMono.tar.xz"; then
    command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true
    ok "JetBrainsMono Nerd Font installée dans $dest"
  else
    warn "Téléchargement de la Nerd Font échoué — l'interface restera avec la police système."
  fi
}

install_deps_system() {
  section "Dépendances système ($PKG_MANAGER)"
  if [[ $PKG_MANAGER == unknown ]]; then
    die "Aucun gestionnaire de paquets reconnu — utilisez --no-sudo."
  fi
  if [[ $EUID -ne 0 ]]; then
    if ! command -v sudo >/dev/null 2>&1; then
      die "Le mode système requiert sudo. Relancez avec --no-sudo pour installer sans privilèges."
    fi
    info "Validation de l'accès sudo (le mot de passe est demandé une seule fois)."
    sudo -v || die "Authentification sudo refusée."
  fi
  case $PKG_MANAGER in
    pacman) install_deps_pacman ;;
    apt)    install_deps_apt ;;
    dnf)    install_deps_dnf ;;
  esac
  ensure_npm_lsps_system
  ensure_fd
  ensure_nerd_font 0
  ensure_sqls_system
  ok "Dépendances installées."
}

# ── Mode utilisateur : tout dans ~/.local, sans sudo ────────────────
ensure_user_path() {
  mkdir -p "$USER_BIN" "$NPM_PREFIX/bin"
  case ":$PATH:" in
    *":$USER_BIN:"*) ;;
    *) export PATH="$USER_BIN:$PATH" ;;
  esac
  local marker=$PATH_MARKER
  local -a rcs=()
  case ${SHELL:-} in
    *zsh)  rcs+=("$HOME/.zshrc") ;;
    *bash) rcs+=("$HOME/.bashrc") ;;
  esac
  rcs+=("$HOME/.profile")
  local rc touched=0
  for rc in "${rcs[@]}"; do
    [[ -e $rc ]] || continue
    touched=1
    if grep -qF "$marker" "$rc" 2>/dev/null; then continue; fi
    {
      printf '\n%s\n' "$marker"
      printf '%s\n' "$YUGEN_PATH_LINE"
      printf '%s\n' '# <<< yugen <<<'
    } >>"$rc"
    ok "PATH complété dans $rc"
  done
  if ((!touched)); then
    {
      printf '%s\n' "$marker"
      printf '%s\n' "$YUGEN_PATH_LINE"
      printf '%s\n' '# <<< yugen <<<'
    } >>"$HOME/.profile"
    ok "PATH complété dans $HOME/.profile"
  fi
}

user_arch_target() {
  case $(uname -m) in
    x86_64|amd64)  printf '%s\n' 'x86_64-unknown-linux-musl' ;;
    aarch64|arm64) printf '%s\n' 'aarch64-unknown-linux-gnu' ;;
    armv7l|armhf)  printf '%s\n' 'arm-unknown-linux-gnueabihf' ;;
    *) return 1 ;;
  esac
}

github_asset_url() { # repo  regex → url
  curl -fsSL "https://api.github.com/repos/$1/releases/latest" 2>/dev/null \
    | sed -n 's/.*"browser_download_url": *"\([^"]*\)".*/\1/p' \
    | grep -E "$2" | head -n1
}

install_user_tarball_bin() { # repo  regex  binaire
  local repo=$1 pat=$2 bin=$3 url tmp found
  if ((NO_DOWNLOAD)); then
    warn "$bin non installé (téléchargements désactivés)."
    return 1
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl absent — $bin non installé."
    return 1
  fi
  url=$(github_asset_url "$repo" "$pat" || true)
  if [[ -z ${url:-} ]]; then
    warn "Archive de $bin introuvable (réseau ou API GitHub indisponible)."
    return 1
  fi
  tmp=$(mktemp -d)
  if ! curl -fsSL -o "$tmp/pkg.tar.gz" "$url" \
     || ! tar -xzf "$tmp/pkg.tar.gz" -C "$tmp"; then
    warn "Téléchargement de $bin échoué."
    rm -rf "$tmp"
    return 1
  fi
  found=$(find "$tmp" -type f -name "$bin" -perm -u+x 2>/dev/null | head -n1)
  [[ -n $found ]] || found=$(find "$tmp" -type f -name "$bin" 2>/dev/null | head -n1)
  if [[ -z $found ]]; then
    warn "Binaire $bin absent de l'archive."
    rm -rf "$tmp"
    return 1
  fi
  install -Dm755 "$found" "$USER_BIN/$bin"
  rm -rf "$tmp"
  ok "$bin installé dans $USER_BIN/$bin"
}

ensure_npm_lsps_user() {
  local -a need=()
  command -v pyright-langserver >/dev/null 2>&1 || need+=(pyright)
  command -v typescript-language-server >/dev/null 2>&1 || need+=(typescript-language-server)
  ((${#need[@]})) || return 0
  if ((NO_DOWNLOAD)); then
    warn "Téléchargements désactivés — LSP Python/TS non installés."
    return 0
  fi
  if ! command -v npm >/dev/null 2>&1; then
    warn "npm absent — pyright / typescript-language-server non installés (LSP Python/TS dégradés)."
    return 0
  fi
  mkdir -p "$NPM_PREFIX"
  if ui_spin "Installation des LSP npm (${need[*]}) dans $NPM_PREFIX…" \
       "$LOG_DIR/npm-lsp.log" npm install -g --prefix "$NPM_PREFIX" "${need[@]}"; then
    local b
    for b in pyright pyright-langserver typescript-language-server; do
      if [[ -x $NPM_PREFIX/bin/$b ]]; then ln -sf "$NPM_PREFIX/bin/$b" "$USER_BIN/$b"; fi
    done
    ok "LSP npm disponibles dans $USER_BIN"
  else
    warn "Échec npm — LSP Python/TS dégradés (journal : $LOG_DIR/npm-lsp.log)."
  fi
}

ensure_sqls_user() {
  command -v sqls >/dev/null 2>&1 && return 0
  if ! command -v go >/dev/null 2>&1; then
    warn "sqls : ni paquet système ni Go — le LSP SQL sera dégradé."
    return 0
  fi
  if ((NO_DOWNLOAD)); then
    warn "Téléchargements désactivés — sqls non compilé."
    return 0
  fi
  if ui_confirm "Compiler sqls (LSP SQL) via Go dans $USER_BIN ?"; then
    ui_spin "Compilation de sqls…" "$LOG_DIR/sqls.log" \
      env GOBIN="$USER_BIN" GOFLAGS=-mod=mod \
      go install github.com/lighttiger2505/sqls@latest \
      || warn "Compilation de sqls échouée — le LSP SQL sera dégradé."
  fi
}

emacs_version_ok() {
  command -v emacs >/dev/null 2>&1 || return 1
  local v
  v=$(emacs --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+' | head -n1 || true)
  [[ -n $v ]] || return 0
  awk -v v="$v" 'BEGIN { exit !(v + 0 >= 27.1) }'
}

report_system_tools() {
  local -a absent=()
  local b
  for b in rg fd cc npm python3; do
    command -v "$b" >/dev/null 2>&1 || absent+=("$b")
  done
  ((${#absent[@]})) || return 0
  warn "Outils système absents : ${absent[*]}"
  warn "Ces paquets nécessitent un administrateur ; demandez-les, ou installez-les vous-même :"
  case $PKG_MANAGER in
    pacman) printf '    sudo pacman -S ripgrep fd clang nodejs npm python\n' >&2 ;;
    apt)    printf '    sudo apt install ripgrep fd-find clang nodejs npm python3\n' >&2 ;;
    dnf)    printf '    sudo dnf install ripgrep fd-find clang nodejs npm python3\n' >&2 ;;
    *)      printf '    (gestionnaire de paquets non reconnu)\n' >&2 ;;
  esac
}

install_deps_user() {
  section "Dépendances utilisateur (aucun sudo)"
  info "Tout est installé dans $USER_PREFIX — rien hors de votre dossier personnel."
  ensure_user_path

  # 1) Prérequis non installables sans root.
  if ! command -v git >/dev/null 2>&1; then
    warn "git est introuvable."
    case $PKG_MANAGER in
      pacman) warn "Demandez : sudo pacman -S git" ;;
      apt)    warn "Demandez : sudo apt install git" ;;
      dnf)    warn "Demandez : sudo dnf install git" ;;
      *)      warn "Installez git via votre administrateur système." ;;
    esac
    die "git est indispensable pour installer Doom Emacs."
  fi

  # 2) ripgrep / fd : binaires statiques dans ~/.local/bin.
  local target=''
  target=$(user_arch_target || true)
  if [[ -z $target ]]; then
    warn "Architecture $(uname -m) non prise en charge pour les binaires statiques."
  else
    if ! command -v rg >/dev/null 2>&1; then
      install_user_tarball_bin BurntSushi/ripgrep "${target}\.tar\.gz" rg || true
    fi
    if ! command -v fd >/dev/null 2>&1 && ! command -v fdfind >/dev/null 2>&1; then
      install_user_tarball_bin sharkdp/fd "${target}\.tar\.gz" fd || true
    fi
  fi
  ensure_fd

  # 3) LSP : npm avec préfixe utilisateur, puis sqls via Go.
  ensure_npm_lsps_user
  ensure_sqls_user

  # 4) Police.
  ensure_nerd_font 1

  # 5) Ce qui reste impossible sans administrateur : on le dit clairement.
  report_system_tools
  if ! emacs_version_ok; then
    warn "Emacs (≥ 27.1) est absent — « doom sync » sera reporté."
    warn "Options sans sudo : flatpak --user install flathub org.gnu.emacs,"
    warn "ou demandez l'installation d'emacs à votre administrateur."
    SKIP_SYNC=1
  fi
  ok "Installation utilisateur terminée."
}

install_deps() {
  if [[ $INSTALL_MODE == user ]]; then install_deps_user; else install_deps_system; fi
}

# ── Sauvegardes (jamais de suppression sans consentement) ───────────
guard_path() {
  local target=$1
  [[ -e $target ]] || return 0
  if ui_confirm "« $target » existe déjà. Le sauvegarder sous $BACKUP_DIR ?"; then
    mkdir -p "$BACKUP_DIR"
    mv "$target" "$BACKUP_DIR/"
    ok "Sauvegardé → $BACKUP_DIR/$(basename "$target")"
  else
    die "Refus de toucher à « $target ». Déplacez-le manuellement puis relancez."
  fi
}

# ── Installation ────────────────────────────────────────────────────
install_doom() {
  section "Doom Emacs"
  if [[ -d $DOOM_DIR/.git ]]; then
    ui_spin "Mise à jour de Doom Emacs…" "$LOG_DIR/doom-pull.log" \
      git -C "$DOOM_DIR" pull --ff-only \
      || warn "Mise à jour ignorée (dépôt local modifié ou hors ligne)."
  else
    ui_spin "Clonage de Doom Emacs…" "$LOG_DIR/doom-clone.log" \
      git clone --depth 1 --single-branch \
      https://github.com/doomemacs/doomemacs "$DOOM_DIR"
  fi
  mkdir -p "$USER_BIN"
  ln -sf "$DOOM_DIR/bin/doom" "$USER_BIN/doom"
  ok "Doom installé dans $DOOM_DIR (commande : doom)"
}

link_config() {
  mkdir -p "$(dirname "$DOOM_D")"
  ln -sfn "$REPO_DIR/doom" "$DOOM_D"
  mkdir -p "$HOME/org"
  ok "Configuration liée : $DOOM_D → $REPO_DIR/doom (notes Org dans ~/org)"
}

setup_omarchy() {
  local dest="$USER_PREFIX/share/yugen/omarchy-emacs"
  section "Intégration Omarchy"
  info "Préparation de l'intégration (scottjones/omarchy-emacs)…"
  if [[ -d $dest/.git ]]; then
    git -C "$dest" pull --ff-only || warn "Mise à jour du dépôt omarchy-emacs ignorée."
  else
    git clone --depth 1 https://github.com/scottjones/omarchy-emacs "$dest"
  fi
  ok "omarchy-emacs prêt — le thème sera délégué à l'écosystème Omarchy."
}

write_env_file() {
  cat >"$ENV_FILE" <<EOF
# Généré par install.sh — ne pas éditer à la main.
YUGEN_ENV="$YUGEN_ENV"
YUGEN_INSTALL_MODE="$INSTALL_MODE"
YUGEN_USER_BIN="$USER_BIN"
EOF
}

run_doom_sync() {
  if ! emacs_version_ok; then
    SKIP_SYNC=1
    warn "Emacs (≥ 27.1) introuvable — « doom sync » est reporté."
  fi
  if ((SKIP_SYNC)); then
    warn "Relancez « doom sync » une fois Emacs installé."
    return 0
  fi
  section "Compilation"
  ui_spin "doom sync (première compilation des paquets)…" "$LOG_DIR/doom-sync.log" \
    "$DOOM_DIR/bin/doom" sync \
    || { tail -n 30 "$LOG_DIR/doom-sync.log" >&2; die "doom sync a échoué."; }
  ok "doom sync terminé."
}

final_message() {
  local mode_label
  if [[ $INSTALL_MODE == user ]]; then mode_label="mode utilisateur ($USER_BIN)"; else mode_label="mode système"; fi
  if ((HAS_GUM)); then
    gum style --foreground 120 --border rounded --border-foreground 120 \
      --padding "1 3" "✔ yugen est prêt." \
      "Installation : $mode_label" \
      "Lancez : doom doctor · puis : emacs"
    return 0
  fi
  if [[ $UI_MODE == plain ]]; then
    ok "yugen est prêt ($mode_label) — lancez : doom doctor, puis emacs"
    return 0
  fi
  ui_box "yugen est prêt" \
    "Installation : $mode_label" \
    "Thème : $YUGEN_ENV" \
    "" \
    "Étape suivante : doom doctor" \
    "puis            : emacs"
}

# ── Diagnostic ──────────────────────────────────────────────────────
check_line() { # check_line "libellé" binaire…
  local label=$1; shift
  local b found='' padded
  for b in "$@"; do
    if command -v "$b" >/dev/null 2>&1; then found=$b; break; fi
  done
  padded=$(ui_pad "$label" 18)
  if [[ -n $found ]]; then
    printf '  %s%s%s %s✔%s %s\n' "$BOLD" "$padded" "$R" "$GREEN" "$R" "$found"
  else
    printf '  %s%s%s %s✘%s %s\n' "$BOLD" "$padded" "$R" "$RED" "$R" "absent"
  fi
}

check_environment() {
  section "Diagnostic"
  detect_pkg_manager >/dev/null 2>&1 || true
  check_line "git" git
  check_line "emacs (≥27.1)" emacs
  check_line "ripgrep" rg
  check_line "fd" fd fdfind
  check_line "compilateur C" cc gcc clang
  check_line "make" make
  check_line "node / npm" npm
  check_line "python3" python3
  check_line "curl" curl
  check_line "fontconfig" fc-cache fc-list
  check_line "gum (optionnel)" gum
  echo
  printf '  %s%s%s\n' "$BOLD" "Gestionnaire de paquets : ${PKG_MANAGER:-inconnu}" "$R"
  if is_omarchy; then
    printf '  %s%s%s\n' "$BOLD" "Omarchy : détecté" "$R"
  else
    printf '  %s%s%s\n' "$BOLD" "Omarchy : non détecté" "$R"
  fi
  echo
  if has_sudo; then
    printf '  Mode conseillé : %ssystème%s (sudo disponible) ou %sutilisateur%s\n' "$GREEN" "$R" "$GREEN" "$R"
  else
    printf '  Mode conseillé : %sutilisateur%s — sudo indisponible → ./install.sh --no-sudo\n' "$GREEN" "$R"
  fi
  if ! emacs_version_ok; then
    printf '  %sEmacs manquant : la commande « doom sync » ne pourra pas être exécutée.%s\n' "$YELLOW" "$R"
  fi
}

# ── Programme principal ─────────────────────────────────────────────
main() {
  parse_args "$@"
  ui_init
  banner
  if ((CHECK_ONLY)); then
    check_environment
    return 0
  fi
  detect_pkg_manager
  choose_install_mode
  detect_environment
  install_deps
  section "Configuration"
  guard_path "$DOOM_DIR"
  guard_path "$HOME/.doom.d"
  guard_path "$DOOM_D"
  install_doom
  link_config
  if [[ $YUGEN_ENV == omarchy ]]; then setup_omarchy; fi
  write_env_file
  run_doom_sync
  echo
  final_message
}

# Permet de sourcer le script pour tester les fonctions sans l'exécuter.
if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
  main "$@"
fi
