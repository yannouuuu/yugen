#!/usr/bin/env bash
# ── yugen ────────────────────────────────────────────────────────────
#  幽玄 · Installateur interactif — Doom Emacs
#  Supporte : Arch / Omarchy (pacman), Debian / Ubuntu (apt), Fedora (dnf)
#  Usage : ./install.sh
# ─────────────────────────────────────────────────────────────────────

set -Eeuo pipefail
IFS=$'\n\t'

# ── Chemins ──────────────────────────────────────────────────────────
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
DOOM_DIR="$HOME/.config/emacs"
DOOM_D="$HOME/.config/doom"
ENV_FILE="$DOOM_D/.yugen-env"
BACKUP_DIR="$HOME/.local/share/yugen/backups/$(date +%Y%m%d-%H%M%S)"
LOG_DIR="$(mktemp -d)"
YUGEN_ENV="standalone"
PKG_MANAGER=""
if [[ $EUID -eq 0 ]]; then SUDO=()
elif command -v sudo >/dev/null 2>&1; then SUDO=(sudo)
else SUDO=(); fi

# ── Journalisation colorée (fonctionne aussi sans gum) ──────────────
if [[ -t 1 ]]; then
  R=$'\e[0m' GREEN=$'\e[32m' YELLOW=$'\e[33m' CYAN=$'\e[36m' RED=$'\e[31m'
else
  R='' GREEN='' YELLOW='' CYAN='' RED=''
fi
info() { printf '%s▸%s %s\n' "$CYAN"   "$R" "$*"; }
ok()   { printf '%s✔%s %s\n' "$GREEN"  "$R" "$*"; }
warn() { printf '%s●%s %s\n' "$YELLOW" "$R" "$*"; }
die()  { printf '%s✘ %s%s\n' "$RED"    "$*" "$R" >&2; exit 1; }

on_error() {
  set +e
  printf '%s✘ Échec à la ligne %s — logs : %s%s\n' "$RED" "$1" "$LOG_DIR" "$R" >&2
  if (( HAS_GUM )); then
    gum style --foreground 210 --border rounded --border-foreground 210 \
      --padding "1 3" " Installation interrompue. Rien n'a été supprimé sans votre accord."
  fi
  exit 1
}
trap 'on_error $LINENO' ERR

# ── Couche UI : gum si présent, repli textuel sinon ─────────────────
HAS_GUM=0
ui_confirm() { # 0 si oui
  if (( HAS_GUM )); then gum confirm --affirmative "Oui" --negative "Non" "$1"
  else
    local r; read -rp "$1 [y/N] " r; [[ $r =~ ^[Yy] ]]
  fi
}
ui_choose() { # affiche les choix, retourne celui de l'utilisateur
  if (( HAS_GUM )); then gum choose "$@"
  else
    local i=1 o; for o in "$@"; do info "$i) $o"; ((i++)); done
    local n; read -rp "#? " n
    local arr=("$@"); printf '%s\n' "${arr[$((n - 1))]}"
  fi
}
ui_spin() { # ui_spin "titre" -- cmd…
  local title=$1; shift
  if (( HAS_GUM )); then gum spin --spinner dot --title "$title" -- "$@"
  else info "$title"; "$@"; fi
}

banner() {
  if (( HAS_GUM )); then
    gum style --border double --border-foreground 212 --foreground 218 \
      --align center --padding "1 4" "yugen" "幽玄 · configuration Doom Emacs"
  else
    echo "=== yugen — configuration Doom Emacs ==="
  fi
}

# ── Détection du gestionnaire de paquets ────────────────────────────
detect_pkg_manager() {
  if command -v pacman >/dev/null 2>&1; then PKG_MANAGER=pacman
  elif command -v apt-get >/dev/null 2>&1; then PKG_MANAGER=apt
  elif command -v dnf >/dev/null 2>&1; then PKG_MANAGER=dnf
  else
    die "Distribution non supportée — pacman, apt-get ou dnf requis."
  fi
  ok "Gestionnaire de paquets : $PKG_MANAGER"
}

bootstrap_gum() {
  command -v gum >/dev/null 2>&1 && { HAS_GUM=1; return 0; }
  if [[ $PKG_MANAGER == pacman ]] && ui_confirm "gum est introuvable. L'installer via pacman ?"; then
    "${SUDO[@]}" pacman -S --needed --noconfirm gum && HAS_GUM=1
  else
    warn "gum indisponible — l'installeur continue en mode texte."
  fi
}

# ── Dépendances par distribution ────────────────────────────────────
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
  apt-cache show fonts-jetbrains-mono >/dev/null 2>&1 && pkgs+=(fonts-jetbrains-mono)
  "${SUDO[@]}" apt-get update >"$LOG_DIR/apt-update.log" 2>&1 \
    || { tail -n 30 "$LOG_DIR/apt-update.log" >&2; die "apt-get update a échoué."; }
  "${SUDO[@]}" DEBIAN_FRONTEND=noninteractive apt-get install -y "${pkgs[@]}" \
    >"$LOG_DIR/apt.log" 2>&1 || { tail -n 30 "$LOG_DIR/apt.log" >&2; die "apt-get install a échoué."; }
}

install_deps_dnf() {
  local pkgs=(git ripgrep fd-find clang make python3-pip nodejs npm java-21-openjdk-devel)
  # pyright et typescript-language-server sont packagés sur Fedora récentes.
  dnf -q list available pyright >/dev/null 2>&1 && pkgs+=(pyright)
  dnf -q list available typescript-language-server >/dev/null 2>&1 && pkgs+=(typescript-language-server)
  "${SUDO[@]}" dnf install -y "${pkgs[@]}" \
    >"$LOG_DIR/dnf.log" 2>&1 || { tail -n 30 "$LOG_DIR/dnf.log" >&2; die "dnf install a échoué."; }
}

# LSP non packagés partout : on complète via npm si un binaire manque.
ensure_npm_lsps() {
  local need=()
  command -v pyright >/dev/null 2>&1 || need+=(pyright)
  command -v typescript-language-server >/dev/null 2>&1 || need+=(typescript-language-server)
  ((${#need[@]})) || return 0
  if ! command -v npm >/dev/null 2>&1; then
    warn "npm absent — LSP Python/TS dégradés (${need[*]} non installés)."
    return 0
  fi
  "${SUDO[@]}" npm install -g "${need[@]}" \
    >"$LOG_DIR/npm-lsp.log" 2>&1 \
    || warn "Échec de l'installation npm de ${need[*]} — LSP Python/TS dégradés."
}

# fd s'appelle fdfind sur Debian/Ubuntu : on restaure le binaire `fd`.
ensure_fd() {
  if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
    mkdir -p "$HOME/.local/bin"
    ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"
    warn "fd-find détecté : lien ~/.local/bin/fd créé (vérifiez que ~/.local/bin est dans votre PATH)."
  fi
}

# Nerd Font : packagée seulement sous Arch — téléchargement sinon.
ensure_nerd_font() {
  [[ $PKG_MANAGER == pacman ]] && return 0  # packagée : ttf-jetbrains-mono-nerd
  if fc-list 2>/dev/null | grep -qi "JetBrainsMono Nerd"; then return 0; fi
  local dest="$HOME/.local/share/fonts/JetBrainsMono"
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl absent — installez JetBrainsMono Nerd Font manuellement."
    return 0
  fi
  mkdir -p "$dest"
  curl -fsSL -o "$dest/JetBrainsMono.tar.xz" \
    https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz \
    && tar -xJf "$dest/JetBrainsMono.tar.xz" -C "$dest" \
    && rm -f "$dest/JetBrainsMono.tar.xz" \
    && fc-cache -f >/dev/null 2>&1 \
    && ok "JetBrainsMono Nerd Font installée." \
    || warn "Téléchargement de la Nerd Font échoué — l'interface restera avec la police système."
}

install_deps() {
  info "Installation des dépendances ($PKG_MANAGER)…"
  if [[ $EUID -ne 0 ]] && ! command -v sudo >/dev/null 2>&1; then
    die "sudo requis (ou lancez le script en root)."
  fi
  if [[ $EUID -ne 0 ]]; then
    info "Validation de l'accès sudo (le mot de passe est demandé une seule fois)."
    sudo -v
  fi
  case $PKG_MANAGER in
    pacman) install_deps_pacman ;;
    apt)    install_deps_apt ;;
    dnf)    install_deps_dnf ;;
  esac
  ensure_npm_lsps
  ensure_fd
  ensure_nerd_font

  # sqls (LSP PostgreSQL) : uniquement via AUR, jamais en silencieux.
  if [[ $PKG_MANAGER == pacman ]]; then
    local helper
    for helper in paru yay; do command -v "$helper" >/dev/null 2>&1 && break; done
    if command -v "${helper:-}" >/dev/null 2>&1 \
       && ui_confirm "Installer le serveur LSP SQL (sqls, AUR) via $helper ?"; then
      ui_spin "Compilation de sqls depuis AUR…" "$helper" -S --needed sqls
    else
      warn "sqls non installé — le LSP SQL sera dégradé."
    fi
  else
    warn "sqls n'est pas packagé sur cette distribution — le LSP SQL sera dégradé."
  fi
  ok "Dépendances installées."
}

# ── Détection d'environnement ────────────────────────────────────────
is_omarchy() {
  grep -qi omarchy /etc/os-release 2>/dev/null && return 0
  [[ -d $HOME/.config/omarchy || -d $HOME/.local/share/omarchy ]]
}

detect_environment() {
  if is_omarchy; then
    local choice
    choice=$(ui_choose "Omarchy détecté — comment gérer le thème ?" \
      "Intégration native Omarchy (omarchy-emacs)" \
      "Thème autonome yugen (filtre rosé)")
    case $choice in *Omarchy*) YUGEN_ENV=omarchy ;; esac
  else
    local choice
    choice=$(ui_choose "Environnement détecté : $PKG_MANAGER." \
      "Thème autonome yugen (recommandé)" \
      "Forcer l'intégration Omarchy")
    [[ $choice == *"Omarchy"* ]] && YUGEN_ENV=omarchy
  fi
  ok "Mode sélectionné : $YUGEN_ENV"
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

# ── Installation ─────────────────────────────────────────────────────
install_doom() {
  info "Clonage de Doom Emacs…"
  git clone --depth 1 --single-branch \
    https://github.com/doomemacs/doomemacs "$DOOM_DIR"
  mkdir -p "$HOME/.local/bin"
  ln -sf "$DOOM_DIR/bin/doom" "$HOME/.local/bin/doom"
  ok "Doom installé dans $DOOM_DIR"
}

link_config() {
  mkdir -p "$(dirname "$DOOM_D")"
  ln -sfn "$REPO_DIR/doom" "$DOOM_D"
  mkdir -p "$HOME/org"
  ok "Configuration liée : $DOOM_D → $REPO_DIR/doom (notes Org dans ~/org)"
}

setup_omarchy() {
  local dest="$HOME/.local/share/yugen/omarchy-emacs"
  info "Préparation de l'intégration Omarchy (scottjones/omarchy-emacs)…"
  if [[ -d $dest/.git ]]; then
    git -C "$dest" pull --ff-only
  else
    git clone --depth 1 https://github.com/scottjones/omarchy-emacs "$dest"
  fi
  ok "omarchy-emacs prêt — le thème sera délégué à l'écosystème Omarchy."
}

write_env_file() {
  cat > "$ENV_FILE" <<EOF
# Généré par install.sh — ne pas éditer à la main.
YUGEN_ENV="$YUGEN_ENV"
EOF
}

run_doom_sync() {
  ui_spin "doom sync (première compilation des paquets)…" \
    "$DOOM_DIR/bin/doom" sync >"$LOG_DIR/doom-sync.log" 2>&1 \
    || { tail -n 30 "$LOG_DIR/doom-sync.log" >&2; die "doom sync a échoué."; }
  ok "doom sync terminé."
}

main() {
  banner
  detect_pkg_manager
  bootstrap_gum
  detect_environment
  install_deps
  guard_path "$DOOM_DIR"
  guard_path "$HOME/.doom.d"
  guard_path "$DOOM_D"
  install_doom
  link_config
  [[ $YUGEN_ENV == omarchy ]] && setup_omarchy
  write_env_file
  run_doom_sync

  if (( HAS_GUM )); then
    gum style --foreground 120 --border rounded --border-foreground 120 \
      --padding "1 3" "✔ yugen est prêt." \
      "Lancez : doom doctor · puis : emacs"
  else
    ok "yugen est prêt — lancez : doom doctor, puis emacs"
  fi
}

main "$@"
