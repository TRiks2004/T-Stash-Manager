#!/usr/bin/env bash
set -euo pipefail

# ==========================
#  Цвета и разделители
# ==========================

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_STEP=$'\033[1;34m'   # синий жирный
  C_INFO=$'\033[36m'     # циан
  C_OK=$'\033[1;32m'     # зелёный жирный
  C_WARN=$'\033[1;33m'   # жёлтый жирный
  C_ERR=$'\033[1;31m'    # красный жирный
  C_DIM=$'\033[2m'       # приглушённый
else
  C_RESET=""
  C_STEP=""
  C_INFO=""
  C_OK=""
  C_WARN=""
  C_ERR=""
  C_DIM=""
fi

SEP_LINE="${C_DIM}────────────────────────────────────────────────────────────────────────${C_RESET}"

info()   { printf '%b\n' "${C_INFO}ℹ️  $*${C_RESET}"; }
ok()     { printf '%b\n' "${C_OK}✅ $*${C_RESET}"; }
warn()   { printf '%b\n' "${C_WARN}⚠️  $*${C_RESET}"; }
err()    { printf '%b\n' "${C_ERR}❌ $*${C_RESET}" >&2; }

sep()    { printf '\n%b\n\n' "$SEP_LINE"; }

step() {
  sep
  printf '%b\n' "${C_STEP}▶️  $*${C_RESET}"
}

usage() {
  cat <<EOF
Использование:
  git publish [--add PATH] [--commit MESSAGE] [--version major|minor|patch|MAJOR.MINOR.PATCH] [--major|--minor|--patch] [--push]

Параметры:
  --add PATH          Выполнить: git add PATH
  --commit MESSAGE    Выполнить: git commit -m "MESSAGE"
  --version TYPE      Семантическая версионизация:
                        - major  : MA+1 . MI . P (MI=0, P=0)
                        - minor  : MA . MI+1 . P (P=0)
                        - patch  : MA . MI . P+1
                        - X.Y.Z  : установить точную версию
  --major             То же, что --version major
  --minor             То же, что --version minor
  --patch             То же, что --version patch
  --push              Спросить подтверждение и сделать git push (ветка + тег)
  -h, --help          Показать эту справку

Примеры:
  git publish --add . --commit "Fix bug" --patch --push
  git publish --commit "Release 1.2.0" --version 1.2.0 --push
EOF
}

# ==========================
#  Проверки окружения
# ==========================

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  err "Это не git-репозиторий."
  exit 1
fi

initial_head="$(git rev-parse HEAD)"
perform_rollback_on_exit=true

did_add=false
did_commit=false
created_tag=""

# Сохраняем список файлов, которые были staged до запуска
initial_staged=()
if ! git diff --cached --quiet; then
  mapfile -t initial_staged < <(git diff --name-only --cached)
fi

is_initial_staged() {
  local file="$1"
  for f in "${initial_staged[@]}"; do
    [[ "$f" == "$file" ]] && return 0
  done
  return 1
}

# ==========================
#  Откат
# ==========================

rollback() {
  step "Откат изменений, сделанных git publish"

  # 1. Удаляем тег, если создавали
  if [[ -n "$created_tag" ]]; then
    if git rev-parse -q --verify "refs/tags/$created_tag" >/dev/null 2>&1; then
      info "Удаляю созданный тег: $created_tag"
      git tag -d "$created_tag" >/dev/null
    fi
  fi

  # 2. Если был коммит — откатываем HEAD
  if $did_commit; then
    info "Откат HEAD к $initial_head (удаляем созданный коммит)"
    git reset --soft "$initial_head" >/dev/null
  fi

  # 3. Восстанавливаем состояние индекса (staged) к начальному:
  #    всё, чего не было staged до запуска — убираем из индекса
  if ! git diff --cached --quiet; then
    mapfile -t current_staged < <(git diff --name-only --cached)
    for f in "${current_staged[@]}"; do
      if ! is_initial_staged "$f"; then
        info "Снимаю из staged (оставляя изменения в рабочем каталоге): $f"
        git reset HEAD -- "$f" >/dev/null
      fi
    done
  fi

  ok "Откат завершён."
}

cleanup() {
  local exit_code=$?
  if [[ $exit_code -ne 0 && "$perform_rollback_on_exit" = true ]]; then
    err "git publish завершился с ошибкой (код $exit_code). Выполняю откат."
    rollback
  fi
}

trap cleanup EXIT
trap 'err "Прервано (Ctrl+C)."; exit 130' INT

# ==========================
#  Разбор аргументов
# ==========================

add_path=""
commit_msg=""
version_bump=""   # major/minor/patch/конкретная версия
do_push=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --add)
      [[ $# -ge 2 ]] || { err "--add требует аргумент PATH"; exit 1; }
      add_path="$2"
      shift 2
      ;;
    --commit)
      [[ $# -ge 2 ]] || { err "--commit требует аргумент MESSAGE"; exit 1; }
      commit_msg="$2"
      shift 2
      ;;
    --version)
      [[ $# -ge 2 ]] || { err "--version требует аргумент (major|minor|patch|MAJOR.MINOR.PATCH)"; exit 1; }
      version_bump="$2"
      shift 2
      ;;
    --major)
      version_bump="major"
      shift
      ;;
    --minor)
      version_bump="minor"
      shift
      ;;
    --patch)
      version_bump="patch"
      shift
      ;;
    --push)
      do_push=true
      shift
      ;;
    -h|--help)
      usage
      perform_rollback_on_exit=false
      exit 0
      ;;
    *)
      err "Неизвестный аргумент: $1"
      usage
      exit 1
      ;;
  esac
done

# Если вообще ничего полезного не передано
if [[ -z "$add_path$commit_msg$version_bump" && "$do_push" = false ]]; then
  usage
  perform_rollback_on_exit=false
  exit 1
fi

# ==========================
#  Шаг 1. git add
# ==========================

if [[ -n "$add_path" ]]; then
  step "Шаг 1: git add '$add_path'"
  git add "$add_path"
  did_add=true
  ok "git add выполнен."
else
  step "Шаг 1: git add — пропущен (не указан --add)"
fi

# ==========================
#  Шаг 2. git commit
# ==========================

if [[ -n "$commit_msg" ]]; then
  step "Шаг 2: git commit -m \"$commit_msg\""
  if git diff --cached --quiet; then
    warn "Нет staged изменений для коммита. git commit пропущен."
  else
    git commit -m "$commit_msg"
    did_commit=true
    ok "Коммит создан."
  fi
else
  step "Шаг 2: git commit — пропущен (не указан --commit)"
fi

# ==========================
#  Шаг 3. Версионирование (tag)
# ==========================

bump_version_if_needed() {
  local bump="$1"

  if [[ -z "$bump" ]]; then
    step "Шаг 3: версия — пропущен (не указана --version/--major/--minor/--patch)"
    return
  fi

  # Явная версия X.Y.Z
  if [[ "$bump" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    step "Шаг 3: установка версии $bump"
    git tag "$bump"
    created_tag="$bump"
    ok "Создан тег: $bump"
    return
  fi

  case "$bump" in
    major|minor|patch) ;;
    *)
      err "Недопустимое значение для --version: '$bump'. Ожидается major|minor|patch или X.Y.Z."
      exit 1
      ;;
  esac

  local latest_tag
  latest_tag="$(git tag --list | grep -E '^[vV][0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 || true)"

  local major=0 minor=0 patch=0

  if [[ -n "$latest_tag" ]]; then
    local ver="${latest_tag#[vV]}"
    IFS='.' read -r major minor patch <<< "$ver"
    info "Текущая версия: $major.$minor.$patch (тег $latest_tag)"
    sep
  else
    info "Семантические теги не найдены. Старт: 0.0.0"
    sep
  fi

  case "$bump" in
    major)
      ((major += 1))
      minor=0
      patch=0
      ;;
    minor)
      ((minor += 1))
      patch=0
      ;;
    patch)
      ((patch += 1))
      ;;
  esac

  local new_tag="v${major}.${minor}.${patch}"
  step "Шаг 3: bump '$bump' → новая версия $new_tag"
  git tag "$new_tag"
  created_tag="$new_tag"
  ok "Создан тег: $new_tag"
}

bump_version_if_needed "$version_bump"

# ==========================
#  Шаг 4. git push
# ==========================

if "$do_push"; then
  step "Шаг 4: подготовка к push"

  current_branch="$(git rev-parse --abbrev-ref HEAD)"
  remote_name="$(git config "branch.$current_branch.remote" || echo "origin")"
  remote_ref="$(git config "branch.$current_branch.merge" || echo "refs/heads/$current_branch")"
  remote_branch="${remote_ref#refs/heads/}"

  info "Текущая ветка: $current_branch"
  info "Удалённый:     $remote_name/$remote_branch"
  if [[ -n "$created_tag" ]]; then
    info "Тег к отправке: $created_tag"
  fi

  sep
  printf '➡️  Выполнить push ветки %b%s%b в %b%s%b и тегов? [y/N] ' \
    "$C_STEP" "$current_branch" "$C_RESET" "$C_STEP" "$remote_name/$remote_branch" "$C_RESET"
  read -r answer

  case "$answer" in
    [yY]|[yY][eE][sS])
      step "git push ветки"
      git push "$remote_name" "$current_branch"
      ok "Ветка отправлена."

      if [[ -n "$created_tag" ]]; then
        step "git push тега $created_tag"
        git push "$remote_name" "$created_tag"
        ok "Тег отправлен."
      fi

      ok "Push завершён."
      ;;
    *)
      err "Пользователь отменил push. Откатываю операции git publish."
      rollback
      perform_rollback_on_exit=false
      exit 1
      ;;
  esac
else
  step "Шаг 4: git push — пропущен (не указан --push)"
fi

perform_rollback_on_exit=false
ok "Готово. git publish завершён успешно."
