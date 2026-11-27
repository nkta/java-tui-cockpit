#!/usr/bin/env bash
# Fonctions partagées par les quick actions herdr-plus de java-tui-cockpit.
# Ce fichier est sourcé, pas exécuté.

die() {
  printf '✖ %s\n' "$*" >&2
  hold
  exit 1
}

info() { printf '▶ %s\n' "$*"; }

# Garde le panneau de la quick action ouvert jusqu'à Entrée
# (stdin des quick actions = /dev/null : on lit directement le terminal).
hold() {
  printf '\n— Entrée pour fermer —\n'
  read -r _ </dev/tty || true
}

# Racine du dépôt principal, même si l'action est lancée depuis un worktree lié.
main_repo_root() {
  local top common
  top="$(git rev-parse --show-toplevel)" || return 1
  common="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir)" || return 1
  if [[ "$(basename "$common")" == ".git" ]]; then
    dirname "$common"
  else
    printf '%s\n' "$top"
  fi
}

require_pr_number() {
  [[ "${1:-}" =~ ^[0-9]+$ ]] || die "Numéro de PR invalide : '${1:-}'"
}

require_profile() {
  [[ "${1:-}" =~ ^[A-Za-z0-9._-]+$ ]] || die "Profil AWS invalide : '${1:-}'"
}
