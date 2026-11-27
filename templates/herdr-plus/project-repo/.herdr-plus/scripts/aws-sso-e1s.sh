#!/usr/bin/env bash
# Vérifie la session AWS du profil, lance aws sso login si nécessaire, puis e1s.
# Usage : aws-sso-e1s.sh <profil>
set -euo pipefail
# shellcheck source=_common.sh
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

PROFILE="${1:-}"
require_profile "$PROFILE"
command -v aws >/dev/null 2>&1 || die "aws CLI introuvable."
command -v e1s >/dev/null 2>&1 || die "e1s introuvable."

if aws sts get-caller-identity --profile "$PROFILE" >/dev/null 2>&1; then
  info "Session AWS valide pour le profil '$PROFILE'."
else
  info "Session absente ou expirée : aws sso login --profile $PROFILE"
  aws sso login --profile "$PROFILE" </dev/tty || die "Échec de aws sso login."
fi

export AWS_PROFILE="$PROFILE"
exec e1s
