#!/usr/bin/env bash
# PR -> git worktree isolé -> nouvel onglet Herdr avec LazyVim + Octo.
# Usage : pr-worktree-open.sh <numéro-de-PR>
set -euo pipefail
# shellcheck source=_common.sh
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

PR="${1:-}"
require_pr_number "$PR"

REPO_ROOT="$(main_repo_root)" || die "Pas dans un dépôt git."
REPO_NAME="$(basename "$REPO_ROOT")"
WT_DIR="$(dirname "$REPO_ROOT")/${REPO_NAME}-pr-${PR}"
BRANCH="pr-${PR}"

if [[ -d "$WT_DIR" ]]; then
  info "Worktree existant réutilisé : $WT_DIR"
else
  info "Récupération de la PR #${PR}…"
  git -C "$REPO_ROOT" fetch origin "+pull/${PR}/head:${BRANCH}" \
    || die "Impossible de récupérer pull/${PR}/head depuis origin."
  info "Création du worktree $WT_DIR"
  git -C "$REPO_ROOT" worktree add "$WT_DIR" "$BRANCH" \
    || die "git worktree add a échoué."
fi

# Fichiers locaux non versionnés utiles au lancement : copiés uniquement
# s'ils existent dans le dépôt principal et jamais écrasés dans le worktree.
LOCAL_FILES=(
  .env
  .env.local
  bruno/.env
  .neoconf.json
  src/main/resources/application-local.yml
  src/main/resources/application-local.properties
)
for f in "${LOCAL_FILES[@]}"; do
  if [[ -f "$REPO_ROOT/$f" && ! -e "$WT_DIR/$f" ]]; then
    mkdir -p "$(dirname "$WT_DIR/$f")"
    cp -p "$REPO_ROOT/$f" "$WT_DIR/$f"
    info "Copié : $f"
  fi
done

NVIM_CMD="nvim -c ':silent Octo pr edit ${PR}'"

# Ouverture d'un nouvel onglet Herdr (API socket), sinon repli dans ce panneau.
if command -v herdr >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  if created="$(herdr tab create --cwd "$WT_DIR" --label "$BRANCH" --focus 2>/dev/null)"; then
    pane_id="$(jq -r '.result.root_pane.pane_id // empty' <<<"$created" 2>/dev/null || true)"
    if [[ -n "$pane_id" ]] && herdr pane run "$pane_id" "$NVIM_CMD" >/dev/null 2>&1; then
      info "Onglet Herdr '${BRANCH}' ouvert."
      exit 0
    fi
  fi
fi

info "Onglet Herdr indisponible : ouverture dans ce panneau."
cd "$WT_DIR" || die "Accès impossible à $WT_DIR"
exec nvim -c ":silent Octo pr edit ${PR}"
