#!/usr/bin/env bash
set -euo pipefail

# ===== Цвета =====

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_STEP=$'\033[1;34m'
  C_OK=$'\033[1;32m'
  C_ERR=$'\033[1;31m'
  C_DIM=$'\033[2m'
else
  C_RESET=""
  C_STEP=""
  C_OK=""
  C_ERR=""
  C_DIM=""
fi

SEP_LINE="${C_DIM}────────────────────────────────────────────────────────────────────────${C_RESET}"

step() { printf '%b\n%b\n\n' "$SEP_LINE" "${C_STEP}▶️  $*${C_RESET}"; }
ok()   { printf '%b\n'   "${C_OK}✅ $*${C_RESET}"; }
err()  { printf '%b\n'   "${C_ERR}❌ $*${C_RESET}" >&2; }

# ===== Логика =====

step "Настраиваю alias 'publish' для этого репозитория..."

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  err "Это не git-репозиторий."
  exit 1
fi

# Путь до скрипта git-publish относительно корня репо
REPO_ROOT="$(git rev-parse --show-toplevel)"
PUBLISH_SCRIPT_REL="tools/git-publish.sh"

# На всякий случай проверим, что файл существует
if [[ ! -f "$REPO_ROOT/$PUBLISH_SCRIPT_REL" ]]; then
  err "Не найден скрипт $PUBLISH_SCRIPT_REL относительно корня репозитория:"
  err "ожидался файл: $REPO_ROOT/$PUBLISH_SCRIPT_REL"
  exit 1
fi

# Регистрируем alias (путь относительно корня репо)
git config alias.publish "!bash $PUBLISH_SCRIPT_REL"

ok "Alias 'git publish' настроен для этого репозитория."

printf '\n%b\n' "$SEP_LINE"
printf 'Теперь можно использовать, например:\n\n'
printf '  %bgit publish --add . --commit "Сообщение" --patch --push%b\n\n' "$C_DIM" "$C_RESET"
