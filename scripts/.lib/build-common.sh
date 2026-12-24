# Внутренний хелпер build-core.sh и build-project.sh.
# Пользователь его не запускает и не правит. Подключать после scripts/paths.sh.

# shellcheck shell=bash

# Разбирает -j / --jobs / --jobs=N. Ставит BUILD_THREADS и BUILD_SHIFT.
build_take_jobs() {
    local flag="$1"
    local next="${2-}"
    case "$flag" in
        -j|--jobs)
            if [[ -z "$next" || "$next" == -* || ! "$next" =~ ^[0-9]+$ ]]; then
                echo -e "${RED:-}Ошибка: $flag требует число потоков${NC:-}" >&2
                return 1
            fi
            BUILD_THREADS="$next"
            BUILD_SHIFT=2
            ;;
        -j*)
            BUILD_THREADS="${flag#-j}"
            if [[ -z "$BUILD_THREADS" || ! "$BUILD_THREADS" =~ ^[0-9]+$ ]]; then
                echo -e "${RED:-}Ошибка: неверный формат $flag (ожидается -jN)${NC:-}" >&2
                return 1
            fi
            BUILD_SHIFT=1
            ;;
        --jobs=*)
            BUILD_THREADS="${flag#--jobs=}"
            if [[ -z "$BUILD_THREADS" || ! "$BUILD_THREADS" =~ ^[0-9]+$ ]]; then
                echo -e "${RED:-}Ошибка: неверный формат $flag (ожидается --jobs=N)${NC:-}" >&2
                return 1
            fi
            BUILD_SHIFT=1
            ;;
        *)
            echo -e "${RED:-}Ошибка: $flag не задаёт число потоков${NC:-}" >&2
            return 1
            ;;
    esac
}

# Host-каталог нельзя продолжать как кросс, и наоборот. --clean вызывает это до удаления.
build_require_same_arch() {
    local dir="$1"
    local target="$2"
    local cache="$dir/CMakeCache.txt"
    [[ -f "$cache" ]] || return 0
    if [[ "$target" == "host" ]] && grep -q 'toolchain-aarch64.cmake' "$cache"; then
        echo -e "${RED:-}Ошибка: $dir собран для платы. Повторите с --clean${NC:-}" >&2
        return 1
    fi
    if [[ "$target" == "aarch64" ]] && ! grep -q 'toolchain-aarch64.cmake' "$cache"; then
        echo -e "${RED:-}Ошибка: $dir собран не для платы. Повторите с --clean${NC:-}" >&2
        return 1
    fi
}

# Удаляет каталог сборки и возвращает на место venv, если он был.
build_reset_dir() {
    local dir="$1"
    local keep
    if [[ -d "$dir/venv" ]]; then
        keep="$(mktemp -d)"
        mv "$dir/venv" "$keep/venv"
        rm -rf "$dir"
        mkdir -p "$dir"
        mv "$keep/venv" "$dir/venv"
        rm -rf "$keep"
    else
        rm -rf "$dir"
        mkdir -p "$dir"
    fi
}

# Печатает мажор g++. Ошибка, если пакета g++-<N>-aarch64-linux-gnu нет.
build_aarch64_gcc_major() {
    local ver="${AARCH64_GCC_VERSION:-}"
    if [[ -z "$ver" ]]; then
        ver="$(find "$SYSROOT/usr/include/c++" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort -V | tail -1)"
    fi
    if [[ -z "$ver" ]] || ! command -v "aarch64-linux-gnu-g++-${ver}" >/dev/null 2>&1; then
        echo -e "${RED:-}Ошибка: нет aarch64-linux-gnu-g++-${ver:-<N>} (пакет g++-<N>-aarch64-linux-gnu)${NC:-}" >&2
        echo "N берётся из $SYSROOT/usr/include/c++. Переопределение: AARCH64_GCC_VERSION в board.env." >&2
        return 1
    fi
    printf '%s\n' "$ver"
}

# Нет каталога исходников — список уже установленных EVerest-* и как выбрать другой.
require_everest_sources() {
    if [[ -d "$EVEREST_CORE_SRC" ]]; then
        return 0
    fi
    echo "Ошибка: нет исходников $EVEREST_CORE_SRC" >&2
    echo "Каталог по умолчанию — $EVEREST_WORKSPACE/EVerest-<git_tag>." >&2
    echo "git_tag задаёт ключ everest-core в dependencies.yaml." >&2
    echo "Другой каталог — EVEREST_CORE_SRC в board.env или в окружении." >&2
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

# Заполняет CMAKE_FLAGS общими ключами обеих сборок.
build_cmake_flags() {
    local src="$1"
    local dir="$2"
    local prefix="$3"
    CMAKE_FLAGS=(
        -G Ninja
        -S "$src"
        -B "$dir"
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
        -DCMAKE_PREFIX_PATH="$EVEREST_WORKSPACE"
        -DCPM_SOURCE_CACHE="$CPM_SOURCE_CACHE"
        -DBUILD_TESTING=OFF
        -DEVEREST_ENABLE_PY_SUPPORT=OFF
        -DEVEREST_BUILD_DOCS=OFF
        -DCMAKE_INSTALL_PREFIX="$prefix"
    )
}
