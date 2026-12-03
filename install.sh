#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────
#  yugen · 幽玄 — installateur Doom Emacs
#
#  Deux modes d'installation :
#    système      paquets via le gestionnaire de la distribution (sudo)
#    utilisateur  tout dans le dossier personnel — aucun sudo requis
#
#  Interface : TUI intégrée, sans aucune dépendance externe.
#  gum reste utilisable mais uniquement sur demande (--ui=gum).
#
#  Distributions reconnues : Arch / Omarchy (pacman), Debian / Ubuntu
#  (apt), Fedora (dnf). Le mode utilisateur fonctionne aussi sur les
#  distributions non reconnues.
#
#  Prérequis : GNU Emacs ≥ 29.1 (installé par le mode système si absent).
#
#  Usage : ./install.sh [options]        —        ./install.sh --help
#
#  Ou, sans cloner le dépôt :
#    curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash
# ─────────────────────────────────────────────────────────────────────

set -Eeuo pipefail
IFS=$'\n\t'

# ── Chemins & valeurs par défaut ────────────────────────────────────
# Script lu depuis un tube (curl … | bash) : BASH_SOURCE est vide, et le
# dépôt sera cloné plus loin (voir « Amorçage »).
_script=${BASH_SOURCE[0]:-$0}
if [[ -n $_script ]] && command -v readlink >/dev/null 2>&1; then
  _script=$(readlink -f -- "$_script" 2>/dev/null || printf '%s' "$_script")
fi
if [[ -n $_script ]]; then
  REPO_DIR="$(cd -- "$(dirname -- "$_script")" 2>/dev/null && pwd -P)" || REPO_DIR="$PWD"
else
  REPO_DIR="$PWD"
fi
unset _script
REPO_URL=${YUGEN_REPO_URL:-https://github.com/yannouuuu/yugen}
REPO_CACHE="$HOME/.local/share/yugen/repo"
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
UI_MODE="auto"             # auto | opentui | tui | gum | plain
ASSUME_YES=0
CHECK_ONLY=0
SKIP_SYNC=0
NO_DOWNLOAD=0
PKG_MANAGER=""
HAS_GUM=0
SUDO=()
UI_OUT="/dev/stderr"
UI_CURSOR_HIDDEN=0
WORKER=0                   # 1 quand l'interface OpenTUI pilote l'installeur
UI_QUIET=0                 # 1 pour taire les messages (détection)
SELECTION_MADE=0           # 1 quand les paquets ont déjà été choisis
OPENTUI_OFFER=0            # 1 si l'installation de Bun peut être proposée
TUI_RUNTIME=""             # bun | node
TUI_DIR="$USER_PREFIX/share/yugen/tui"

# Paquets proposés à l'installation (voir pkg_items) : 1 = installé.
SEL_BASE=1 SEL_EMACS=1 SEL_FONT=1
SEL_LSP_C=1 SEL_LSP_PYTHON=1 SEL_LSP_TS=1
SEL_JAVA=1 SEL_LSP_SQL=0 SEL_TOOLS=0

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
# En mode travailleur, chaque message part sur stdout sous la forme
# « YUGEN<TAB>type<TAB>texte » : l'interface OpenTUI le met en scène.
ui_emit() { printf 'YUGEN\t%s\t%s\n' "$1" "${2//$'\t'/ }"; }

info() {
  ((UI_QUIET)) && return 0
  if ((WORKER)); then ui_emit info "$*"; return 0; fi
  printf '%s▸%s %s\n' "$CYAN" "$R" "$*"
}
ok() {
  ((UI_QUIET)) && return 0
  if ((WORKER)); then ui_emit ok "$*"; return 0; fi
  printf '%s✔%s %s\n' "$GREEN" "$R" "$*"
}
warn() {
  ((UI_QUIET)) && return 0
  if ((WORKER)); then ui_emit warn "$*"; return 0; fi
  printf '%s●%s %s\n' "$YELLOW" "$R" "$*" >&2
}
die() {
  if ((WORKER)); then
    ui_emit fail "$*"
    ui_emit end 'fail'
    worker_cleanup
    exit 1
  fi
  printf '%s✘ %s%s\n' "$RED" "$*" "$R" >&2
  exit 1
}
section() {
  ((UI_QUIET)) && return 0
  if ((WORKER)); then ui_emit section "$*"; return 0; fi
  printf '\n%s%s── %s%s\n' "$BOLD" "$ROSE" "$*" "$R"
}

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

Sans cloner le dépôt :
  curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash
  curl -fsSL https://raw.githubusercontent.com/yannouuuu/yugen/HEAD/install.sh | bash -s -- --no-sudo

Mode d'installation
  --no-sudo, --user   Installation utilisateur : tout dans votre dossier
                      personnel, aucune élévation de privilèges.
  --system            Installation système : paquets via pacman/apt/dnf
                      (sudo requis ; lancez le script en utilisateur, pas avec sudo).

Interface
  --ui=opentui        Interface plein écran (OpenTUI) : assistant par étapes,
                      choix des paquets, progression. Nécessite Bun ≥ 1.3.14
                      ou Node.js ≥ 26.4 (proposé à l'installation sinon).
  --ui=tui            Interface intégrée en bash pur, sans dépendance.
  --ui=plain          Sortie ligne à ligne, sans couleur (confirmations simples).
  --ui=gum            Utilise gum si installé (esthétique d'origine).
  --gum               Raccourci pour --ui=gum.
  --no-gum            Raccourci pour --ui=plain.
  Sans --ui : OpenTUI si un runtime est disponible, sinon l'interface bash.

Comportement
  -y, --yes           Répond oui à toutes les questions ; mode utilisateur
                      par défaut (utilisez --system pour forcer le système).
  --check             Diagnostic de l'environnement, sans rien installer.
  --skip-sync         N'exécute pas « doom sync » à la fin.
  --no-download       Interdit tout téléchargement (police, binaires, npm).
  -h, --help          Affiche cette aide.

Exemples
  ./install.sh                     # assistant : mode, thème, paquets
  ./install.sh --no-sudo           # tout dans le dossier personnel, sans sudo
  ./install.sh --check             # que me manque-t-il ?
  ./install.sh --no-sudo -y        # installation utilisateur non interactive
  ./install.sh --ui=tui            # interface bash, sans OpenTUI
EOF
}

parse_args() {
  while (($#)); do
    case $1 in
      --no-sudo|--user|--user-install) INSTALL_MODE=user; MODE_LOCKED=1 ;;
      --system|--system-install)       INSTALL_MODE=system; MODE_LOCKED=1 ;;
      --ui=*)                          UI_MODE=${1#*=} ;;
      --ui)                            UI_MODE=${2:-auto}; shift ;;
      --gum)                           UI_MODE=gum ;;
      --no-gum|--plain)                UI_MODE=plain ;;
      -y|--yes|--non-interactive)      ASSUME_YES=1 ;;
      --check|--dry-run)               CHECK_ONLY=1 ;;
      --skip-sync)                     SKIP_SYNC=1 ;;
      --no-download)                   NO_DOWNLOAD=1 ;;
      # Réservé à l'interface OpenTUI : installe sans questionner et ne
      # parle que par le protocole YUGEN<TAB>type<TAB>texte.
      --worker)                        WORKER=1 ;;
      -h|--help)                       usage; exit 0 ;;
      *) die "Option inconnue : « $1 » — voir ./install.sh --help" ;;
    esac
    shift
  done
  case $UI_MODE in
    auto|opentui|tui|gum|plain) ;;
    *) die "Interface inconnue : « $UI_MODE » (auto, opentui, tui, gum ou plain)." ;;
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

ui_cursor_hide() {
  UI_CURSOR_HIDDEN=1
  printf '\e[?25l' >"$UI_OUT" 2>/dev/null || true
}
ui_cursor_show() {
  if ((UI_CURSOR_HIDDEN)); then
    UI_CURSOR_HIDDEN=0
    printf '\e[?25h' >"$UI_OUT" 2>/dev/null || true
  fi
}
ui_restore_term() { ui_cursor_show; }

ui_init() {
  if [[ $UI_MODE == auto ]]; then
    if ! ui_tty_ok; then UI_MODE=plain
    elif tui_runtime_ok; then UI_MODE=opentui
    else UI_MODE=tui; OPENTUI_OFFER=1
    fi
  fi
  if [[ $UI_MODE == opentui ]] && ! tui_runtime_ok; then
    # Demande explicite : on tente d'installer Bun, sinon interface bash.
    if ! ensure_tui_runtime; then
      warn "Aucun runtime pour OpenTUI (Bun ≥ 1.3.14 ou Node.js ≥ 26.4) — interface bash utilisée."
      UI_MODE=tui
    fi
  fi
  if [[ $UI_MODE == gum ]]; then
    if ! ui_tty_ok; then
      warn "Pas de terminal interactif — interface plain utilisée."
      UI_MODE=plain
    elif command -v gum >/dev/null 2>&1; then
      HAS_GUM=1
    else
      warn "gum est introuvable — interface intégrée utilisée à la place."
      UI_MODE=tui
    fi
  fi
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
  if ((WORKER)); then
    # Interface OpenTUI : une étape, sa dernière ligne de journal en direct,
    # puis sa fin ; le journal suit en cas d'échec.
    local rc=0 pid last='' cur
    ui_emit step "$title"
    "$@" >"$logfile" 2>&1 &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
      sleep 0.4
      cur=$(tail -n 1 "$logfile" 2>/dev/null | sed -e 's/[[:cntrl:]]//g' -e 's/\t/ /g' || true)
      if [[ -n $cur && $cur != "$last" ]]; then
        last=$cur
        ui_emit live "$cur"
      fi
    done
    wait "$pid" || rc=$?
    if ((rc == 0)); then
      ui_emit ok "$title"
      return 0
    fi
    ui_emit fail "$title"
    log_tail "$logfile" 15
    return "$rc"
  fi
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
  if ((WORKER)); then
    ui_emit fail "Échec à la ligne $1 — journaux : $LOG_DIR"
    ui_emit end 'fail'
    exit 1
  fi
  printf '%s✘ Échec à la ligne %s — journaux : %s%s\n' "$RED" "$1" "$LOG_DIR" "$R" >&2
  printf '  Rien ne sera supprimé sans votre accord.\n' >&2
  exit 1
}
trap 'on_error $LINENO' ERR

# ── Interface OpenTUI ────────────────────────────────────────────────
# L'interface vit dans tui/ (TypeScript, @opentui/core). Elle a besoin de
# Bun ≥ 1.3.14 ou de Node.js ≥ 26.4 ; à défaut, l'interface en bash pur
# prend le relais, et Bun peut être installé dans ~/.local sans sudo.

tui_runtime_ok() {
  local v
  TUI_RUNTIME=""
  if command -v bun >/dev/null 2>&1; then
    v=$(bun --version 2>/dev/null || true)
    if [[ $v =~ ^([0-9]+)\.([0-9]+)\. ]] &&
       ((BASH_REMATCH[1] > 1 || (BASH_REMATCH[1] == 1 && BASH_REMATCH[2] >= 3))); then
      TUI_RUNTIME=bun
      return 0
    fi
  fi
  if command -v node >/dev/null 2>&1; then
    v=$(node --version 2>/dev/null || true)
    if [[ $v =~ ^v([0-9]+)\.([0-9]+) ]] &&
       ((BASH_REMATCH[1] > 26 || (BASH_REMATCH[1] == 26 && BASH_REMATCH[2] >= 4))); then
      TUI_RUNTIME=node
      return 0
    fi
  fi
  return 1
}

# Bun, version officielle, décompressée dans ~/.local/share/yugen/bun.
install_bun_user() {
  local os arch url tmp
  case $(uname -s) in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    *) return 1 ;;
  esac
  case $(uname -m) in
    x86_64|amd64) arch=x64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) return 1 ;;
  esac
  if [[ $os == linux ]] && { ldd --version 2>&1 | grep -qi musl; }; then
    os=linux-musl
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl absent — Bun non installé."
    return 1
  fi
  url="https://github.com/oven-sh/bun/releases/latest/download/bun-${os}-${arch}.zip"
  tmp=$(mktemp -d)
  info "Téléchargement de Bun (${os}-${arch})…"
  if ! curl -fsSL -o "$tmp/bun.zip" "$url"; then
    warn "Téléchargement de Bun échoué."
    rm -rf "$tmp"
    return 1
  fi
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "$tmp/bun.zip" -d "$tmp" >/dev/null 2>&1 || true
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$tmp/bun.zip" "$tmp" || true
  elif command -v busybox >/dev/null 2>&1; then
    busybox unzip -o -q "$tmp/bun.zip" -d "$tmp" >/dev/null 2>&1 || true
  fi
  local bin
  bin=$(find "$tmp" -type f -name bun -print -quit 2>/dev/null)
  if [[ -z $bin ]]; then
    warn "Archive de Bun introuvable ou non extractible (unzip, python3 ou busybox requis)."
    rm -rf "$tmp"
    return 1
  fi
  mkdir -p "$USER_PREFIX/share/yugen/bun/bin"
  install -Dm755 "$bin" "$USER_PREFIX/share/yugen/bun/bin/bun"
  rm -rf "$tmp"
  export PATH="$USER_PREFIX/share/yugen/bun/bin:$PATH"
  ok "Bun installé dans $USER_PREFIX/share/yugen/bun/bin/bun"
}

ensure_tui_runtime() {
  tui_runtime_ok && return 0
  ((NO_DOWNLOAD)) && return 1
  ui_tty_ok || return 1
  ui_confirm "L'interface OpenTUI demande Bun (ou Node.js ≥ 26.4). Installer Bun dans ~/.local, sans sudo (~45 Mo) ?" || return 1
  install_bun_user || return 1
  tui_runtime_ok
}

# Copie tui/ dans le cache utilisateur et installe @opentui/core.
# Avec --no-download, seules des dépendances déjà présentes sont utilisées.
tui_prepare() {
  local src="$REPO_DIR/tui" dst="$TUI_DIR"
  [[ -f $src/package.json && -f $src/src/index.ts ]] || return 1
  mkdir -p "$dst" || return 1
  if [[ -d $dst/node_modules/@opentui/core ]] && ((NO_DOWNLOAD)); then
    cp -a "$src/src/." "$dst/src/" 2>/dev/null || true
    return 0
  fi
  ((NO_DOWNLOAD)) && return 1
  cp -a "$src/src" "$src/package.json" "$dst/" || return 1
  [[ -f $src/bun.lock ]] && cp -a "$src/bun.lock" "$dst/"
  case $TUI_RUNTIME in
    bun) (cd "$dst" && bun install --frozen-lockfile --no-progress) >"$LOG_DIR/tui-install.log" 2>&1 ;;
    node) (cd "$dst" && npm install --omit=dev --no-audit --no-fund --loglevel=error) >"$LOG_DIR/tui-install.log" 2>&1 ;;
    *) return 1 ;;
  esac
}

# Lance l'interface : assistant (sauf avec -y), puis installation.
# Retour : code de sortie de l'interface (0, 1, 130) ou 2 si elle est
# inutilisable — l'interface bash prend alors le relais.
launch_opentui() {
  local env_json answers rc=2
  local -a cmd
  env_json=$(mktemp)
  answers=$(mktemp)
  UI_QUIET=1
  detect_pkg_manager
  UI_QUIET=0
  write_env_json "$env_json"
  case $TUI_RUNTIME in
    bun) cmd=(bun "$TUI_DIR/src/index.ts") ;;
    node) cmd=(node --experimental-ffi --disable-warning=ExperimentalWarning "$TUI_DIR/src/index.ts") ;;
  esac
  if ((ASSUME_YES)); then cmd+=(--yes); fi
  "${cmd[@]}" --env "$env_json" --out "$answers" --repo "$REPO_DIR"
  rc=$?
  rm -f "$env_json" "$answers"
  case $rc in
    0 | 1 | 130) return "$rc" ;;
    *) warn "L'interface OpenTUI a échoué (code $rc — voir $LOG_DIR) ; interface bash utilisée à la place." ;;
  esac
  return 2
}

# ── Paquets proposés ────────────────────────────────────────────────
# id|groupe|libellé|détail|requis|défaut. Le statut de chaque élément
# (déjà installé, installable sans root, installable via le gestionnaire
# de paquets) est recalculé à chaque exécution. Aucun champ ne contient
# « | » ni « " » : les chaînes partent telles quelles dans le JSON.
PKG_ITEMS=(
  "base|base|Outils de base Doom|git, ripgrep, fd, clang, make : le socle de Doom Emacs.|1|1"
  "emacs|base|Emacs ≥ 29.1|L'éditeur lui-même. En mode utilisateur, demandez son installation à votre administrateur.|1|1"
  "lsp_c|lang|C / C++ (clangd)|Serveur clangd, fourni avec le paquet clang sous Arch, clangd ou clang-tools-extra ailleurs.|0|1"
  "lsp_python|lang|Python (pyright)|pyright-langserver, par le gestionnaire de paquets ou par npm.|0|1"
  "lsp_ts|lang|TypeScript / JavaScript|typescript-language-server, par le gestionnaire de paquets ou par npm.|0|1"
  "java|lang|Java (JDK + jdtls)|OpenJDK, puis jdtls depuis l'AUR sur Arch (paru ou yay requis).|0|1"
  "lsp_sql|lang|SQL (sqls)|sqls : AUR sur Arch, sinon compilé avec Go.|0|0"
  "font|tools|Polices Nerd Font|JetBrainsMono Nerd Font, Symbols Nerd Font Mono et Symbola (repli Emacs, si disponible), ou téléchargement dans ~/.local/share/fonts.|0|1"
  "tools|tools|Formateurs et linters|shfmt, shellcheck, black, pytest, nosetests, pip et pipenv : ce que « doom doctor » réclame.|0|0"
)

pkg_field() { # pkg_field "ligne" index
  local IFS='|'
  local -a fields
  read -r -a fields <<<"$1"
  printf '%s\n' "${fields[$2]}"
}

has_all() {
  local b
  for b in "$@"; do command -v "$b" >/dev/null 2>&1 || return 1; done
}

font_family_installed() {
  command -v fc-list >/dev/null 2>&1 && fc-list 2>/dev/null | grep -i "JetBrainsMono Nerd" >/dev/null
}

nerd_symbols_installed() {
  command -v fc-list >/dev/null 2>&1 && fc-list 2>/dev/null | grep -i "Symbols Nerd Font Mono" >/dev/null
}

symbola_installed() {
  command -v fc-list >/dev/null 2>&1 && fc-list "" family 2>/dev/null | grep -i "Symbola" >/dev/null
}

pkg_installed() {
  case $1 in
    base) has_all git rg fd cc make ;;
    emacs) emacs_version_ok ;;
    lsp_c) command -v clangd >/dev/null 2>&1 ;;
    lsp_python) command -v pyright-langserver >/dev/null 2>&1 ;;
    lsp_ts) command -v typescript-language-server >/dev/null 2>&1 ;;
    java) has_all java jdtls ;;
    lsp_sql) command -v sqls >/dev/null 2>&1 ;;
    font) font_family_installed && nerd_symbols_installed && symbola_installed ;;
    tools) has_all shfmt shellcheck black pytest pipenv && { command -v nosetests >/dev/null 2>&1 || [[ -x $USER_BIN/nosetests ]]; } ;;
    *) return 1 ;;
  esac
}

# Installable sans privilèges (mode utilisateur).
pkg_user() {
  case $1 in
    base) has_all git cc make ;;
    emacs | lsp_c | java | tools) return 1 ;;
    lsp_python | lsp_ts) command -v npm >/dev/null 2>&1 ;;
    lsp_sql) command -v go >/dev/null 2>&1 ;;
    font) return 0 ;;
    *) return 1 ;;
  esac
}

# Installable via le gestionnaire de paquets (mode système).
pkg_system() {
  case $1 in
    lsp_sql) [[ $PKG_MANAGER == pacman ]] && aur_helper >/dev/null ;;
    *) [[ $PKG_MANAGER != unknown ]] ;;
  esac
}

json_str() { [[ -n $1 ]] && printf '"%s"' "$1" || printf 'null'; }

distro_label() {
  local pretty
  pretty=$(. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-}")
  case $PKG_MANAGER in
    pacman) if is_omarchy; then printf 'Arch / Omarchy (pacman)'; else printf '%s (pacman)' "${pretty:-Arch}"; fi ;;
    apt) printf '%s (apt)' "${pretty:-Debian / Ubuntu}" ;;
    dnf) printf '%s (dnf)' "${pretty:-Fedora}" ;;
    *) printf '%s' "${pretty:-Distribution non reconnue}" ;;
  esac
}

# Décrit l'environnement et les paquets pour l'interface OpenTUI.
write_env_json() {
  local file=$1 item id group label detail req def first=1
  local -a notes=()
  local mode=$INSTALL_MODE
  ((MODE_LOCKED)) || mode=user
  [[ $PKG_MANAGER == unknown ]] && notes+=("Distribution non reconnue : seul le mode utilisateur est disponible.")
  has_sudo || notes+=("sudo est indisponible : seuls les paquets installables sans privilèges le seront.")
  ((NO_DOWNLOAD)) && notes+=("Téléchargements désactivés (--no-download).")
  {
    printf '{\n'
    printf '  "pkgManager": "%s",\n' "$PKG_MANAGER"
    printf '  "distro": "%s",\n' "$(distro_label)"
    printf '  "sudo": %s,\n' "$(has_sudo && printf true || printf false)"
    printf '  "omarchy": %s,\n' "$(is_omarchy && printf true || printf false)"
    printf '  "emacs": %s,\n' "$(v=$(emacs_version) && printf '"%s"' "$v" || printf null)"
    printf '  "emacsOk": %s,\n' "$(emacs_version_ok && printf true || printf false)"
    printf '  "modeLocked": %s,\n' "$([[ $MODE_LOCKED == 1 ]] && printf true || printf false)"
    printf '  "installMode": "%s",\n' "$mode"
    printf '  "defaultEnv": "%s",\n' "$(is_omarchy && printf omarchy || printf standalone)"
    printf '  "noDownload": %s,\n' "$([[ $NO_DOWNLOAD == 1 ]] && printf true || printf false)"
    printf '  "skipSync": %s,\n' "$([[ $SKIP_SYNC == 1 ]] && printf true || printf false)"
    printf '  "aurHelper": %s,\n' "$(h=$(aur_helper) && json_str "$h" || printf null)"
    if ((${#notes[@]})); then
      printf '  "notes": [%s],\n' "$(printf '"%s",' "${notes[@]}" | sed 's/,$//')"
    else
      printf '  "notes": [],\n'
    fi
    printf '  "items": [\n'
    for item in "${PKG_ITEMS[@]}"; do
      id=$(pkg_field "$item" 0)
      group=$(pkg_field "$item" 1)
      label=$(pkg_field "$item" 2)
      detail=$(pkg_field "$item" 3)
      req=$(pkg_field "$item" 4)
      def=$(pkg_field "$item" 5)
      ((first)) || printf ',\n'
      first=0
      printf '    {"id":"%s","group":"%s","label":"%s","detail":"%s","required":%s,"defaultOn":%s,"installed":%s,"user":%s,"system":%s}' \
        "$id" "$group" "$label" "$detail" \
        "$([[ $req == 1 ]] && printf true || printf false)" \
        "$([[ $def == 1 ]] && printf true || printf false)" \
        "$(pkg_installed "$id" && printf true || printf false)" \
        "$(pkg_user "$id" && printf true || printf false)" \
        "$(pkg_system "$id" && printf true || printf false)"
    done
    printf '\n  ]\n}\n'
  } >"$file"
}

# Nom de la variable de sélection d'un paquet : SEL_LSP_PYTHON, etc.
pkg_sel_var() {
  local id=$1
  printf 'SEL_%s' "$(printf '%s' "${id//[!a-z0-9_]/}" | tr '[:lower:]' '[:upper:]')"
}

pkg_selected() { local var; var=$(pkg_sel_var "$1"); [[ ${!var} == 1 ]]; }

# Ni requis ni installable dans le mode courant : l'élément reste décoché.
pkg_locked() {
  [[ $(pkg_field "${PKG_ITEMS[$2]}" 4) == 1 ]] && return 0
  if [[ $INSTALL_MODE == user ]]; then ! pkg_user "$1"; else ! pkg_system "$1"; fi
}

# Applique les réponses de l'interface OpenTUI (KEY=VALUE, une par ligne).
load_answers() {
  local file=${YUGEN_ANSWERS:-} line key value var
  [[ -n $file && -f $file ]] || die "Réponses de l'interface introuvables."
  while IFS= read -r line || [[ -n $line ]]; do
    [[ $line =~ ^YUGEN_[A-Z_]+=[A-Za-z0-9_-]+$ ]] || continue
    key=${line%%=*}
    value=${line#*=}
    case $key in
      YUGEN_INSTALL_MODE) [[ $value == user || $value == system ]] && INSTALL_MODE=$value ;;
      YUGEN_ENV) [[ $value == omarchy || $value == standalone ]] && YUGEN_ENV=$value ;;
      YUGEN_SEL_*)
        var=SEL_${key#YUGEN_SEL_}
        declare -p "$var" >/dev/null 2>&1 || continue
        [[ $value == 0 || $value == 1 ]] || continue
        printf -v "$var" '%s' "$value"
        ;;
    esac
  done <"$file"
  MODE_LOCKED=1
  SELECTION_MADE=1
  ASSUME_YES=1
  NO_DOWNLOAD=${YUGEN_NO_DOWNLOAD:-0}
  SKIP_SYNC=${YUGEN_SKIP_SYNC:-0}
  return 0
}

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
  if [[ $PKG_MANAGER == unknown ]]; then
    INSTALL_MODE=user
    warn "Gestionnaire de paquets inconnu — bascule en mode utilisateur (aucun privilège requis)."
    return 0
  fi
  if ! has_sudo; then
    INSTALL_MODE=user
    warn "sudo indisponible — bascule automatique en mode utilisateur (aucun privilège requis)."
    return 0
  fi
  if ((ASSUME_YES)); then
    INSTALL_MODE=user
    ok "Mode d'installation : user (défaut avec -y ; --system pour forcer le système)"
    return 0
  fi
  section "Mode d'installation"
  local choice
  choice=$(ui_choose "Comment installer yugen ?" \
    "Utilisateur — tout dans votre dossier personnel, aucun sudo (recommandé sans accès root)" \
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
# Les listes suivent la sélection de l'utilisateur (SEL_*, voir PKG_ITEMS).
log_tail() { # log_tail fichier [lignes]
  local file=$1 n=${2:-30}
  [[ -s $file ]] || return 0
  if ((WORKER)); then
    tail -n "$n" "$file" | sed -e 's/[[:cntrl:]]//g' -e 's/\t/ /g' -e 's/^/YUGEN\tinfo\t/' \
      | grep -v '^YUGEN\tinfo\t*$' || true
  else
    tail -n "$n" "$file" >&2
  fi
}

install_deps_pacman() {
  local -a pkgs=()
  ((SEL_BASE)) && pkgs+=(git ripgrep fd clang make)
  if ((SEL_EMACS)) && ! emacs_version_ok; then
    # Sur Omarchy, emacs-wayland est le paquet attendu par l'intégration.
    if is_omarchy && pacman -Si emacs-wayland >/dev/null 2>&1; then pkgs+=(emacs-wayland)
    else pkgs+=(emacs)
    fi
  fi
  ((SEL_LSP_PYTHON)) && pkgs+=(pyright)
  ((SEL_LSP_TS)) && pkgs+=(typescript-language-server)
  ((SEL_JAVA)) && pkgs+=(jdk-openjdk)
  if ((SEL_FONT)); then
    # La police peut déjà être fournie par un paquet voisin (Omarchy installe
    # ttf-jetbrains-mono-nerd-basic) : installer l'autre variante entre en
    # conflit et fait échouer toute la transaction.
    font_family_installed || pkgs+=(ttf-jetbrains-mono-nerd)
    # Symbols Nerd Font Mono fournit les icônes réclamées par « doom doctor ».
    nerd_symbols_installed || pkgs+=(ttf-nerd-fonts-symbols-mono)
  fi
  ((SEL_TOOLS)) && pkgs+=(python-pip python-pipenv shfmt shellcheck python-black python-pytest)
  ((${#pkgs[@]})) || { info "Aucun paquet système à installer."; return 0; }

  # Certains paquets n'existent pas sur toutes les architectures (shellcheck
  # manque sur Arch Linux ARM, par exemple). Un seul nom introuvable fait
  # échouer toute la transaction pacman : on retire les absents, on prévient,
  # et on installe le reste.
  local p
  local -a available=() missing=()
  for p in "${pkgs[@]}"; do
    if pacman -Si "$p" >/dev/null 2>&1; then available+=("$p"); else missing+=("$p"); fi
  done
  if ((${#missing[@]})); then
    warn "Paquets introuvables dans les dépôts — ignorés : ${missing[*]}"
  fi
  ((${#available[@]})) || { info "Aucun paquet disponible à installer."; return 0; }

  # Pas de -Syu : Omarchy interdit les mises à jour système directes (elles
  # doivent passer par « omarchy update »). Une installation ciblée avec -S
  # suffit, sans embarquer tout le système dans la transaction.
  ui_spin "Installation des paquets (pacman)…" "$LOG_DIR/pacman.log" \
    "${SUDO[@]}" pacman -S --needed --noconfirm --noprogressbar "${available[@]}" \
    || { log_tail "$LOG_DIR/pacman.log"; die "pacman a échoué."; }
}

# Paquets Debian/Ubuntu proposés seulement quand ils existent dans les dépôts.
apt_add_if() { apt-cache show "$1" >/dev/null 2>&1 && pkgs+=("$1"); }

install_deps_apt() {
  local -a pkgs=()
  ((SEL_BASE)) && pkgs+=(git ripgrep fd-find clang make)
  if ((SEL_EMACS)) && ! emacs_version_ok; then pkgs+=(emacs); fi
  if ((SEL_LSP_C)); then pkgs+=(clang); fi
  if ((SEL_LSP_PYTHON)); then pkgs+=(nodejs npm); fi
  if ((SEL_LSP_TS)) && ! command -v typescript-language-server >/dev/null 2>&1; then pkgs+=(nodejs npm); fi
  ((SEL_JAVA)) && pkgs+=(default-jdk)
  ((SEL_TOOLS)) && pkgs+=(python3-pip)
  ((${#pkgs[@]})) || { info "Aucun paquet système à installer."; return 0; }
  ui_spin "Mise à jour des dépôts (apt)…" "$LOG_DIR/apt-update.log" \
    "${SUDO[@]}" apt-get update \
    || { log_tail "$LOG_DIR/apt-update.log"; die "apt-get update a échoué."; }
  # clangd est un paquet séparé sur Debian/Ubuntu.
  ((SEL_LSP_C)) && apt_add_if clangd
  if ((SEL_FONT)); then
    apt_add_if fonts-jetbrains-mono
    # Repli Emacs (facultatif) : évite l'avertissement « Symbola » de doom doctor.
    apt_add_if fonts-symbola
  fi
  if ((SEL_TOOLS)); then
    apt_add_if shfmt
    apt_add_if shellcheck
    apt_add_if black
    apt_add_if python3-pytest
    apt_add_if python3-venv
    apt_add_if pipenv
  fi
  ui_spin "Installation des paquets (apt)…" "$LOG_DIR/apt.log" \
    "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${pkgs[@]}" \
    || { log_tail "$LOG_DIR/apt.log"; die "apt-get install a échoué."; }
}

# Paquets Fedora proposés seulement quand ils existent dans les dépôts.
dnf_add_if() { dnf -q list available "$1" >/dev/null 2>&1 && pkgs+=("$1"); }

install_deps_dnf() {
  local -a pkgs=()
  ((SEL_BASE)) && pkgs+=(git ripgrep fd-find clang make)
  if ((SEL_EMACS)) && ! emacs_version_ok; then pkgs+=(emacs); fi
  ((SEL_LSP_C)) && dnf_add_if clang-tools-extra
  if ((SEL_LSP_PYTHON)) || ((SEL_LSP_TS)); then pkgs+=(nodejs npm); fi
  ((SEL_JAVA)) && pkgs+=(java-21-openjdk-devel)
  ((SEL_TOOLS)) && pkgs+=(python3-pip)
  ((${#pkgs[@]})) || { info "Aucun paquet système à installer."; return 0; }
  ((SEL_LSP_PYTHON)) && dnf_add_if pyright
  ((SEL_LSP_TS)) && dnf_add_if typescript-language-server
  if ((SEL_FONT)); then
    # Repli Emacs (facultatif) : évite l'avertissement « Symbola » de doom doctor.
    dnf_add_if gdouros-symbola-fonts
  fi
  if ((SEL_TOOLS)); then
    dnf_add_if shfmt
    dnf_add_if shellcheck
    dnf_add_if python3-black
    dnf_add_if python3-pytest
    dnf_add_if pipenv
  fi
  ui_spin "Installation des paquets (dnf)…" "$LOG_DIR/dnf.log" \
    "${SUDO[@]}" dnf install -y "${pkgs[@]}" \
    || { log_tail "$LOG_DIR/dnf.log"; die "dnf install a échoué."; }
}

# LSP non packagés partout : on complète via npm si un binaire manque.
ensure_npm_lsps_system() {
  local IFS=' '
  local -a need=()
  ((SEL_LSP_PYTHON)) && ! command -v pyright-langserver >/dev/null 2>&1 && need+=(pyright)
  ((SEL_LSP_TS)) && ! command -v typescript-language-server >/dev/null 2>&1 && need+=(typescript-language-server)
  ((${#need[@]})) || return 0
  if ! command -v npm >/dev/null 2>&1; then
    warn "npm absent — LSP Python/TS dégradés (${need[*]} non installés)."
    return 0
  fi
  "${SUDO[@]}" npm install -g "${need[@]}" >"$LOG_DIR/npm-lsp.log" 2>&1 \
    || { log_tail "$LOG_DIR/npm-lsp.log" 10; warn "Échec de l'installation npm de ${need[*]} — LSP Python/TS dégradés."; }
}

aur_helper() {
  local helper
  for helper in paru yay; do
    if command -v "$helper" >/dev/null 2>&1; then
      printf '%s\n' "$helper"
      return 0
    fi
  done
  return 1
}

refresh_sudo() {
  ((${#SUDO[@]})) || return 0
  "${SUDO[@]}" -v >/dev/null 2>&1 || true
}

ensure_sqls_system() {
  ((SEL_LSP_SQL)) || return 0
  command -v sqls >/dev/null 2>&1 && return 0
  # sqls (LSP PostgreSQL) : uniquement via AUR, jamais en silencieux.
  if [[ $PKG_MANAGER != pacman ]]; then
    warn "sqls n'est pas packagé sur cette distribution — le LSP SQL sera dégradé."
    return 0
  fi
  if [[ $EUID -eq 0 ]]; then
    warn "sqls (AUR) : relancez l'installeur en utilisateur, pas en root."
    return 0
  fi
  local helper
  if ! helper=$(aur_helper); then
    warn "Aucun helper AUR (paru/yay) — sqls non installé, LSP SQL dégradé."
    return 0
  fi
  if ((SELECTION_MADE)) || ui_confirm "Installer le serveur LSP SQL (sqls, AUR) via $helper ?"; then
    refresh_sudo
    ui_spin "Installation de sqls depuis l'AUR…" "$LOG_DIR/sqls.log" \
      "$helper" -S --needed --noconfirm sqls \
      || warn "sqls non installé — le LSP SQL sera dégradé."
  else
    warn "sqls non installé — le LSP SQL sera dégradé."
  fi
}

ensure_jdtls_system() {
  ((SEL_JAVA)) || return 0
  command -v jdtls >/dev/null 2>&1 && return 0
  local want=1
  ((SELECTION_MADE)) || want=$(ui_confirm "Installer le serveur LSP Java (jdtls) ?" && printf 1 || printf 0)
  ((want)) || { warn "jdtls non installé — le LSP Java sera dégradé."; return 0; }
  case $PKG_MANAGER in
    apt)
      if apt-cache show jdtls >/dev/null 2>&1; then
        refresh_sudo
        ui_spin "Installation de jdtls…" "$LOG_DIR/jdtls.log" \
          "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y jdtls \
          || warn "jdtls non installé — le LSP Java sera dégradé."
      else
        warn "jdtls n'est pas packagé ici — LSP Java dégradé (Eclipse jdtls, installation manuelle)."
      fi
      ;;
    dnf)
      if dnf -q list available jdtls >/dev/null 2>&1; then
        refresh_sudo
        ui_spin "Installation de jdtls…" "$LOG_DIR/jdtls.log" \
          "${SUDO[@]}" dnf install -y jdtls \
          || warn "jdtls non installé — le LSP Java sera dégradé."
      else
        warn "jdtls n'est pas packagé ici — LSP Java dégradé (Eclipse jdtls, installation manuelle)."
      fi
      ;;
    pacman)
      if [[ $EUID -eq 0 ]]; then
        warn "jdtls (AUR) : relancez l'installeur en utilisateur, pas en root."
        return 0
      fi
      local helper
      if ! helper=$(aur_helper); then
        warn "Aucun helper AUR (paru/yay) — jdtls non installé, LSP Java dégradé."
        return 0
      fi
      refresh_sudo
      ui_spin "Installation de jdtls depuis l'AUR…" "$LOG_DIR/jdtls.log" \
        "$helper" -S --needed --noconfirm jdtls \
        || warn "jdtls non installé — le LSP Java sera dégradé."
      ;;
    *)
      warn "jdtls non installé — le LSP Java sera dégradé."
      ;;
  esac
}

# fd s'appelle fdfind sur Debian/Ubuntu : on restaure le binaire `fd`.
ensure_fd() {
  if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
    mkdir -p "$USER_BIN"
    ln -sf "$(command -v fdfind)" "$USER_BIN/fd"
    warn "fd-find détecté : lien $USER_BIN/fd créé (vérifiez que $USER_BIN est dans votre PATH)."
  fi
}

# Nerd Fonts : packagées sous Arch (mode système), téléchargées sinon.
# $1 = 1 pour forcer le téléchargement dans ~/.local (mode utilisateur).
ensure_nerd_font() {
  local force=${1:-0}
  ((SEL_FONT)) || return 0
  if ((!force)) && [[ $PKG_MANAGER == pacman ]]; then return 0; fi

  # Sans -q : grep lit toute la sortie, sinon fc-list reçoit SIGPIPE et le
  # pipeline échoue sous pipefail alors que la police est bien là.
  local need_text=0 need_icons=0
  font_family_installed || need_text=1
  nerd_symbols_installed || need_icons=1
  ((need_text || need_icons)) || return 0

  if ((NO_DOWNLOAD)); then
    warn "Téléchargements désactivés — installez les Nerd Fonts manuellement."
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl absent — installez les Nerd Fonts manuellement."
    return 0
  fi

  local base=https://github.com/ryanoasis/nerd-fonts/releases/latest/download dest
  if ((need_text)); then
    dest="$FONT_DIR/JetBrainsMono"
    mkdir -p "$dest"
    if curl -fsSL -o "$dest/JetBrainsMono.tar.xz" "$base/JetBrainsMono.tar.xz" \
       && tar -xJf "$dest/JetBrainsMono.tar.xz" -C "$dest" \
       && rm -f "$dest/JetBrainsMono.tar.xz"; then
      ok "JetBrainsMono Nerd Font installée dans $dest"
    else
      warn "Téléchargement de JetBrainsMono Nerd Font échoué — la police système sera utilisée."
    fi
  fi
  if ((need_icons)); then
    dest="$FONT_DIR/NerdFontsSymbolsOnly"
    mkdir -p "$dest"
    if curl -fsSL -o "$dest/NerdFontsSymbolsOnly.tar.xz" "$base/NerdFontsSymbolsOnly.tar.xz" \
       && tar -xJf "$dest/NerdFontsSymbolsOnly.tar.xz" -C "$dest" \
       && rm -f "$dest/NerdFontsSymbolsOnly.tar.xz"; then
      ok "Symbols Nerd Font installée dans $dest"
    else
      warn "Téléchargement de Symbols Nerd Font échoué — les icônes de Doom resteront absentes."
    fi
  fi
  command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true
}

# Police de repli Emacs (facultative) : évite l'avertissement « Symbola » de
# doom doctor. Sur Arch, ttf-symbola-free (AUR, CC0, sans dépendance fontforge)
# est tenté d'abord ; sinon, téléchargement direct dans ~/.local/share/fonts.
# $1 = 1 pour forcer l'installation utilisateur (sans AUR/sudo).
ensure_symbola() {
  local user_only=${1:-0}
  ((SEL_FONT)) || return 0
  symbola_installed && return 0

  if ((!user_only)) && [[ $PKG_MANAGER == pacman ]] && [[ $EUID -ne 0 ]]; then
    local helper
    if helper=$(aur_helper); then
      refresh_sudo
      if ui_spin "Installation de ttf-symbola-free depuis l'AUR…" "$LOG_DIR/symbola.log" \
          "$helper" -S --needed --noconfirm ttf-symbola-free; then
        return 0
      fi
    fi
  fi

  if ((NO_DOWNLOAD)) || ! command -v curl >/dev/null 2>&1; then
    warn "Symbola non installée (police de repli Emacs facultative)."
    return 0
  fi
  local dest="$FONT_DIR/Symbola"
  local url="https://fontlibrary.org/assets/fonts/symbola/cf81aeb303c13ce765877d31571dc5c7/3f379d2c4d719c3c76736f0990fcaee8/SymbolaRegular.ttf"
  mkdir -p "$dest"
  if curl -fsSL -o "$dest/Symbola.ttf" "$url"; then
    command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true
    ok "Symbola installée dans $dest"
  else
    rm -f "$dest/Symbola.ttf"
    warn "Téléchargement de Symbola échoué — police de repli Emacs absente."
  fi
}

# Le paquet shellcheck n'existe pas sur Arch Linux ARM : on récupère le
# binaire statique officiel quand le paquet est introuvable.
ensure_shellcheck() {
  ((SEL_TOOLS)) || return 0
  command -v shellcheck >/dev/null 2>&1 && return 0
  [[ $PKG_MANAGER == pacman ]] || return 0
  local pat
  case $(uname -m) in
    aarch64) pat='linux\.aarch64\.tar\.xz' ;;
    x86_64)  pat='linux\.x86_64\.tar\.xz' ;;
    *) return 0 ;;
  esac
  install_user_tarball_bin koalaman/shellcheck "$pat" shellcheck \
    || warn "shellcheck absent des dépôts et non téléchargé — linting sh dégradé."
}

# nose n'est plus packagé sur Arch et les distributions récentes (remplacé par
# pynose, compatible Python 3.12+). On l'installe dans un venv isolé pour
# respecter PEP 668 et satisfaire « doom doctor » (:lang python).
ensure_nosetests() {
  ((SEL_TOOLS)) || return 0
  if command -v nosetests >/dev/null 2>&1 || [[ -x $USER_BIN/nosetests ]]; then
    return 0
  fi
  if ((NO_DOWNLOAD)); then
    warn "Téléchargements désactivés — nosetests non installé (pynose)."
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    warn "python3 absent — nosetests non installé."
    return 0
  fi
  local venv="$USER_PREFIX/share/yugen/pynose"
  mkdir -p "$USER_BIN" "$(dirname "$venv")"
  if ui_spin "Installation de nosetests (pynose)…" "$LOG_DIR/pynose.log" \
      bash -c 'python3 -m venv "$1" && "$1/bin/pip" install --quiet --upgrade pynose' _ "$venv" \
     && [[ -x $venv/bin/nosetests ]]; then
    ln -sf "$venv/bin/nosetests" "$USER_BIN/nosetests"
    ok "nosetests installé dans $USER_BIN/nosetests"
  else
    warn "Échec de l'installation de pynose — nosetests absent (avertissement bénin dans doom doctor)."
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
    if ((WORKER)); then
      # Le mot de passe a été demandé pendant la préparation, terminal rendu :
      # ici, sudo n'a plus le droit de questionner.
      sudo -n -v || die "Le cachet sudo a expiré — relancez l'installeur pour ressaisir le mot de passe."
      SUDO=(sudo -n)
    else
      info "Validation de l'accès sudo (le mot de passe est demandé une seule fois)."
      sudo -v || die "Authentification sudo refusée."
      SUDO=(sudo)
    fi
  else
    SUDO=()
  fi
  case $PKG_MANAGER in
    pacman) install_deps_pacman ;;
    apt)    install_deps_apt ;;
    dnf)    install_deps_dnf ;;
  esac
  ensure_npm_lsps_system
  ensure_fd
  ensure_nerd_font 0
  ensure_symbola 0
  ensure_jdtls_system
  ensure_sqls_system
  ensure_shellcheck
  ensure_nosetests
  if ((SEL_LSP_C)) && ! command -v clangd >/dev/null 2>&1; then
    warn "clangd absent — le LSP C sera dégradé (paquet clang ou clang-tools-extra)."
  fi
  ok "Dépendances système prêtes."
}

# ── Mode utilisateur : tout dans le dossier personnel, sans sudo ───
ensure_user_path() {
  mkdir -p "$USER_BIN" "$NPM_PREFIX/bin"
  case ":$PATH:" in
    *":$USER_BIN:"*) ;;
    *) export PATH="$USER_BIN:$PATH" ;;
  esac

  local marker=$PATH_MARKER line primary_rc
  local -a rcs=()
  case ${SHELL:-} in
    *fish)
      mkdir -p "$HOME/.config/fish"
      primary_rc="$HOME/.config/fish/config.fish"
      rcs+=("$primary_rc")
      # shellcheck disable=SC2016  # littéral : fish développe $HOME lui-même
      line='fish_add_path "$HOME/.local/bin"'
      ;;
    *zsh)
      primary_rc="$HOME/.zshrc"
      rcs+=("$HOME/.zshrc" "$HOME/.profile")
      line=$YUGEN_PATH_LINE
      ;;
    *)
      primary_rc="$HOME/.bashrc"
      rcs+=("$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile")
      line=$YUGEN_PATH_LINE
      ;;
  esac

  local rc touched=0
  for rc in "${rcs[@]}"; do
    [[ -e $rc ]] || continue
    touched=1
    if grep -qF "$marker" "$rc" 2>/dev/null; then continue; fi
    {
      printf '\n%s\n' "$marker"
      printf '%s\n' "$line"
      printf '%s\n' '# <<< yugen <<<'
    } >>"$rc"
    ok "PATH complété dans $rc"
  done
  if ((!touched)); then
    {
      printf '%s\n' "$marker"
      printf '%s\n' "$line"
      printf '%s\n' '# <<< yugen <<<'
    } >>"$primary_rc"
    ok "PATH complété dans $primary_rc"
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
    | grep -E "$2\$" | head -n1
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
     || ! tar -xf "$tmp/pkg.tar.gz" -C "$tmp"; then
    warn "Téléchargement de $bin échoué."
    rm -rf "$tmp"
    return 1
  fi
  found=$(find "$tmp" -type f -name "$bin" -perm -u+x -print -quit 2>/dev/null)
  [[ -n $found ]] || found=$(find "$tmp" -type f -name "$bin" -print -quit 2>/dev/null)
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
  local IFS=' '
  local -a need=()
  ((SEL_LSP_PYTHON)) && ! command -v pyright-langserver >/dev/null 2>&1 && need+=(pyright)
  ((SEL_LSP_TS)) && ! command -v typescript-language-server >/dev/null 2>&1 && need+=(typescript-language-server)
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
  ((SEL_LSP_SQL)) || return 0
  command -v sqls >/dev/null 2>&1 && return 0
  if ! command -v go >/dev/null 2>&1; then
    warn "sqls : ni paquet système ni Go — le LSP SQL sera dégradé."
    return 0
  fi
  if ((NO_DOWNLOAD)); then
    warn "Téléchargements désactivés — sqls non compilé."
    return 0
  fi
  if ((SELECTION_MADE)) || ui_confirm "Compiler sqls (LSP SQL) via Go dans $USER_BIN ?"; then
    ui_spin "Compilation de sqls…" "$LOG_DIR/sqls.log" \
      env GOBIN="$USER_BIN" GOFLAGS=-mod=mod \
      go install github.com/lighttiger2505/sqls@latest \
      || warn "Compilation de sqls échouée — le LSP SQL sera dégradé."
  fi
}

emacs_version() {
  command -v emacs >/dev/null 2>&1 || return 1
  emacs --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+' | head -n1 || true
}

emacs_version_ok() {
  local v
  v=$(emacs_version) || return 1
  [[ -n $v ]] || return 1
  awk -v v="$v" 'BEGIN { exit !(v + 0 >= 29.1) }'
}

# Outils système réellement utiles à la sélection : inutile d'alarmer sur
# npm quand aucun LSP Python/JS n'est demandé, ni sur clangd sans le C/C++.
report_system_tools() {
  local IFS=' '
  local -a need=(rg fd cc make) absent=() pkgs=()
  ((SEL_LSP_C)) && need+=(clangd)
  # npm (et Python) ne manquent vraiment que si le LSP demandé l'est aussi.
  local py_missing=0 ts_missing=0
  if ((SEL_LSP_PYTHON)) && ! command -v pyright-langserver >/dev/null 2>&1; then
    py_missing=1
  fi
  if ((SEL_LSP_TS)) && ! command -v typescript-language-server >/dev/null 2>&1; then
    ts_missing=1
  fi
  ((py_missing || ts_missing)) && need+=(npm)
  ((py_missing)) && need+=(python3)
  local b
  for b in "${need[@]}"; do
    command -v "$b" >/dev/null 2>&1 || absent+=("$b")
  done
  ((${#absent[@]})) || return 0
  for b in "${absent[@]}"; do
    case $PKG_MANAGER:$b in
      pacman:rg) pkgs+=(ripgrep) ;;            pacman:fd) pkgs+=(fd) ;;
      pacman:cc | pacman:clangd) pkgs+=(clang) ;; pacman:make) pkgs+=(make) ;;
      pacman:npm) pkgs+=(nodejs npm) ;;        pacman:python3) pkgs+=(python) ;;
      apt:rg) pkgs+=(ripgrep) ;;               apt:fd) pkgs+=(fd-find) ;;
      apt:cc) pkgs+=(gcc) ;;                   apt:clangd) pkgs+=(clangd) ;;
      apt:make) pkgs+=(make) ;;                apt:npm) pkgs+=(nodejs npm) ;;
      apt:python3) pkgs+=(python3) ;;
      dnf:rg) pkgs+=(ripgrep) ;;               dnf:fd) pkgs+=(fd-find) ;;
      dnf:cc) pkgs+=(gcc) ;;                   dnf:clangd) pkgs+=(clang-tools-extra) ;;
      dnf:make) pkgs+=(make) ;;                dnf:npm) pkgs+=(nodejs npm) ;;
      dnf:python3) pkgs+=(python3) ;;
    esac
  done
  warn "Outils système absents : ${absent[*]}"
  warn "Ces paquets nécessitent un administrateur ; demandez-les, ou installez-les vous-même :"
  case $PKG_MANAGER in
    pacman) info "sudo pacman -S ${pkgs[*]}" ;;
    apt)    info "sudo apt install ${pkgs[*]}" ;;
    dnf)    info "sudo dnf install ${pkgs[*]}" ;;
    *)      info "(gestionnaire de paquets non reconnu)" ;;
  esac
}

install_deps_user() {
  section "Dépendances utilisateur (aucun sudo)"
  info "Outils utilisateur dans $USER_PREFIX — Doom et la configuration restent dans votre dossier personnel."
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
  if ((SEL_JAVA)) && ! command -v jdtls >/dev/null 2>&1; then
    warn "jdtls absent — le LSP Java restera dégradé (paquet AUR jdtls ou Eclipse jdtls manuel)."
  fi

  # 4) Polices.
  ensure_nerd_font 1
  ensure_symbola 1

  # 5) Ce qui reste impossible sans administrateur : on le dit clairement.
  report_system_tools
  if ! emacs_version_ok; then
    warn "Emacs (≥ 29.1) est absent ou trop ancien — « doom sync » sera reporté."
    warn "Options sans sudo : flatpak --user install flathub org.gnu.emacs,"
    warn "ou demandez l'installation d'emacs à votre administrateur."
    SKIP_SYNC=1
  fi
  ok "Installation utilisateur terminée."
}

install_deps() {
  if [[ $INSTALL_MODE == user ]]; then install_deps_user; else install_deps_system; fi
}

# ui_checklist "entête" — coche ou décoche les paquets de PKG_ITEMS.
# Le résultat va dans les variables SEL_* ; retourne 1 si l'utilisateur annule.
ui_checklist() {
  local header=$1
  local -a ids=()
  local item id i
  for item in "${PKG_ITEMS[@]}"; do ids+=("$(pkg_field "$item" 0)"); done
  local n=${#ids[@]} cur=0 drawn=0 key var label mark status locked required
  ((n)) || return 0
  ui_cursor_hide
  while :; do
    if ((drawn)); then printf '\e[%dA\e[J' "$drawn" >"$UI_OUT"; fi
    printf '%s%s%s%s\n' "$ROSE" "$BOLD" "$header" "$R" >"$UI_OUT"
    drawn=1
    for ((i = 0; i < n; i++)); do
      id=${ids[i]}
      var=$(pkg_sel_var "$id")
      label=$(pkg_field "${PKG_ITEMS[i]}" 2)
      locked=0
      pkg_locked "$id" "$i" && locked=1
      required=0
      [[ $(pkg_field "${PKG_ITEMS[i]}" 4) == 1 ]] && required=1
      status=''
      if pkg_installed "$id"; then status='installé'
      elif ((required)); then status='requis'
      elif ((locked)); then
        if [[ $INSTALL_MODE == user ]]; then status='root requis'; else status='indisponible'; fi
      fi
      if ((i == cur)); then mark="  $ROSE❯$R "; else mark='    '; fi
      if ((required)) || [[ ${!var} == 1 && $locked == 0 ]]; then
        printf '%s%s[x]%s %s' "$mark" "$ROSE" "$R" "$label" >"$UI_OUT"
      else
        printf '%s%s[ ]%s %s' "$mark" "$DIM" "$R" "$label" >"$UI_OUT"
      fi
      [[ -z $status ]] || printf ' %s(%s)%s' "$DIM" "$status" "$R" >"$UI_OUT"
      printf '\n' >"$UI_OUT"
      drawn=$((drawn + 1))
    done
    printf '%sespace cocher · a tout · n aucun · entrée continuer · échap annuler%s\n' "$DIM" "$R" >"$UI_OUT"
    drawn=$((drawn + 1))
    ui_key
    key=$UI_KEY
    case $key in
      up | k) cur=$(((cur - 1 + n) % n)) ;;
      down | j) cur=$(((cur + 1) % n)) ;;
      space)
        id=${ids[cur]}
        var=$(pkg_sel_var "$id")
        pkg_locked "$id" "$cur" || printf -v "$var" '%s' "$(( ${!var} ^ 1 ))"
        ;;
      a | A | n | N)
        local want=1
        [[ $key == n || $key == N ]] && want=0
        for ((i = 0; i < n; i++)); do
          pkg_locked "${ids[i]}" "$i" && continue
          var=$(pkg_sel_var "${ids[i]}")
          printf -v "$var" '%s' "$want"
        done
        ;;
      enter) break ;;
      esc | q | Q)
        printf '\e[%dA\e[J' "$drawn" >"$UI_OUT"
        ui_cursor_show
        return 1
        ;;
    esac
  done
  printf '\e[%dA\e[J' "$drawn" >"$UI_OUT"
  ui_cursor_show
  # Ce qui n'est pas installable dans ce mode est retiré de la sélection.
  for ((i = 0; i < n; i++)); do
    [[ $(pkg_field "${PKG_ITEMS[i]}" 4) == 1 ]] && continue
    if pkg_locked "${ids[i]}" "$i"; then
      var=$(pkg_sel_var "${ids[i]}")
      printf -v "$var" '%s' 0
    fi
  done
  return 0
}

# Demande les paquets à installer (interfaces bash et gum) ; en mode
# plain ou avec -y, les valeurs par défaut de PKG_ITEMS s'appliquent.
choose_packages() {
  ((SELECTION_MADE)) && return 0
  if ((ASSUME_YES)) || [[ $UI_MODE == plain ]] || ! ui_tty_ok; then
    # Sans question, les défauts de PKG_ITEMS s'appliquent — mais on retire
    # ce qui n'est pas installable dans ce mode (même règle que l'interface),
    # sinon un mode utilisateur réclame npm ou clangd à l'administrateur.
    local i id var
    for i in "${!PKG_ITEMS[@]}"; do
      [[ $(pkg_field "${PKG_ITEMS[i]}" 4) == 1 ]] && continue
      id=$(pkg_field "${PKG_ITEMS[i]}" 0)
      pkg_locked "$id" "$i" || continue
      pkg_installed "$id" && continue
      var=$(pkg_sel_var "$id")
      printf -v "$var" '%s' 0
    done
    return 0
  fi
  section "Paquets"
  ui_checklist "Quels paquets installer ?" || die "Installation annulée."
  SELECTION_MADE=1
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
  # Les modules de Doom vivent dans un sous-module (sources/doom+) qu'un
  # clone superficiel n'emporte pas : sans eux, « doom sync » n'installe que
  # le cœur de Doom, sans aucun module.
  ui_spin "Récupération des modules de Doom…" "$LOG_DIR/doom-modules.log" \
    git -C "$DOOM_DIR" submodule update --init --depth 1 \
    || die "Les modules de Doom n'ont pas pu être récupérés."
  ensure_user_path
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

omarchy_theme_ready() {
  local f
  for f in "$HOME/.local/state/omarchy/current/theme/omarchy-colors.el" \
           "$HOME/.config/omarchy/current/theme/omarchy-colors.el"; do
    [[ -f $f ]] && return 0
  done
  return 1
}

setup_omarchy() {
  section "Intégration Omarchy"
  if command -v omarchy-emacs-setup >/dev/null 2>&1; then
    info "Configuration d'omarchy-emacs (shim, thème et hooks)…"
    if ui_spin "omarchy-emacs-setup…" "$LOG_DIR/omarchy-setup.log" \
        bash -c 'omarchy-emacs-setup </dev/null'; then
      if [[ -f "$DOOM_DIR/themes/omarchy-theme.el" ]] && omarchy_theme_ready; then
        ok "omarchy-emacs configuré — thème et police synchronisés."
      else
        warn "omarchy-emacs configuré, mais le thème courant n'est pas encore généré."
        warn "Le thème autonome yugen sera utilisé jusque-là ; changez de thème (omarchy-theme-set) puis omarchy-restart-emacs."
      fi
    else
      warn "omarchy-emacs-setup a échoué — voir $LOG_DIR/omarchy-setup.log."
      warn "L'intégration Omarchy restera partielle ; le thème autonome reste disponible."
    fi
    return 0
  fi

  local dest="$USER_PREFIX/share/yugen/omarchy-emacs"
  warn "Paquet omarchy-emacs absent : clonage du dépôt de référence (documentation)."
  if [[ -d $dest/.git ]]; then
    git -C "$dest" pull --ff-only || warn "Mise à jour du dépôt omarchy-emacs ignorée."
  else
    mkdir -p "$(dirname "$dest")"
    git clone --depth 1 https://github.com/scottjones/omarchy-emacs "$dest" \
      || warn "Clonage du dépôt omarchy-emacs échoué."
  fi
  warn "Pour la synchronisation thème/police, installez le paquet omarchy-emacs :"
  warn "  yay -S omarchy-emacs && omarchy-emacs-setup"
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
    warn "Emacs (≥ 29.1) absent ou trop ancien — « doom sync » est reporté."
    warn "Installez Emacs ≥ 29.1 puis relancez « doom sync »."
    return 0
  fi
  if ((SKIP_SYNC)); then
    warn "« doom sync » ignoré (--skip-sync)."
    return 0
  fi
  section "Compilation"
  if ! ui_spin "doom sync (première compilation des paquets)…" "$LOG_DIR/doom-sync.log" \
       "$DOOM_DIR/bin/doom" sync; then
    # Une synchronisation peut échouer sur un dépôt transitoirement
    # inaccessible ou un build interrompu ; une seconde passe suffit
    # presque toujours, et évite de faire tout réinstaller.
    warn "Première synchronisation échouée — nouvelle tentative…"
    ui_spin "doom sync (nouvelle tentative)…" "$LOG_DIR/doom-sync-retry.log" \
      "$DOOM_DIR/bin/doom" sync \
      || { tail -n 30 "$LOG_DIR/doom-sync-retry.log" >&2; die "doom sync a échoué."; }
  fi
  ok "doom sync terminé."
}

# Si le daemon emacs.service tourne déjà (cas par défaut sur Omarchy), on le
# redémarre pour qu'il charge la nouvelle configuration et les hooks Omarchy.
restart_emacs_daemon_if_active() {
  command -v systemctl >/dev/null 2>&1 || return 0
  if systemctl --user is-active --quiet emacs.service 2>/dev/null; then
    ui_spin "Redémarrage du daemon Emacs (emacs.service)…" "$LOG_DIR/emacs-daemon.log" \
      systemctl --user restart emacs.service \
      || warn "Impossible de redémarrer emacs.service — lancez : systemctl --user restart emacs.service"
  fi
}

final_message() {
  local mode_label
  if [[ $INSTALL_MODE == user ]]; then mode_label="mode utilisateur ($USER_BIN)"; else mode_label="mode système"; fi
  if ((HAS_GUM)); then
    gum style --foreground 120 --border rounded --border-foreground 120 \
      --padding "1 3" "✔ yugen est prêt." \
      "Installation : $mode_label" \
      "Lancez : $USER_BIN/doom doctor · puis : emacs" \
      "(nouveau terminal ou source du rc pour le PATH)"
    return 0
  fi
  if [[ $UI_MODE == plain ]]; then
    ok "yugen est prêt ($mode_label) — lancez : $USER_BIN/doom doctor, puis emacs"
    ok "Nouveau terminal (ou source du fichier rc) pour que le PATH soit actif."
    return 0
  fi
  ui_box "yugen est prêt" \
    "Installation : $mode_label" \
    "Thème : $YUGEN_ENV" \
    "" \
    "Étape suivante : $USER_BIN/doom doctor" \
    "puis            : emacs" \
    "" \
    "Nouveau terminal (ou source du rc) pour le PATH."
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
  check_line "emacs (≥29.1)" emacs
  check_line "ripgrep" rg
  check_line "fd" fd fdfind
  check_line "compilateur C" cc gcc clang
  check_line "clangd" clangd
  check_line "make" make
  check_line "node / npm" npm
  check_line "python3" python3
  check_line "go (sqls)" go
  check_line "pyright" pyright pyright-langserver
  check_line "typescript-ls" typescript-language-server
  check_line "jdtls (Java)" jdtls
  check_line "sqls (SQL)" sqls
  check_line "curl" curl
  check_line "fontconfig" fc-cache fc-list
  check_line "gum (optionnel)" gum
  if tui_runtime_ok; then
    printf '  %s%s%s %s✔%s %s\n' "$BOLD" "$(ui_pad "OpenTUI (runtime)" 18)" "$R" "$GREEN" "$R" "$TUI_RUNTIME"
  else
    printf '  %s%s%s %s●%s %s\n' "$BOLD" "$(ui_pad "OpenTUI (runtime)" 18)" "$R" "$YELLOW" "$R" "absent — interface bash, ou Bun installé à la demande"
  fi
  echo
  printf '  %s%s%s\n' "$BOLD" "Gestionnaire de paquets : ${PKG_MANAGER:-inconnu}" "$R"
  if is_omarchy; then
    printf '  %s%s%s\n' "$BOLD" "Omarchy : détecté" "$R"
  else
    printf '  %s%s%s\n' "$BOLD" "Omarchy : non détecté" "$R"
  fi
  echo
  if [[ $PKG_MANAGER == unknown ]]; then
    printf '  Mode conseillé : %sutilisateur%s — gestionnaire inconnu → ./install.sh --no-sudo\n' "$GREEN" "$R"
  elif has_sudo; then
    printf '  Mode conseillé : %sutilisateur%s (recommandé) ou %ssystème%s (sudo disponible)\n' "$GREEN" "$R" "$GREEN" "$R"
  else
    printf '  Mode conseillé : %sutilisateur%s — sudo indisponible → ./install.sh --no-sudo\n' "$GREEN" "$R"
  fi
  if ! emacs_version_ok; then
    printf '  %sEmacs absent ou < 29.1 : « doom sync » ne pourra pas être exécuté.%s\n' "$YELLOW" "$R"
  fi
}

# ── Amorçage : script téléchargé seul ──────────────────────────────
# Le fichier a été récupéré sans le reste du dépôt (curl … | bash). On
# clone le dépôt dans ~/.local/share/yugen/repo — ou on le met à jour — puis
# on relance l'installeur depuis ce clone, avec les mêmes options.
bootstrap_needed() { [[ ! -f $REPO_DIR/doom/config.el ]]; }

bootstrap_from_github() {
  command -v git >/dev/null 2>&1 || die "git est requis pour récupérer yugen ($REPO_URL)."
  if [[ -d $REPO_CACHE/.git && -f $REPO_CACHE/install.sh && -f $REPO_CACHE/doom/config.el ]]; then
    info "Mise à jour de yugen dans $REPO_CACHE…"
    git -C "$REPO_CACHE" pull --ff-only --quiet >/dev/null 2>&1 \
      || warn "Dépôt local non mis à jour (modifications locales ou hors ligne)."
  else
    if [[ -e $REPO_CACHE ]]; then
      # Rien n'est supprimé : un dossier qui n'est pas le nôtre est mis de côté.
      local aside
      aside="$HOME/.local/share/yugen/backups/$(date +%Y%m%d-%H%M%S)-repo"
      mkdir -p "$(dirname "$aside")"
      mv "$REPO_CACHE" "$aside"
      warn "« $REPO_CACHE » n'était pas un clone de yugen : déplacé vers $aside."
    fi
    mkdir -p "$(dirname "$REPO_CACHE")"
    info "Téléchargement de yugen depuis $REPO_URL…"
    git clone --quiet --depth 1 "$REPO_URL" "$REPO_CACHE" || die "Impossible de cloner $REPO_URL."
  fi
  # L'entrée standard est le tube déjà lu par bash : on rend le terminal à
  # l'installeur pour qu'il puisse poser ses questions.
  if ui_tty_ok; then
    exec bash "$REPO_CACHE/install.sh" "$@" </dev/tty
  fi
  exec bash "$REPO_CACHE/install.sh" "$@"
}

# ── Mode travailleur (piloté par l'interface OpenTUI) ───────────────
# Les réponses sont déjà connues (load_answers) : plus aucune question,
# et chaque étape est annoncée sur stdout pour l'interface.
SUDO_KEEPALIVE=""

worker_cleanup() {
  if [[ -n $SUDO_KEEPALIVE ]]; then
    kill "$SUDO_KEEPALIVE" 2>/dev/null || true
    SUDO_KEEPALIVE=""
  fi
}

# Préparation, exécutée terminal rendu : le seul moment où sudo peut
# demander son mot de passe. L'installation se déroule ensuite interface
# visible, sans aucune question.
worker_prepare() {
  WORKER=1
  R='' BOLD='' DIM='' GREEN='' YELLOW='' CYAN='' RED='' ROSE=''
  load_answers
  UI_QUIET=1
  detect_pkg_manager
  UI_QUIET=0
  if [[ $INSTALL_MODE == system && $EUID -ne 0 ]]; then
    if ! command -v sudo >/dev/null 2>&1; then
      printf '%s\n' "Le mode système requiert sudo. Relancez avec --no-sudo pour installer sans privilèges." >&2
      exit 1
    fi
    printf '%s\n' "Validation de l'accès sudo (le mot de passe est demandé une seule fois)."
    sudo -v || { printf '%s\n' "Authentification sudo refusée." >&2; exit 1; }
  fi
}

run_worker() {
  WORKER=1
  R='' BOLD='' DIM='' GREEN='' YELLOW='' CYAN='' RED='' ROSE=''
  load_answers
  UI_QUIET=1
  detect_pkg_manager
  UI_QUIET=0
  ui_emit log "$LOG_DIR"
  # Les grandes étapes, annoncées à l'interface pour sa barre de progression.
  local -a phases=("Dépendances" "Configuration" "Doom Emacs")
  [[ $YUGEN_ENV == omarchy ]] && phases+=("Thème Omarchy")
  emacs_version_ok && ((!SKIP_SYNC)) && phases+=("Compilation")
  ui_emit plan "$(IFS='|'; printf '%s' "${phases[*]}")"
  if [[ $INSTALL_MODE == system && $EUID -ne 0 ]]; then
    # sudo ne doit plus rien demander pendant l'installation (interface
    # visible) : son cachet est rafraîchi en tâche de fond, et toute demande
    # de mot de passe devient une erreur claire plutôt qu'un écran illisible.
    (while :; do sleep 60; sudo -n -v 2>/dev/null || exit 0; done) >/dev/null 2>&1 &
    SUDO_KEEPALIVE=$!
    trap worker_cleanup EXIT
  fi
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
  restart_emacs_daemon_if_active
  ui_emit end 'ok'
  return 0
}

# ── Programme principal ─────────────────────────────────────────────
main() {
  parse_args "$@"
  if [[ $EUID -eq 0 && -n ${SUDO_USER:-} ]]; then
    die "Ne lancez pas ./install.sh avec sudo : relancez-le en utilisateur, il appellera sudo si nécessaire."
  fi
  if ((WORKER)); then
    if [[ ${YUGEN_PREPARE:-0} == 1 ]]; then worker_prepare; else run_worker; fi
    return
  fi
  # --help est déjà traité par parse_args ; --check n'a besoin que de ce script.
  if ((CHECK_ONLY)); then
    ui_init
    banner
    check_environment
    return 0
  fi
  if bootstrap_needed; then bootstrap_from_github "$@"; return 0; fi
  ui_init

  # Interface OpenTUI : runtime présent, ou Bun proposé à l'installation.
  if ((OPENTUI_OFFER)); then
    banner
    if ensure_tui_runtime; then UI_MODE=opentui; fi
  fi
  if [[ $UI_MODE == opentui ]]; then
    local rc=0
    if tui_prepare; then
      launch_opentui || rc=$?
      [[ $rc != 130 ]] || printf 'Installation annulée.\n' >&2
      return "$rc"
    fi
    if ((NO_DOWNLOAD)); then
      warn "Téléchargements désactivés : les dépendances d'OpenTUI ne sont pas encore en cache — interface bash utilisée."
    else
      warn "OpenTUI n'a pas pu être préparé (voir $LOG_DIR/tui-install.log) — interface bash utilisée."
    fi
    UI_MODE=tui
  fi

  banner
  detect_pkg_manager
  choose_install_mode
  detect_environment
  choose_packages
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
  restart_emacs_daemon_if_active
  echo
  final_message
}

# Permet de sourcer le script pour tester les fonctions sans l'exécuter.
# Lu depuis un tube (curl … | bash), BASH_SOURCE est vide : c'est bien une
# exécution. main est appelée dans une condition pour que son code de sortie
# (130 pour une annulation, 1 pour un échec) remonte sans déclencher le piège ERR.
if [[ -z ${BASH_SOURCE[0]:-} || ${BASH_SOURCE[0]} == "${0}" ]]; then
  rc=0
  main "$@" || rc=$?
  trap - ERR
  exit "$rc"
fi
