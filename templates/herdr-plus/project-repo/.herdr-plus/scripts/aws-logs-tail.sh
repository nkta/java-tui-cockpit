#!/usr/bin/env bash
# Streame un log group CloudWatch : aws logs tail --follow.
# Usage : aws-logs-tail.sh <profil>   (log group et filtre demandés ensuite)
set -euo pipefail
# shellcheck source=_common.sh
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

PROFILE="${1:-}"
require_profile "$PROFILE"
command -v aws >/dev/null 2>&1 || die "aws CLI introuvable."

LOG_GROUP=""
if command -v fzf >/dev/null 2>&1; then
  LOG_GROUP="$(aws logs describe-log-groups --profile "$PROFILE" \
      --query 'logGroups[].logGroupName' --output text 2>/dev/null \
    | tr '\t' '\n' | fzf --prompt="Log group ($PROFILE)> " || true)"
fi
if [[ -z "$LOG_GROUP" ]]; then
  read -r -p "Log group : " LOG_GROUP </dev/tty
fi
[[ -n "$LOG_GROUP" ]] || die "Aucun log group sélectionné."

read -r -p "Filtre CloudWatch (optionnel) : " FILTER </dev/tty || FILTER=""

args=(logs tail "$LOG_GROUP" --follow --since 15m --format short --profile "$PROFILE")
if [[ -n "$FILTER" ]]; then
  args+=(--filter-pattern "$FILTER")
fi
info "aws ${args[*]}"
exec aws "${args[@]}"
