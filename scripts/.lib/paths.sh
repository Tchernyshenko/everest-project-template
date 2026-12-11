# Подключают скрипты сборки и выкладки. Сам по себе ничего не запускает.
# Лежит в scripts/.lib/ → корень репозитория на два уровня выше.
#
# Приоритет: окружение > board.env > git_tag в dependencies.yaml > значение по умолчанию.
# Релиз приложения — git_tag ключа everest-core. Каталог: $EVEREST_WORKSPACE/EVerest-<git_tag>.
# Параметры платы задавайте в board.env, этот файл править не нужно.

# shellcheck shell=bash

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Печатает git_tag ключа everest-core.
# 0 — тег на stdout, 1 — ключа нет, 2 — тег не годится как имя каталога.
_everest_release_tag() {
    local file="$1" line key="" tag
    [[ -f "$file" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "$line" ]] && continue
        if [[ "$line" != *" "* && "$line" == *: ]]; then
            key="${line%:}"
            continue
        fi
        if [[ "$key" == "everest-core" && "$line" == git_tag:* ]]; then
            tag="${line#git_tag:}"
            tag="${tag#"${tag%%[![:space:]]*}"}"
            tag="${tag%"${tag##*[![:space:]]}"}"
            tag="${tag#\"}"
            tag="${tag%\"}"
            tag="${tag#\'}"
            tag="${tag%\'}"
            if [[ "$tag" =~ ^[A-Za-z0-9._+-]+$ ]]; then
                printf '%s\n' "$tag"
                return 0
            fi
            echo "Ошибка: git_tag everest-core в $file не годится как имя каталога: $tag" >&2
            return 2
        fi
    done < "$file"
    return 1
}

_path_vars=(
    EVEREST_VERSION EVEREST_WORKSPACE EVEREST_CORE_SRC EVEREST_CORE_BUILD
    EVEREST_CMAKE SCHEMAS_DIR CPM_SOURCE_CACHE TARGET_ARCH SYSROOT
    HOST_BUILD_DIR HOST_INSTALL_DIR TARGET_BUILD_DIR
    BOARD_USER BOARD_HOST
    AARCH64_MCPU AARCH64_GCC_VERSION PIP_DEFAULT_TIMEOUT
    BOARD_SSH BOARD_SSH_PASSWORD BOARD_PREFIX BOARD_DEST STATION_CONFIG
)

if [[ -f "$PROJECT_ROOT/board.env" ]]; then
    # Запоминаем заданное в окружении, чтобы board.env это не перетёр.
    _from_env=()
    for _v in "${_path_vars[@]}"; do
        if [[ -n "${!_v:-}" ]]; then _from_env+=("$_v=${!_v}"); fi
    done
    # Без set -a: иначе вычисленные BOARD_SSH и BOARD_PREFIX наследуются дочерними
    # скриптами и перебивают новые BOARD_HOST или правки в board.env.
    # shellcheck disable=SC1091
    source "$PROJECT_ROOT/board.env"
    # Эти читают не наши скрипты (ssh askpass, cmake, pip), их нужно экспортировать.
    export BOARD_SSH_PASSWORD AARCH64_MCPU AARCH64_GCC_VERSION PIP_DEFAULT_TIMEOUT
    for _kv in "${_from_env[@]+"${_from_env[@]}"}"; do export "${_kv?}"; done
    unset _from_env _kv
fi

: "${PIP_DEFAULT_TIMEOUT:=100}"
export PIP_DEFAULT_TIMEOUT

# ── EVerest ──
# Пустой EVEREST_VERSION и EVEREST_CORE_SRC — берём релиз приложения из dependencies.yaml.
if [[ -z "${EVEREST_VERSION:-}" && -z "${EVEREST_CORE_SRC:-}" ]]; then
    _everest_tag_rc=0
    _everest_tag="$(_everest_release_tag "$PROJECT_ROOT/dependencies.yaml")" || _everest_tag_rc=$?
    if [[ "$_everest_tag_rc" -eq 2 ]]; then
        exit 1
    fi
    if [[ "$_everest_tag_rc" -eq 0 && -n "${_everest_tag}" ]]; then
        EVEREST_VERSION="$_everest_tag"
    fi
    unset _everest_tag _everest_tag_rc
fi
if [[ -z "${EVEREST_VERSION:-}" ]]; then
    echo "Ошибка: задайте git_tag ключа everest-core в dependencies.yaml или EVEREST_VERSION" >&2
    exit 1
fi
: "${EVEREST_WORKSPACE:=$HOME/Everest}"
: "${EVEREST_CORE_SRC:=$EVEREST_WORKSPACE/EVerest-$EVEREST_VERSION}"
: "${TARGET_ARCH:=aarch64}"
: "${EVEREST_CORE_BUILD:=$EVEREST_CORE_SRC/build-$TARGET_ARCH}"
: "${EVEREST_CMAKE:=$EVEREST_WORKSPACE/everest-cmake}"
: "${SCHEMAS_DIR:=$EVEREST_CORE_SRC/lib/everest/framework/schemas}"

# ── Кэш и sysroot (по отдельности: очистка кэша не должна сносить sysroot) ──
: "${CPM_SOURCE_CACHE:=$EVEREST_WORKSPACE/cpm-source-cache}"
: "${SYSROOT:=$EVEREST_WORKSPACE/sysroots/$TARGET_ARCH}"

# ── Сборка ──
: "${HOST_BUILD_DIR:=$PROJECT_ROOT/build}"
: "${HOST_INSTALL_DIR:=$HOST_BUILD_DIR/dist}"
: "${TARGET_BUILD_DIR:=$PROJECT_ROOT/build-$TARGET_ARCH}"

# ── Плата: в board.env достаточно BOARD_USER и BOARD_HOST ──
# BOARD_SSH и BOARD_PREFIX вычисляются из них, если не заданы явно.
if [[ -z "${BOARD_SSH:-}" && -n "${BOARD_HOST:-}" ]]; then
    BOARD_SSH="${BOARD_USER:+$BOARD_USER@}$BOARD_HOST"
fi
if [[ -z "${BOARD_PREFIX:-}" && -n "${BOARD_DEST:-}" ]]; then
    BOARD_PREFIX="$(dirname "$BOARD_DEST")"
fi
if [[ -z "${BOARD_PREFIX:-}" && -n "${BOARD_USER:-}" ]]; then
    if [[ "$BOARD_USER" == root ]]; then _home=/root; else _home="/home/$BOARD_USER"; fi
    BOARD_PREFIX="$_home/Everest/EVerest-$EVEREST_VERSION"
    unset _home
fi
: "${BOARD_PREFIX:=}"
: "${BOARD_DEST:=${BOARD_PREFIX:+$BOARD_PREFIX/custom-modules}}"
: "${STATION_CONFIG:=}"

# Экспортируем только то, что читают cmake и ev-cli. Остальные пути каждый скрипт
# вычисляет сам, иначе унаследованные значения перебили бы новые настройки.
export EVEREST_WORKSPACE CPM_SOURCE_CACHE SYSROOT
unset _path_vars _v

# Пример: require_vars BOARD_SSH BOARD_PREFIX || exit 1
require_vars() {
    local name
    for name in "$@"; do
        if [[ -z "${!name:-}" ]]; then
            echo "Ошибка: задайте $name в board.env" >&2
            return 1
        fi
    done
}

# Нет каталога релиза — список уже установленных EVerest-* и как выбрать другой.
require_everest_sources() {
    if [[ -d "$EVEREST_CORE_SRC" ]]; then
        return 0
    fi
    echo "Ошибка: нет исходников $EVEREST_CORE_SRC" >&2
    echo "Выбран релиз ${EVEREST_VERSION}. Каталог: $EVEREST_WORKSPACE/EVerest-<git_tag>." >&2
    echo "Приложение задаёт релиз строкой git_tag ключа everest-core в dependencies.yaml." >&2
    echo "Окружение и board.env (EVEREST_VERSION или EVEREST_CORE_SRC) перекрывают её." >&2
    local d found=0
    while IFS= read -r d; do
        [[ -n "$d" ]] || continue
        echo "  установлен: $d" >&2
        found=1
    done < <(find "$EVEREST_WORKSPACE" -mindepth 1 -maxdepth 1 -type d -name 'EVerest-*' 2>/dev/null | sort || true)
    if [[ "$found" -eq 0 ]]; then
        echo "В $EVEREST_WORKSPACE нет каталогов EVerest-*." >&2
    fi
    return 1
}
