#!/usr/bin/env bash

# Копирует собранную станцию на плату по SSH.
# Ядро и проект заново не конфигурирует. Станцию не запускает.
# Перед копированием дособирает свои модули в уже готовой кросс-сборке.
#
#   ./scripts/deploy-project.sh

set -euo pipefail

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$_script_dir/paths.sh"
if [[ -z "${BOARD_SSH:-}" || -z "${BOARD_PREFIX:-}" ]]; then
    echo "Ошибка: задайте BOARD_USER и BOARD_HOST в board.env (образец: board.env.example)" >&2
    exit 1
fi
# shellcheck disable=SC1091
source "$_script_dir/.lib/board-ssh.sh"

usage() {
    cat <<EOF
Выкладка на плату. Станцию не запускает.
Копирует все config/config-*.yaml.

  $0

Нужны: ./scripts/build-core.sh --target, ./scripts/build-project.sh --host
       (схемы) и ./scripts/build-project.sh --target (модули).
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        *) echo "Неизвестный параметр: $1" >&2; usage >&2; exit 1 ;;
    esac
done

shopt -s nullglob
config_files=("$PROJECT_ROOT"/config/config-*.yaml)
if [[ ${#config_files[@]} -eq 0 ]]; then
    echo "Ошибка: нет config/config-*.yaml" >&2
    exit 1
fi
if [[ ! -d "$EVEREST_CORE_SRC" ]]; then
    echo "Ошибка: нет исходников $EVEREST_CORE_SRC" >&2
    exit 1
fi

BUILD_DIR="$TARGET_BUILD_DIR"
EVEREST_SRC="$EVEREST_CORE_SRC"
EVEREST_BUILD="$EVEREST_CORE_BUILD"
DEST="$BOARD_DEST"
PREFIX="$BOARD_PREFIX"
MODULES_DEST="$PREFIX/libexec/everest/modules"

if [[ ! -f "$BUILD_DIR/build.ninja" ]]; then
    echo "Ошибка: нет кросс-сборки в $BUILD_DIR" >&2
    echo "Сначала: ./scripts/build-project.sh --target" >&2
    exit 1
fi
if [[ ! -d "$HOST_INSTALL_DIR/share/everest" ]]; then
    echo "Ошибка: нет $HOST_INSTALL_DIR/share/everest" >&2
    echo "Один раз: ./scripts/build-project.sh --host" >&2
    exit 1
fi
command -v rsync >/dev/null 2>&1 || { echo "Ошибка: нет rsync" >&2; exit 1; }

# Копирует lib*.so* из каталога сборки ядра. Версии в именах не зашиты.
stage_sos() {
    local dir="$1"
    local pattern="$2"
    local path found=0 nullglob=0
    shopt -q nullglob && nullglob=1
    shopt -s nullglob
    for path in "$dir"/$pattern; do
        cp -a "$path" "$MANAGER_STAGE/lib/"
        found=1
    done
    [[ "$nullglob" -eq 1 ]] || shopt -u nullglob
    if [[ "$found" -eq 0 ]]; then
        echo "Ошибка: нет $dir/$pattern" >&2
        echo "Сначала: ./scripts/build-core.sh --target" >&2
        exit 1
    fi
}

# Копирует lib*.so*, если сборка их создала. Нет файлов — не ошибка:
# в части релизов библиотека статическая и уже внутри бинарников.
stage_sos_if_present() {
    local dir="$1"
    local pattern="$2"
    local path nullglob=0
    [[ -d "$dir" ]] || return 0
    shopt -q nullglob && nullglob=1
    shopt -s nullglob
    for path in "$dir"/$pattern; do
        cp -a "$path" "$MANAGER_STAGE/lib/"
    done
    [[ "$nullglob" -eq 1 ]] || shopt -u nullglob
}

install_manager() {
    local manager_bin="$EVEREST_BUILD/lib/everest/framework/src/manager"
    if [[ ! -f "$manager_bin" ]]; then
        echo "Ошибка: нет $manager_bin" >&2
        echo "Сначала: ./scripts/build-core.sh --target" >&2
        exit 1
    fi

    MANAGER_STAGE=""
    cleanup_stage() { [[ -n "${MANAGER_STAGE:-}" ]] && rm -rf "$MANAGER_STAGE"; }
    board_remote_on_exit cleanup_stage

    board_remote_ensure_dir "$PREFIX/bin"
    board_remote_ensure_dir "$PREFIX/lib"

    MANAGER_STAGE="$(mktemp -d)"
    mkdir -p "$MANAGER_STAGE/bin" "$MANAGER_STAGE/lib"
    cp -a "$manager_bin" "$MANAGER_STAGE/bin/manager.bin"
    # Общие .so, которых нет в системе платы. boost и OpenSSL берутся оттуда.
    # everest_io остаётся .a и уже вшита в бинарники.
    # date-tz в одних релизах .so, в других .a: .so копируем, .a не ищем.
    stage_sos "$EVEREST_BUILD/lib/everest/framework/lib" 'libframework.so*'
    stage_sos "$EVEREST_BUILD/_deps/libfmt-build" 'libfmt.so*'
    stage_sos "$EVEREST_BUILD/lib/everest/everest_api_types" 'libeverest_api_types.so*'
    stage_sos_if_present "$EVEREST_BUILD/_deps/date-build" 'libdate-tz.so*'
    cat > "$MANAGER_STAGE/bin/manager" << 'EOF'
#!/bin/sh
prefix=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export LD_LIBRARY_PATH="$prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$prefix/bin/manager.bin" "$@"
EOF
    chmod 755 "$MANAGER_STAGE/bin/manager"

    echo "Manager → $BOARD_SSH:$PREFIX/"
    rsync -a -e "$BOARD_SSH_RSH" "$MANAGER_STAGE/bin/" "$BOARD_SSH:$PREFIX/bin/"
    rsync -a -e "$BOARD_SSH_RSH" "$MANAGER_STAGE/lib/" "$BOARD_SSH:$PREFIX/lib/"
    board_remote_ssh "file '$PREFIX/bin/manager.bin' && '$PREFIX/bin/manager' --version"
}

write_remote_run_station() {
    local tmp
    tmp="$(mktemp)"
    cat > "$tmp" << 'EOF'
#!/bin/sh
# Создано scripts/deploy-project.sh. Живёт на плате в custom-modules/.
set -eu
here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
prefix=$(CDPATH= cd -- "$here/.." && pwd)
name=${1:-}
if [ -z "$name" ]; then
    echo "Ошибка: укажите имя станции: $0 <имя>" >&2
    ls -1 "$here/config"/config-*.yaml 2>/dev/null >&2 || true
    exit 1
fi
conf="$here/config/config-$name.yaml"
if [ ! -f "$conf" ]; then
    echo "Ошибка: нет $conf" >&2
    ls -1 "$here/config"/config-*.yaml 2>/dev/null >&2 || true
    exit 1
fi
if [ ! -f "$prefix/bin/manager" ]; then
    echo "Ошибка: нет $prefix/bin/manager" >&2
    exit 1
fi
# SQLite/логи: относительные пути var/* в конфиге. cwd должен быть here.
# SLAC (raw eth) обычно требует root/CAP_NET_RAW — sudo допустим; /tmp для БД не использовать.
mkdir -p "$here/var/everest-logs" "$here/var/everest-tls-keys"
# Каждый запуск — новый файл. Метка — локальное время старта.
mkdir -p "$prefix/log"
log="$prefix/log/everest-$(date +%Y-%m-%d_%H-%M-%S).log"
cd "$here"
echo "лог: $log"
if [ -t 1 ]; then
    "$prefix/bin/manager" --prefix "$prefix" --conf "$conf" 2>&1 | tee -a "$log"
else
    exec "$prefix/bin/manager" --prefix "$prefix" --conf "$conf" >> "$log" 2>&1
fi
EOF
    chmod 755 "$tmp"
    rsync -a -e "$BOARD_SSH_RSH" "$tmp" "$BOARD_SSH:$DEST/run-station.sh"
    board_remote_ssh "chmod +x '$DEST/run-station.sh'"
    rm -f "$tmp"
}

board_remote_ssh_init

echo "Manager на плату…"
install_manager

shopt -s nullglob
module_dirs=("$PROJECT_ROOT"/modules/*/)

# Своего модуля может не быть: тогда выкладываются только модули ядра из конфига.
if [[ ${#module_dirs[@]} -gt 0 ]]; then
    echo "Кросс-сборка модулей"
    declare -A ninja_target=()
    while IFS= read -r target; do
        ninja_target["$target"]=1
    done < <(ninja -C "$BUILD_DIR" -t targets all | awk -F: '{ print $1 }')
    for dir in "${module_dirs[@]}"; do
        name="$(basename "$dir")"
        [[ -f "$dir/manifest.yaml" ]] || continue
        if [[ -z "${ninja_target[$name]:-}" ]]; then
            # Имя с префикса Py EVerest собирает как Python и в эту кросс-сборку не кладёт.
            if [[ "$name" == Py* ]]; then
                echo "Пропуск $name: в кросс-сборке нет цели, имя с префикса Py считается Python-модулем"
            else
                echo "Пропуск $name: в кросс-сборке нет цели"
            fi
            continue
        fi
        ninja -C "$BUILD_DIR" "$name"
    done
fi

mapfile -t wanted < <(awk '/^[[:space:]]*module:[[:space:]]+[A-Za-z0-9_]+[[:space:]]*$/ { print $2 }' "$PROJECT_ROOT"/config/config-*.yaml | sort -u)

board_remote_ensure_dir "$DEST/config"
board_remote_ensure_dir "$PREFIX/share"
board_remote_ensure_dir "$PREFIX/etc/everest"
board_remote_ensure_dir "$MODULES_DEST"

echo "Схемы → $BOARD_SSH:$PREFIX/share/everest/"
rsync -a -e "$BOARD_SSH_RSH" "$HOST_INSTALL_DIR/share/everest" "$BOARD_SSH:$PREFIX/share/"
rsync -a -e "$BOARD_SSH_RSH" "$HOST_INSTALL_DIR/etc/everest/default_logging.cfg" "$BOARD_SSH:$PREFIX/etc/everest/default_logging.cfg"

echo "Конфиги → $BOARD_SSH:$DEST/config/"
rsync -a -e "$BOARD_SSH_RSH" "$PROJECT_ROOT"/config/config-*.yaml "$BOARD_SSH:$DEST/config/"
write_remote_run_station

for name in "${wanted[@]}"; do
    models_dir=""
    if [[ -f "$PROJECT_ROOT/modules/$name/manifest.yaml" ]]; then
        binary="$BUILD_DIR/modules/$name/$name"
        manifest="$PROJECT_ROOT/modules/$name/manifest.yaml"
        models_dir="$PROJECT_ROOT/modules/$name/models"
    else
        binary="$(find "$EVEREST_BUILD" -path "*/${name}/${name}" -type f -print -quit)"
        manifest="$(find "$EVEREST_SRC/modules" -path "*/${name}/manifest.yaml" -type f -print -quit)"
    fi
    if [[ -z "$binary" || ! -f "$binary" || -z "$manifest" || ! -f "$manifest" ]]; then
        echo "Ошибка: модуль $name — нет кросс-бинарника" >&2
        exit 1
    fi
    echo "Модуль $name → $MODULES_DEST/$name/"
    board_remote_ensure_dir "$MODULES_DEST/$name"
    rsync -az -e "$BOARD_SSH_RSH" "$binary" "$manifest" "$BOARD_SSH:$MODULES_DEST/$name/"
    # Карты регистров менеджер читает из share, не из каталога бинарника.
    if [[ -n "$models_dir" && -d "$models_dir" ]]; then
        remote_models="$PREFIX/share/everest/modules/$name/models"
        echo "Модели $name → $remote_models/"
        board_remote_ensure_dir "$remote_models"
        rsync -a --delete -e "$BOARD_SSH_RSH" "$models_dir/" "$BOARD_SSH:$remote_models/"
    fi
done

echo "Выкладка готова: $BOARD_SSH:$DEST"
echo "Скопированы все config/config-*.yaml. Станция не запускалась."
