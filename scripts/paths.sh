# Переменные сборки и выкладки.
# Файл не запускают. Его подключают три команды в этом каталоге:
#   build-core.sh  — ядро EVerest
#   build-project.sh  — этот репозиторий
#   deploy-project.sh — копирование на плату
#
# Откуда берётся значение, по порядку:
#   1. окружение
#   2. board.env в корне репозитория
#   3. значение по умолчанию ниже
#
# git_tag в dependencies.yaml — ссылка, которую забирает CPM.
# Каталог исходников по умолчанию — $EVEREST_WORKSPACE/EVerest-<git_tag>.
# Каталог на плате называется так же, как каталог исходников.
# Свои значения пишите в board.env, этот файл для них править не нужно.

# shellcheck shell=bash

# Корень репозитория: каталог над scripts/.
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Имена, которые можно задать снаружи.
# Непустое окружение запоминаем и возвращаем после board.env,
# иначе старый дочерний процесс затрёт свежий board.env.
_path_vars=(
    EVEREST_WORKSPACE EVEREST_CORE_SRC EVEREST_CORE_BUILD
    EVEREST_CMAKE SCHEMAS_DIR CPM_SOURCE_CACHE SYSROOT
    HOST_BUILD_DIR HOST_INSTALL_DIR TARGET_BUILD_DIR
    BOARD_USER BOARD_HOST
    AARCH64_MCPU AARCH64_GCC_VERSION PIP_DEFAULT_TIMEOUT
    BOARD_SSH BOARD_SSH_PASSWORD BOARD_PREFIX BOARD_DEST
)

if [[ -f "$PROJECT_ROOT/board.env" ]]; then
    _from_env=()
    for _v in "${_path_vars[@]}"; do
        if [[ -n "${!_v:-}" ]]; then _from_env+=("$_v=${!_v}"); fi
    done
    # shellcheck disable=SC1091
    source "$PROJECT_ROOT/board.env"
    for _kv in "${_from_env[@]+"${_from_env[@]}"}"; do export "${_kv?}"; done
    unset _from_env _kv
fi
unset _path_vars _v

export PROJECT_ROOT

# Каталог на машине разработчика: исходники ядра, everest-cmake, sysroot, кэш CPM.
export EVEREST_WORKSPACE="${EVEREST_WORKSPACE:-$HOME/Everest}"

# Дерево исходников ядра. Пусто — $EVEREST_WORKSPACE/EVerest-<git_tag>.
if [[ -z "${EVEREST_CORE_SRC:-}" ]]; then
    _tag=""
    if [[ -f "$PROJECT_ROOT/dependencies.yaml" ]]; then
        _tag="$(awk '/^everest-core:/{k=1} k && $1=="git_tag:"{print $2; exit}' "$PROJECT_ROOT/dependencies.yaml")" || _tag=""
    fi
    _tag="${_tag#\"}"
    _tag="${_tag%\"}"
    _tag="${_tag#\'}"
    _tag="${_tag%\'}"
    if [[ ! "${_tag}" =~ ^[A-Za-z0-9._+-]+$ ]]; then
        echo "Ошибка: задайте git_tag ключа everest-core в dependencies.yaml или EVEREST_CORE_SRC" >&2
        exit 1
    fi
    EVEREST_CORE_SRC="$EVEREST_WORKSPACE/EVerest-${_tag}"
    unset _tag
fi
export EVEREST_CORE_SRC

# Кросс-сборка ядра, каталог everest-cmake и схемы ev-cli.
export EVEREST_CORE_BUILD="${EVEREST_CORE_BUILD:-$EVEREST_CORE_SRC/build-aarch64}"
export EVEREST_CMAKE="${EVEREST_CMAKE:-$EVEREST_WORKSPACE/everest-cmake}"
export SCHEMAS_DIR="${SCHEMAS_DIR:-$EVEREST_CORE_SRC/lib/everest/framework/schemas}"

# Кэш CPM и sysroot лежат рядом и чистятся по отдельности.
export CPM_SOURCE_CACHE="${CPM_SOURCE_CACHE:-$EVEREST_WORKSPACE/cpm-source-cache}"
export SYSROOT="${SYSROOT:-$EVEREST_WORKSPACE/sysroots/aarch64}"

# Сборка этого репозитория: host и плата.
export HOST_BUILD_DIR="${HOST_BUILD_DIR:-$PROJECT_ROOT/build}"
export HOST_INSTALL_DIR="${HOST_INSTALL_DIR:-$HOST_BUILD_DIR/dist}"
export TARGET_BUILD_DIR="${TARGET_BUILD_DIR:-$PROJECT_ROOT/build-aarch64}"

# Кросс-компилятор и таймаут pip. Пустые AARCH64_* значат «взять из sysroot / базовый ARM64».
export PIP_DEFAULT_TIMEOUT="${PIP_DEFAULT_TIMEOUT:-100}"
export AARCH64_GCC_VERSION="${AARCH64_GCC_VERSION:-}"
export AARCH64_MCPU="${AARCH64_MCPU:-}"

# Плата. В board.env обычно хватает BOARD_USER и BOARD_HOST.
export BOARD_USER="${BOARD_USER:-}"
export BOARD_HOST="${BOARD_HOST:-}"
export BOARD_SSH_PASSWORD="${BOARD_SSH_PASSWORD:-}"

# user@host. Пароль, если задан, читает ssh askpass.
if [[ -z "${BOARD_SSH:-}" && -n "${BOARD_HOST}" ]]; then
    BOARD_SSH="${BOARD_USER:+$BOARD_USER@}${BOARD_HOST}"
fi
export BOARD_SSH="${BOARD_SSH:-}"

# Каталог установки на плате и каталог конфигов станции внутри него.
if [[ -z "${BOARD_PREFIX:-}" && -n "${BOARD_DEST:-}" ]]; then
    BOARD_PREFIX="$(dirname "$BOARD_DEST")"
fi
if [[ -z "${BOARD_PREFIX:-}" && -n "${BOARD_USER}" ]]; then
    if [[ "$BOARD_USER" == root ]]; then
        BOARD_PREFIX="/root/Everest/$(basename "$EVEREST_CORE_SRC")"
    else
        BOARD_PREFIX="/home/${BOARD_USER}/Everest/$(basename "$EVEREST_CORE_SRC")"
    fi
fi
export BOARD_PREFIX="${BOARD_PREFIX:-}"
export BOARD_DEST="${BOARD_DEST:-${BOARD_PREFIX:+$BOARD_PREFIX/custom-modules}}"
