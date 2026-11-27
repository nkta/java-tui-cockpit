#!/usr/bin/env bash
# Supprime le worktree de revue d'une PR et sa branche locale pr-<n>.
# Refuse si des fichiers suivis sont modifiés (indexés ou non).
# Usage : pr-worktree-remove.sh <numéro-de-PR>
set -euo pipefail
# shellcheck source=_common.sh
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

PR="${1:-}"
require_pr_number "$PR"

REPO_ROOT="$(main_repo_root)" || die "Pas dans un dépôt git."
REPO_NAME="$(basename "$REPO_ROOT")"
WT_DIR="$(dirname "$REPO_ROOT")/${REPO_NAME}-pr-${PR}"
BRANCH="pr-${PR}"

[[ -d "$WT_DIR" ]] || die "Worktree introuvable : $WT_DIR"

if ! git -C "$WT_DIR" diff --quiet || ! git -C "$WT_DIR" diff --cached --quiet; then
  git -C "$WT_DIR" status --short --untracked-files=no
  die "Des fichiers suivis sont modifiés dans $WT_DIR : suppression annulée."
fi

# Le panneau courant ne doit pas rester dans le dossier supprimé.
cd "$REPO_ROOT" || die "Accès impossible à $REPO_ROOT"
git worktree remove --force "$WT_DIR"
info "Worktree supprimé : $WT_DIR"
if git show-ref --verify --quiet "refs/heads/${BRANCH}"; then
  git branch -D "$BRANCH"
fi
hold
