#!/usr/bin/env bash
# =============================================================================
# java-tui-cockpit — installateur non destructif et idempotent
#
# Environnement de développement Java / Spring Boot centralisé dans le
# terminal autour de Herdr TUI. Cibles : Ubuntu / Debian / WSL2,
# x86_64 et arm64.
#
#   ./install.sh --dry-run     # simulation complète, aucune écriture
#   ./install.sh               # installation
#
# Principes :
#   - un outil déjà présent n'est jamais réinstallé (sauf --force-update) ;
#   - une configuration existante n'est jamais écrasée : le modèle est écrit
#     à côté sous <fichier>.cockpit.new ;
#   - Docker Engine n'est jamais installé, seulement vérifié ;
#   - les binaires utilisateur vont dans ~/.local/{bin,opt,src}.
# =============================================================================
set -euo pipefail

readonly COCKPIT_VERSION="1.0.0"
readonly MARKER_BEGIN="# >>> java-cockpit >>>"
readonly MARKER_END="# <<< java-cockpit <<<"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly CONFIGS_DIR="${SCRIPT_DIR}/configs"
readonly TEMPLATES_DIR="${SCRIPT_DIR}/templates"

readonly LOCAL_BIN="${HOME}/.local/bin"
readonly LOCAL_OPT="${HOME}/.local/opt"
readonly LOCAL_SRC="${HOME}/.local/src"
readonly XDG_CONFIG="${XDG_CONFIG_HOME:-${HOME}/.config}"

readonly APT_PACKAGES=(
  git curl wget unzip zip jq ca-certificates gnupg build-essential
  ripgrep fd-find fzf xclip
)

# cible-herdr:binaire1,binaire2,...
readonly HERDR_AGENTS=(
  "claude:claude"
  "codex:codex"
  "copilot:copilot"
  "cursor:cursor-agent,cursor"
  "hermes:hermes"
  "opencode:opencode"
  "antigravity-cli:antigravity-cli,agy"
  "pi:pi"
)

# Les sondes en lecture seule (gh, nvim) ne doivent rien écrire sur le disque :
# gh crée sinon ~/.local/state/gh/device-id (limité au processus du script).
export GH_TELEMETRY=false

DRY_RUN=0
FORCE_UPDATE=0
INSTALL_HERDR_NVIM=1
ARCH=""
SUDO=""
WORK_DIR=""
WARNINGS=0
POST_STEPS=()

# -----------------------------------------------------------------------------
# Affichage
# -----------------------------------------------------------------------------
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'; C_MAGENTA=$'\033[35m'; C_CYAN=$'\033[36m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""
  C_BLUE=""; C_MAGENTA=""; C_CYAN=""
fi

_tag() {
  local color="$1" tag="$2"
  shift 2
  printf '%s%-9s%s %s\n' "$color" "[$tag]" "$C_RESET" "$*"
}
log_install() { _tag "$C_GREEN" INSTALL "$@"; }
log_update()  { _tag "$C_CYAN" UPDATE "$@"; }
log_keep()    { _tag "$C_BLUE" KEEP "$@"; }
log_skip()    { _tag "$C_DIM" SKIP "$@"; }
log_config()  { _tag "$C_MAGENTA" CONFIG "$@"; }
log_warn()    { _tag "$C_YELLOW" WARN "$@" >&2; WARNINGS=$((WARNINGS + 1)); }
log_error()   { _tag "$C_RED" ERROR "$@" >&2; }
section()     { printf '\n%s== %s ==%s\n' "$C_BOLD" "$*" "$C_RESET"; }

die() {
  log_error "$@"
  exit 1
}

# Exécute une commande, ou l'affiche seulement en mode --dry-run.
run() {
  if (( DRY_RUN )); then
    printf '%s          ↳ %s%s\n' "$C_DIM" "$*" "$C_RESET"
    return 0
  fi
  "$@"
}

have() { command -v "$1" >/dev/null 2>&1; }

usage() {
  cat <<EOF
java-tui-cockpit ${COCKPIT_VERSION} — environnement Java / Spring Boot dans le terminal autour de Herdr TUI.

Usage : ./install.sh [options]

Options :
  -n, --dry-run        Simulation : aucune installation, aucun téléchargement,
                       aucune écriture disque. Affiche les actions prévues.
  -f, --force-update   Réinstalle / met à jour les binaires gérés, les
                       extensions gh et les plugins Herdr déjà présents.
      --no-herdr-nvim  N'installe pas le plugin ChmaraX/herdr-nvim.
  -h, --help           Affiche cette aide.

Étiquettes :
  [INSTALL] installation d'un élément absent     [UPDATE] mise à jour (--force-update)
  [KEEP]    élément présent, conservé             [SKIP]   étape non applicable
  [CONFIG]  écriture d'une configuration          [WARN]   action manuelle requise

Variables d'environnement :
  HERDR_PLUS_REF       Révision (tag/commit) de cloudmanic/herdr-plus   (--ref)
  HERDR_REVIEWR_REF    Révision de persiyanov/herdr-reviewr             (--ref)
  HERDR_NVIM_REF       Révision de ChmaraX/herdr-nvim                   (--ref)
  GITHUB_TOKEN         Jeton optionnel pour l'API GitHub (limite de requêtes)
  NO_COLOR             Désactive les couleurs

Configurations déployées (jamais écrasées, sinon <fichier>.cockpit.new) :
  ~/.config/herdr/config.toml   ~/.config/gh-dash/config.yml
  ~/.config/starship.toml       ~/.config/nvim (LazyVim, si absent)
  ~/.config/git/ignore          ~/.bashrc / ~/.zshrc (bloc ${MARKER_BEGIN})
EOF
}

parse_args() {
  while (( $# > 0 )); do
    case "$1" in
      -n|--dry-run) DRY_RUN=1 ;;
      -f|--force-update) FORCE_UPDATE=1 ;;
      --no-herdr-nvim) INSTALL_HERDR_NVIM=0 ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; die "Option inconnue : $1" ;;
    esac
    shift
  done
}

# -----------------------------------------------------------------------------
# Environnement
# -----------------------------------------------------------------------------
detect_platform() {
  case "$(uname -m)" in
    x86_64|amd64) ARCH="x86_64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) die "Architecture non supportée : $(uname -m) (x86_64 ou arm64 attendus)" ;;
  esac

  if [[ "$(uname -s)" != "Linux" ]]; then
    die "Système non supporté : $(uname -s) (Ubuntu / Debian / WSL2 attendus)"
  fi

  local distro="inconnue"
  if [[ -r /etc/os-release ]]; then
    # shellcheck source=/dev/null
    distro="$(. /etc/os-release && printf '%s %s' "${ID:-?}" "${VERSION_ID:-}")"
  fi
  local wsl=""
  if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    wsl=" (WSL2)"
  fi
  local mode=""
  if (( DRY_RUN )); then
    mode=" — ${C_YELLOW}DRY-RUN : aucune modification${C_RESET}"
  fi
  printf '%sjava-tui-cockpit %s%s — %s%s, %s%s\n' \
    "$C_BOLD" "$COCKPIT_VERSION" "$C_RESET" "$distro" "$wsl" "$ARCH" "$mode"

  if (( EUID == 0 )); then
    SUDO=""
  elif have sudo; then
    SUDO="sudo"
  else
    SUDO="__none__"
  fi
}

# Préfixe sudo pour les commandes système ; échoue proprement sans sudo.
as_root() {
  if [[ "$SUDO" == "__none__" ]]; then
    log_warn "sudo indisponible : impossible d'exécuter « $* »"
    return 1
  fi
  if [[ -n "$SUDO" ]]; then
    run "$SUDO" "$@"
  else
    run "$@"
  fi
}

# Répertoire temporaire créé à la demande (jamais en --dry-run).
work_dir() {
  if [[ -z "$WORK_DIR" ]]; then
    WORK_DIR="$(mktemp -d -t java-cockpit.XXXXXX)"
  fi
  printf '%s\n' "$WORK_DIR"
}

cleanup() {
  if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    rm -rf -- "$WORK_DIR"
  fi
}
trap cleanup EXIT

ensure_dir() {
  local dir="$1"
  [[ -d "$dir" ]] && return 0
  if (( DRY_RUN )); then
    printf '%s          ↳ mkdir -p %s%s\n' "$C_DIM" "$dir" "$C_RESET"
    return 0
  fi
  mkdir -p -- "$dir"
}

# Affiche le chemin avec ~ pour la lisibilité.
pretty() { printf '%s' "${1/#"$HOME"/\~}"; }

# -----------------------------------------------------------------------------
# Téléchargements GitHub
# -----------------------------------------------------------------------------
github_api() {
  local path="$1"
  local -a headers=(-H "Accept: application/vnd.github+json")
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    headers+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  fi
  curl -fsSL --retry 3 "${headers[@]}" "https://api.github.com/${path}"
}

# github_asset_url <owner/repo> <regex-x86_64> <regex-arm64>
# Affiche "<tag> <url>" de la dernière release stable.
github_asset_url() {
  local repo="$1" re_x86="$2" re_arm="$3" json tag url re
  re="$re_x86"
  [[ "$ARCH" == "arm64" ]] && re="$re_arm"
  json="$(github_api "repos/${repo}/releases/latest")" || return 1
  tag="$(jq -r '.tag_name' <<<"$json")"
  url="$(jq -r '.assets[].browser_download_url' <<<"$json" | grep -E "$re" | head -n 1 || true)"
  [[ -n "$tag" && "$tag" != "null" && -n "$url" ]] || return 1
  printf '%s %s\n' "$tag" "$url"
}

download() {
  local url="$1" dest="$2"
  curl -fsSL --retry 3 -o "$dest" "$url"
}

# install_github_binary <nom> <binaire> <owner/repo> <regex-x86_64> <regex-arm64>
# Installe le binaire d'une archive .tar.gz de release dans ~/.local/bin.
install_github_binary() {
  local name="$1" bin="$2" repo="$3" re_x86="$4" re_arm="$5"
  local current="" verb="install"

  if have "$bin"; then
    current="$(command -v "$bin")"
    if (( ! FORCE_UPDATE )); then
      log_keep "${name} ($(pretty "$current"))"
      return 0
    fi
    verb="update"
  fi

  if (( DRY_RUN )); then
    "log_${verb}" "${name} — dernière release ${repo} → $(pretty "$LOCAL_BIN/$bin")"
    return 0
  fi

  local info tag url tmp found
  if ! info="$(github_asset_url "$repo" "$re_x86" "$re_arm")"; then
    log_warn "${name} : release introuvable pour ${repo} (${ARCH}) — étape ignorée"
    return 0
  fi
  tag="${info%% *}"
  url="${info#* }"
  "log_${verb}" "${name} ${tag} → $(pretty "$LOCAL_BIN/$bin")"

  tmp="$(work_dir)/${bin}"
  mkdir -p "$tmp"
  if ! download "$url" "$tmp/archive.tar.gz" || ! tar -xzf "$tmp/archive.tar.gz" -C "$tmp"; then
    log_warn "${name} : téléchargement ou extraction impossible (${url})"
    return 0
  fi
  found="$(find "$tmp" -type f -name "$bin" | head -n 1)"
  if [[ -z "$found" ]]; then
    log_warn "${name} : binaire « ${bin} » absent de l'archive"
    return 0
  fi
  mkdir -p "$LOCAL_BIN"
  install -m 0755 "$found" "$LOCAL_BIN/$bin"
}

# -----------------------------------------------------------------------------
# Déploiement de configurations (jamais d'écrasement)
# -----------------------------------------------------------------------------
# deploy_config <source> <destination>
deploy_config() {
  local src="$1" dst="$2"
  [[ -f "$src" ]] || die "Modèle manquant dans le dépôt : $src"

  if [[ ! -e "$dst" ]]; then
    log_config "$(pretty "$dst")"
    ensure_dir "$(dirname "$dst")"
    run cp -- "$src" "$dst"
    return 0
  fi

  if cmp -s "$src" "$dst"; then
    log_keep "$(pretty "$dst") (identique au modèle)"
    return 0
  fi

  local new="${dst}.cockpit.new"
  if [[ -e "$new" ]] && cmp -s "$src" "$new"; then
    log_keep "$(pretty "$dst") (modèle déjà présent dans $(pretty "$new"))"
    return 0
  fi
  log_keep "$(pretty "$dst") (fichier existant conservé)"
  log_config "$(pretty "$new") — modèle à fusionner manuellement"
  run cp -- "$src" "$new"
}

# -----------------------------------------------------------------------------
# 1. Paquets APT
# -----------------------------------------------------------------------------
apt_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"
}

step_apt() {
  section "Dépendances APT"
  if ! have dpkg-query || ! have apt-get; then
    log_warn "dpkg/apt introuvables : système non Debian, paquets à installer manuellement : ${APT_PACKAGES[*]}"
    return 0
  fi

  local pkg missing=()
  for pkg in "${APT_PACKAGES[@]}"; do
    if apt_installed "$pkg"; then
      log_keep "$pkg"
    else
      missing+=("$pkg")
    fi
  done

  if (( ${#missing[@]} > 0 )); then
    log_install "apt : ${missing[*]}"
    if ! { as_root apt-get update -qq &&
           as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${missing[@]}"; }; then
      log_warn "Installation APT incomplète : ${missing[*]}"
    fi
  fi

  # Debian/Ubuntu nomment le binaire de fd-find « fdfind ».
  if have fd; then
    log_keep "fd ($(pretty "$(command -v fd)"))"
  elif have fdfind || (( DRY_RUN )); then
    log_config "$(pretty "$LOCAL_BIN/fd") -> fdfind"
    ensure_dir "$LOCAL_BIN"
    run ln -s "$(command -v fdfind || printf '/usr/bin/fdfind')" "$LOCAL_BIN/fd"
  else
    log_warn "fdfind introuvable : lien fd non créé"
  fi
}

# -----------------------------------------------------------------------------
# 2. Neovim & LazyVim
# -----------------------------------------------------------------------------
step_neovim() {
  section "Neovim & LazyVim"
  local nvim_home="$LOCAL_OPT/nvim" verb="install"

  if have nvim && (( ! FORCE_UPDATE )); then
    log_keep "neovim $(NVIM_LOG_FILE=/dev/null nvim --version 2>/dev/null | head -n 1 | awk '{print $2}') ($(pretty "$(command -v nvim)"))"
  else
    have nvim && verb="update"
    if (( DRY_RUN )); then
      "log_${verb}" "neovim — dernière release stable → $(pretty "$nvim_home") + $(pretty "$LOCAL_BIN/nvim")"
    else
      local info tag url tmp
      if info="$(github_asset_url neovim/neovim 'nvim-linux-x86_64\.tar\.gz$' 'nvim-linux-arm64\.tar\.gz$')"; then
        tag="${info%% *}"
        url="${info#* }"
        "log_${verb}" "neovim ${tag} → $(pretty "$nvim_home")"
        tmp="$(work_dir)/nvim"
        mkdir -p "$tmp/extract"
        if download "$url" "$tmp/nvim.tar.gz" && tar -xzf "$tmp/nvim.tar.gz" -C "$tmp/extract" --strip-components=1; then
          mkdir -p "$LOCAL_OPT" "$LOCAL_BIN"
          rm -rf -- "${nvim_home}.previous"
          [[ -d "$nvim_home" ]] && mv -- "$nvim_home" "${nvim_home}.previous"
          mv -- "$tmp/extract" "$nvim_home"
          rm -rf -- "${nvim_home}.previous"
          ln -sfn "$nvim_home/bin/nvim" "$LOCAL_BIN/nvim"
        else
          log_warn "neovim : téléchargement ou extraction impossible"
        fi
      else
        log_warn "neovim : release introuvable pour ${ARCH}"
      fi
    fi
  fi

  local nvim_cfg="$XDG_CONFIG/nvim"
  if [[ -e "$nvim_cfg" ]]; then
    log_keep "$(pretty "$nvim_cfg") (configuration Neovim existante)"
    if [[ ! -f "$nvim_cfg/lazyvim.json" ]]; then
      log_warn "Pas de lazyvim.json dans $(pretty "$nvim_cfg") : extras Java disponibles dans configs/nvim/lazyvim.json"
    fi
    return 0
  fi

  log_install "LazyVim starter → $(pretty "$nvim_cfg")"
  if ! run git clone --quiet --depth 1 https://github.com/LazyVim/starter "$nvim_cfg"; then
    log_warn "Clonage de LazyVim/starter impossible"
    return 0
  fi
  run rm -rf -- "$nvim_cfg/.git"
  deploy_config "$CONFIGS_DIR/nvim/lazyvim.json" "$nvim_cfg/lazyvim.json"
  POST_STEPS+=("nvim                         # 1er lancement : LazyVim installe plugins, jdtls et DAP")
}

# -----------------------------------------------------------------------------
# 3. Git & conteneurs locaux
# -----------------------------------------------------------------------------
step_git_containers() {
  section "Git & conteneurs"
  install_github_binary lazygit lazygit jesseduffield/lazygit \
    '_Linux_x86_64\.tar\.gz$' '_Linux_arm64\.tar\.gz$'

  if ! have docker; then
    log_warn "docker absent du PATH — installez Docker Engine ou Docker Desktop (intégration WSL2) ; Docker n'est jamais installé par ce script"
  elif ! docker info >/dev/null 2>&1; then
    log_warn "docker présent mais le daemon ne répond pas (docker info) — démarrez-le ou ajoutez votre utilisateur au groupe docker"
  else
    log_keep "docker $(docker version --format '{{.Server.Version}}' 2>/dev/null || printf '?') — daemon OK"
  fi

  install_github_binary lazydocker lazydocker jesseduffield/lazydocker \
    '_Linux_x86_64\.tar\.gz$' '_Linux_arm64\.tar\.gz$'
}

# -----------------------------------------------------------------------------
# 4. GitHub CLI & extensions
# -----------------------------------------------------------------------------
step_github() {
  section "GitHub CLI"
  local keyring=/etc/apt/keyrings/githubcli-archive-keyring.gpg
  local source_list=/etc/apt/sources.list.d/github-cli.list

  if have gh && (( ! FORCE_UPDATE )); then
    log_keep "gh $(gh --version 2>/dev/null | head -n 1 | awk '{print $3}') ($(pretty "$(command -v gh)"))"
  elif ! have apt-get; then
    log_warn "gh : apt indisponible, installez GitHub CLI manuellement"
  else
    if have gh; then log_update "gh (dépôt APT officiel)"; else log_install "gh (dépôt APT officiel cli.github.com)"; fi
    local ok=1
    if [[ ! -f "$keyring" ]]; then
      if (( DRY_RUN )); then
        run curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "<tmp>/gh.gpg"
        as_root install -D -m 0644 "<tmp>/gh.gpg" "$keyring" || ok=0
      else
        local tmp
        tmp="$(work_dir)/githubcli-archive-keyring.gpg"
        if download https://cli.github.com/packages/githubcli-archive-keyring.gpg "$tmp"; then
          as_root install -D -m 0644 "$tmp" "$keyring" || ok=0
        else
          ok=0
        fi
      fi
    fi
    if (( ok )) && [[ ! -f "$source_list" ]]; then
      local line
      line="deb [arch=$(dpkg --print-architecture) signed-by=${keyring}] https://cli.github.com/packages stable main"
      log_config "$source_list"
      if (( DRY_RUN )); then
        run tee "$source_list" "<<< ${line}"
      elif [[ "$SUDO" == "__none__" ]]; then
        ok=0
      else
        printf '%s\n' "$line" | ${SUDO:+"$SUDO"} tee "$source_list" >/dev/null || ok=0
      fi
    fi
    if (( ok )); then
      as_root apt-get update -qq || ok=0
      (( ok )) && { as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq gh || ok=0; }
    fi
    (( ok )) || log_warn "Installation de gh incomplète"
  fi

  local extensions=(dlvhdr/gh-dash ryo246912/gh-actions-dash)
  local auth_ok=0
  if have gh && gh auth status >/dev/null 2>&1; then
    auth_ok=1
  fi

  if (( ! auth_ok )); then
    log_skip "extensions gh : gh non authentifié"
    POST_STEPS+=("gh auth login")
    local ext
    for ext in "${extensions[@]}"; do
      POST_STEPS+=("gh extension install ${ext}")
    done
    return 0
  fi

  local installed ext name
  installed="$(gh extension list 2>/dev/null || true)"
  for ext in "${extensions[@]}"; do
    name="${ext#*/}"
    if grep -qiF "$ext" <<<"$installed"; then
      if (( FORCE_UPDATE )); then
        log_update "gh extension ${ext}"
        run gh extension upgrade "$name" || log_warn "Mise à jour de ${ext} impossible"
      else
        log_keep "gh extension ${ext}"
      fi
    else
      log_install "gh extension ${ext}"
      run gh extension install "$ext" || log_warn "Installation de ${ext} impossible"
    fi
  done
}

# -----------------------------------------------------------------------------
# 5. AWS Ops
# -----------------------------------------------------------------------------
step_aws() {
  section "AWS Ops"
  local aws_home="$LOCAL_OPT/aws-cli"

  # AWS CLI v2
  if have aws && (( ! FORCE_UPDATE )); then
    log_keep "aws $(aws --version 2>/dev/null | awk '{print $1}' | cut -d/ -f2) ($(pretty "$(command -v aws)"))"
  else
    local aws_arch="x86_64" verb="install"
    [[ "$ARCH" == "arm64" ]] && aws_arch="aarch64"
    have aws && verb="update"
    local url="https://awscli.amazonaws.com/awscli-exe-linux-${aws_arch}.zip"
    "log_${verb}" "AWS CLI v2 → $(pretty "$aws_home") + $(pretty "$LOCAL_BIN/aws")"
    if (( DRY_RUN )); then
      run curl -fsSL "$url" -o "<tmp>/awscliv2.zip"
      run "<tmp>/aws/install" -i "$aws_home" -b "$LOCAL_BIN" --update
    else
      local tmp
      tmp="$(work_dir)/awscli"
      mkdir -p "$tmp" "$LOCAL_BIN"
      if download "$url" "$tmp/awscliv2.zip" && unzip -q "$tmp/awscliv2.zip" -d "$tmp"; then
        "$tmp/aws/install" -i "$aws_home" -b "$LOCAL_BIN" --update >/dev/null \
          || log_warn "Installation AWS CLI échouée"
      else
        log_warn "Téléchargement AWS CLI impossible"
      fi
    fi
  fi

  # Session Manager plugin (requis par e1s pour exec / port-forward)
  if have session-manager-plugin && (( ! FORCE_UPDATE )); then
    log_keep "session-manager-plugin ($(pretty "$(command -v session-manager-plugin)"))"
  elif ! have apt-get; then
    log_warn "session-manager-plugin : apt indisponible, installation manuelle requise"
  else
    local smp_arch="ubuntu_64bit"
    [[ "$ARCH" == "arm64" ]] && smp_arch="ubuntu_arm64"
    local smp_url="https://s3.amazonaws.com/session-manager-downloads/plugin/latest/${smp_arch}/session-manager-plugin.deb"
    if have session-manager-plugin; then log_update "session-manager-plugin (.deb officiel)"; else log_install "session-manager-plugin (.deb officiel ${smp_arch})"; fi
    if (( DRY_RUN )); then
      run curl -fsSL "$smp_url" -o "<tmp>/session-manager-plugin.deb"
      as_root apt-get install -y "<tmp>/session-manager-plugin.deb" || true
    else
      local deb
      deb="$(work_dir)/session-manager-plugin.deb"
      if download "$smp_url" "$deb"; then
        as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$deb" \
          || log_warn "Installation de session-manager-plugin échouée"
      else
        log_warn "Téléchargement de session-manager-plugin impossible"
      fi
    fi
  fi

  install_github_binary e1s e1s keidarcy/e1s \
    '[Ll]inux[_-](amd64|x86_64)\.tar\.gz$' '[Ll]inux[_-](arm64|aarch64)\.tar\.gz$'

  POST_STEPS+=("aws configure sso            # profils dev / staging / prod-readonly")
}

# -----------------------------------------------------------------------------
# 6. Shell : starship, zoxide, bloc rc
# -----------------------------------------------------------------------------
rc_block() {
  local shell="$1"
  cat <<EOF
${MARKER_BEGIN}
# Bloc géré par java-tui-cockpit — supprimer ce bloc pour le désactiver.
case ":\$PATH:" in *":\$HOME/.local/bin:"*) ;; *) export PATH="\$HOME/.local/bin:\$PATH" ;; esac
export SDKMAN_DIR="\$HOME/.sdkman"
[ -s "\$SDKMAN_DIR/bin/sdkman-init.sh" ] && . "\$SDKMAN_DIR/bin/sdkman-init.sh"
command -v starship >/dev/null 2>&1 && eval "\$(starship init ${shell})"
command -v zoxide >/dev/null 2>&1 && eval "\$(zoxide init ${shell})"
${MARKER_END}
EOF
}

add_rc_block() {
  local rc="$1" shell="$2"
  if [[ -f "$rc" ]] && grep -qF "$MARKER_BEGIN" "$rc"; then
    log_keep "$(pretty "$rc") (bloc java-cockpit déjà présent)"
    return 0
  fi
  log_config "$(pretty "$rc") — ajout du bloc ${MARKER_BEGIN}"
  if (( DRY_RUN )); then
    rc_block "$shell" | sed "s/^/          │ /"
    return 0
  fi
  { printf '\n'; rc_block "$shell"; } >>"$rc"
}

step_shell() {
  section "Shell"
  install_github_binary starship starship starship/starship \
    'starship-x86_64-unknown-linux-musl\.tar\.gz$' 'starship-aarch64-unknown-linux-musl\.tar\.gz$'
  install_github_binary zoxide zoxide ajeetdsouza/zoxide \
    'x86_64-unknown-linux-musl\.tar\.gz$' 'aarch64-unknown-linux-musl\.tar\.gz$'

  local user_shell
  user_shell="$(basename "${SHELL:-bash}")"
  if [[ -f "$HOME/.bashrc" || "$user_shell" == "bash" ]]; then
    add_rc_block "$HOME/.bashrc" bash
  fi
  if [[ -f "$HOME/.zshrc" || "$user_shell" == "zsh" ]]; then
    add_rc_block "$HOME/.zshrc" zsh
  fi
}

# -----------------------------------------------------------------------------
# 7. Java & build : SDKMAN!, java, mvnd
# -----------------------------------------------------------------------------
sdk_run() {
  # SDKMAN! n'est pas compatible avec `set -u` : sous-shell dédié.
  # shellcheck disable=SC2016  # développé par le sous-shell, volontairement
  bash -c 'set +u; export sdkman_auto_answer=true sdkman_colour_enable=false; . "$HOME/.sdkman/bin/sdkman-init.sh"; sdk "$@"' sdk "$@"
}

step_java() {
  section "Java & build"
  local sdk_init="$HOME/.sdkman/bin/sdkman-init.sh"

  if [[ -s "$sdk_init" ]]; then
    log_keep "SDKMAN! ($(pretty "$HOME/.sdkman"))"
  else
    log_install "SDKMAN! (get.sdkman.io?rcupdate=false)"
    if (( DRY_RUN )); then
      run curl -fsSL "https://get.sdkman.io?rcupdate=false" -o "<tmp>/sdkman.sh"
      run bash "<tmp>/sdkman.sh"
    else
      local script
      script="$(work_dir)/sdkman-install.sh"
      if download "https://get.sdkman.io?rcupdate=false" "$script"; then
        bash "$script" >/dev/null || log_warn "Installation de SDKMAN! échouée"
      else
        log_warn "Téléchargement de SDKMAN! impossible"
      fi
    fi
  fi

  local candidate
  for candidate in java mvnd; do
    if have "$candidate"; then
      log_keep "${candidate} ($(pretty "$(command -v "$candidate")"))"
    elif (( DRY_RUN )); then
      log_install "${candidate} via SDKMAN! (version par défaut)"
      run sdk install "$candidate"
    elif [[ -s "$sdk_init" ]]; then
      log_install "${candidate} via SDKMAN! (version par défaut)"
      sdk_run install "$candidate" || log_warn "sdk install ${candidate} a échoué"
    else
      log_warn "${candidate} absent et SDKMAN! indisponible"
    fi
  done
}

# -----------------------------------------------------------------------------
# 8. bruno-tui
# -----------------------------------------------------------------------------
build_bruno_tui() {
  local src="$1"
  if [[ -f "$src/Cargo.toml" ]]; then
    have cargo || { log_warn "bruno-tui : projet Rust, cargo introuvable (https://rustup.rs)"; return 0; }
    local -a locked=()
    [[ -f "$src/Cargo.lock" ]] && locked=(--locked)
    log_install "bruno-tui : cargo install → $(pretty "$LOCAL_BIN")"
    run cargo install --quiet --path "$src" --root "$HOME/.local" --force "${locked[@]}" \
      || log_warn "Compilation Rust de bruno-tui échouée"
  elif [[ -f "$src/go.mod" ]]; then
    have go || { log_warn "bruno-tui : projet Go, go introuvable (https://go.dev/dl)"; return 0; }
    local target="."
    [[ -d "$src/cmd/bruno-tui" ]] && target="./cmd/bruno-tui"
    log_install "bruno-tui : go build ${target} → $(pretty "$LOCAL_BIN/bruno-tui")"
    ensure_dir "$LOCAL_BIN"
    # shellcheck disable=SC2016  # arguments positionnels du sous-shell
    run bash -c 'cd "$1" && go build -o "$2" "$3"' _ "$src" "$LOCAL_BIN/bruno-tui" "$target" \
      || log_warn "Compilation Go de bruno-tui échouée"
  elif [[ -f "$src/package.json" ]]; then
    have npm || { log_warn "bruno-tui : projet Node.js, npm introuvable"; return 0; }
    log_install "bruno-tui : npm install -g --prefix ~/.local"
    # shellcheck disable=SC2016  # arguments positionnels du sous-shell
    run bash -c 'cd "$1" && { npm ci --silent || npm install --silent; } && npm run --silent build --if-present && npm install -g --silent --prefix "$2" .' \
      _ "$src" "$HOME/.local" || log_warn "Build Node.js de bruno-tui échoué"
  else
    log_warn "bruno-tui : ni Cargo.toml, ni go.mod, ni package.json dans $(pretty "$src")"
  fi
}

step_bruno() {
  section "Client API : bruno-tui"
  local repo_url="https://github.com/nkta/bruno-tui"
  local src="$LOCAL_SRC/bruno-tui"

  if have bruno-tui && (( ! FORCE_UPDATE )); then
    log_keep "bruno-tui ($(pretty "$(command -v bruno-tui)"))"
    return 0
  fi

  if [[ -d "$src/.git" ]]; then
    log_update "bruno-tui : git pull --ff-only ($(pretty "$src"))"
    run git -C "$src" pull --ff-only --quiet || log_warn "Mise à jour du dépôt bruno-tui impossible (modifications locales ?)"
  else
    log_install "bruno-tui : clone ${repo_url} → $(pretty "$src")"
    ensure_dir "$LOCAL_SRC"
    if ! run git clone --quiet "$repo_url" "$src"; then
      log_warn "Clonage de ${repo_url} impossible"
      return 0
    fi
  fi

  if (( DRY_RUN )) && [[ ! -d "$src" ]]; then
    log_skip "bruno-tui : toolchain détectée après clonage (Cargo.toml / go.mod / package.json)"
    return 0
  fi
  build_bruno_tui "$src"
}

# -----------------------------------------------------------------------------
# 9. Herdr, intégrations, plugins
# -----------------------------------------------------------------------------
step_herdr() {
  section "Herdr TUI"
  local herdr_present=0

  if have herdr; then
    herdr_present=1
    if (( FORCE_UPDATE )); then
      log_update "herdr ($(herdr --version 2>/dev/null | awk '{print $2}'))"
      run herdr update || log_warn "herdr update a échoué"
    else
      log_keep "herdr $(herdr --version 2>/dev/null | awk '{print $2}') ($(pretty "$(command -v herdr)"))"
    fi
  else
    log_install "herdr (https://herdr.dev/install.sh)"
    if (( DRY_RUN )); then
      run curl -fsSL https://herdr.dev/install.sh -o "<tmp>/herdr-install.sh"
      run sh "<tmp>/herdr-install.sh"
    else
      local script
      script="$(work_dir)/herdr-install.sh"
      if download https://herdr.dev/install.sh "$script" && sh "$script"; then
        export PATH="$LOCAL_BIN:$HOME/.herdr/bin:$PATH"
        have herdr && herdr_present=1
      fi
      (( herdr_present )) || log_warn "Installation de herdr échouée"
    fi
  fi

  # --- Intégrations natives des agents CLI -----------------------------------
  local status="" entry target bins bin found
  local -a bin_list=()
  if (( herdr_present )); then
    status="$(herdr integration status 2>/dev/null || true)"
  fi
  for entry in "${HERDR_AGENTS[@]}"; do
    target="${entry%%:*}"
    bins="${entry#*:}"
    found=""
    IFS=',' read -r -a bin_list <<<"$bins"
    for bin in "${bin_list[@]}"; do
      if have "$bin"; then found="$bin"; break; fi
    done
    if [[ -z "$found" ]]; then
      log_skip "intégration ${target} (agent absent)"
    elif grep -qE "^${target}: installed" <<<"$status"; then
      log_keep "intégration ${target}"
    else
      log_install "intégration herdr ${target} (agent : ${found})"
      if (( herdr_present || DRY_RUN )); then
        run herdr integration install "$target" || log_warn "herdr integration install ${target} a échoué"
      fi
    fi
  done

  # --- Plugins ------------------------------------------------------------------
  # <owner/repo>|<motif d'identifiant dans `herdr plugin list`>|<variable de ref>
  local plugins=(
    "cloudmanic/herdr-plus|cloudmanic.herdr-plus|HERDR_PLUS_REF"
    "persiyanov/herdr-reviewr|persiyanov.|HERDR_REVIEWR_REF"
  )
  if (( INSTALL_HERDR_NVIM )); then
    plugins+=("ChmaraX/herdr-nvim|chmarax.|HERDR_NVIM_REF")
  else
    log_skip "plugin ChmaraX/herdr-nvim (--no-herdr-nvim)"
  fi

  local plugin_list="" spec repo id_hint ref_var ref
  # `herdr plugin list` crée un verrou dans ~/.config/herdr : sans ce dossier,
  # aucun plugin n'est installé, inutile de l'interroger en dry-run.
  if (( herdr_present )) && { (( ! DRY_RUN )) || [[ -d "$XDG_CONFIG/herdr" ]]; }; then
    plugin_list="$(herdr plugin list 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"
  fi
  for spec in "${plugins[@]}"; do
    IFS='|' read -r repo id_hint ref_var <<<"$spec"
    ref="${!ref_var:-}"
    local -a ref_args=()
    [[ -n "$ref" ]] && ref_args=(--ref "$ref")
    local lower_repo
    lower_repo="$(tr '[:upper:]' '[:lower:]' <<<"$repo")"

    if grep -qF -e "$id_hint" -e "$lower_repo" <<<"$plugin_list"; then
      if (( ! FORCE_UPDATE )); then
        log_keep "plugin ${repo}"
        continue
      fi
      log_update "plugin ${repo}${ref:+ @ ${ref}}"
    else
      log_install "plugin ${repo}${ref:+ @ ${ref}}"
    fi
    if [[ -z "$ref" ]]; then
      log_warn "${repo} non figé : définissez ${ref_var}=<tag|commit> (les plugins Herdr ne sont ni audités ni confinés)"
    fi
    if (( herdr_present || DRY_RUN )); then
      run herdr plugin install "$repo" --yes "${ref_args[@]}" || log_warn "herdr plugin install ${repo} a échoué"
    fi
  done
}

# -----------------------------------------------------------------------------
# Configurations
# -----------------------------------------------------------------------------
step_configs() {
  section "Configurations"
  deploy_config "$CONFIGS_DIR/herdr/config.toml" "$XDG_CONFIG/herdr/config.toml"
  deploy_config "$CONFIGS_DIR/gh-dash/config.yml" "$XDG_CONFIG/gh-dash/config.yml"
  deploy_config "$CONFIGS_DIR/starship/starship.toml" "$XDG_CONFIG/starship.toml"

  if (( ! DRY_RUN )) && have herdr && [[ -f "$XDG_CONFIG/herdr/config.toml" ]]; then
    herdr config check >/dev/null 2>&1 \
      || log_warn "herdr config check signale des problèmes : lancez « herdr config check »"
  fi

  # Modèle de projet herdr-plus
  local hp_dir=""
  # `plugin config-dir` peut provisionner le dossier : jamais en dry-run.
  if have herdr && (( ! DRY_RUN )); then
    hp_dir="$(herdr plugin config-dir cloudmanic.herdr-plus 2>/dev/null || true)"
  fi
  [[ -n "$hp_dir" ]] || hp_dir="$XDG_CONFIG/herdr/plugins/config/cloudmanic.herdr-plus"
  deploy_config "$TEMPLATES_DIR/herdr-plus/projects/java-service.toml" \
    "$hp_dir/projects/java-service.toml.example"

  # Gitignore global
  local excludes target entry added=0
  excludes="$(git config --global --get core.excludesfile 2>/dev/null || true)"
  target="$XDG_CONFIG/git/ignore"
  if [[ -n "$excludes" ]]; then
    excludes="${excludes/#\~/$HOME}"
    if [[ "$excludes" != "$target" ]]; then
      log_keep "core.excludesfile = $(pretty "$excludes") (valeur existante respectée)"
    else
      log_keep "core.excludesfile = $(pretty "$excludes")"
    fi
    target="$excludes"
  else
    log_config "git config --global core.excludesfile $(pretty "$target")"
    run git config --global core.excludesfile "$target"
  fi

  ensure_dir "$(dirname "$target")"
  while IFS= read -r entry || [[ -n "$entry" ]]; do
    [[ -z "$entry" || "$entry" == \#* ]] && continue
    if [[ -f "$target" ]] && grep -qxF -- "$entry" "$target"; then
      continue
    fi
    added=1
    log_config "$(pretty "$target") += ${entry}"
    if (( ! DRY_RUN )); then
      printf '%s\n' "$entry" >>"$target"
    fi
  done <"$CONFIGS_DIR/git/ignore"
  (( added )) || log_keep "$(pretty "$target") (entrées déjà présentes)"
}

# -----------------------------------------------------------------------------
# Résumé
# -----------------------------------------------------------------------------
summary() {
  section "Terminé"
  if (( DRY_RUN )); then
    printf 'Simulation terminée : aucune modification effectuée. Relancez sans --dry-run pour appliquer.\n'
  fi
  if (( WARNINGS > 0 )); then
    printf '%s%d avertissement(s)%s — voir les lignes [WARN] ci-dessus.\n' "$C_YELLOW" "$WARNINGS" "$C_RESET"
  fi

  printf '\n%sÉtapes post-installation :%s\n' "$C_BOLD" "$C_RESET"
  printf '  %s                # recharger PATH, SDKMAN!, Starship, Zoxide\n' "exec \"\$SHELL\""
  local step
  for step in "${POST_STEPS[@]}"; do
    printf '  %s\n' "$step"
  done
  printf '  herdr                        # puis prefix+o (projets), prefix+k (quick actions)\n'
  printf '\nModèles herdr-plus : %s\n' "$(pretty "$TEMPLATES_DIR/herdr-plus")"
  printf '  config-dir : herdr plugin config-dir cloudmanic.herdr-plus\n'
  printf '  quick actions par dépôt : cp -r templates/herdr-plus/project-repo/.herdr-plus <votre-repo>/\n'
}

main() {
  parse_args "$@"
  detect_platform
  [[ -d "$CONFIGS_DIR" ]] || die "Dossier configs/ introuvable à côté de install.sh"

  if (( ! DRY_RUN )); then
    mkdir -p "$LOCAL_BIN" "$LOCAL_OPT" "$LOCAL_SRC"
  fi
  case ":$PATH:" in
    *":$LOCAL_BIN:"*) ;;
    *) export PATH="$LOCAL_BIN:$PATH" ;;
  esac

  step_apt
  step_neovim
  step_git_containers
  step_github
  step_aws
  step_shell
  step_java
  step_bruno
  step_herdr
  step_configs
  summary
}

main "$@"
