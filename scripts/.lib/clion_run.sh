#!/usr/bin/env bash

# Кнопка Run в CLion. Станцию не запускает.
# CLion не передаёт имя профиля и запускает скрипт не из build-aarch64.
# Выбранный профиль — ExecutionTargetManager в .idea/workspace.xml.
# aarch64 копирует на плату все config/config-*.yaml и модули.
# host ставит сборку в build/dist.

set -euo pipefail

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$_script_dir/../paths.sh"

profile="${1:-}"
product="${2:-}"

# Единственный аргумент может быть бинарником, а не именем профиля.
if [[ -n "$profile" && -f "$profile" && -z "$product" ]]; then
    product="$profile"
    profile=""
fi

if [[ -z "$profile" ]]; then
    cwd="$(pwd -P)"
    case "$cwd" in
        "$TARGET_BUILD_DIR"|"$TARGET_BUILD_DIR"/*) profile="aarch64" ;;
        "$HOST_BUILD_DIR"|"$HOST_BUILD_DIR"/*) profile="host" ;;
    esac
fi

# Панель CLion: профиль ARM64 при рабочем каталоге, который не build-aarch64.
if [[ -z "$profile" && -z "$product" ]]; then
    idea_xml="$PROJECT_ROOT/.idea/workspace.xml"
    if [[ -f "$idea_xml" ]]; then
        selected="$(grep -o 'SELECTED_TARGET="CMakeBuildProfile:[^"]*"' "$idea_xml" | head -n 1 || true)"
        case "$selected" in
            *CMakeBuildProfile:aarch64*) profile="aarch64" ;;
            *CMakeBuildProfile:host*) profile="host" ;;
        esac
    fi
fi

if [[ -z "$profile" && -z "$product" ]]; then
    profile="host"
fi

install_host() {
    if [[ ! -f "$HOST_BUILD_DIR/build.ninja" ]]; then
        echo "Ошибка: нет сборки в $HOST_BUILD_DIR" >&2
        echo "Сначала: ./scripts/build-project.sh --host" >&2
        exit 1
    fi
    cmake --build "$HOST_BUILD_DIR" --target install
    echo "Установлено в $HOST_INSTALL_DIR. Станция не запускалась."
}

deploy_board() {
    exec "$PROJECT_ROOT/scripts/deploy-project.sh"
}

echo "Профиль CLion: $profile"

case "$profile" in
    host|Host) install_host ;;
    aarch64|AARCH64) deploy_board ;;
    *)
        if [[ -n "$product" && -f "$product" ]]; then
            kind="$(file -b "$product")"
            if [[ "$kind" == *aarch64* ]]; then
                deploy_board
            fi
            install_host
        fi
        echo "Ошибка: неизвестный профиль CLion: ${profile:-<пусто>}" >&2
        exit 1
        ;;
esac
