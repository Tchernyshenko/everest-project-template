#!/usr/bin/env bash

# Сборка ядра EVerest ($EVEREST_CORE_SRC).
#
#   ./scripts/build-everest.sh --host
#   ./scripts/build-everest.sh --target              # при необходимости снимет sysroot
#   ./scripts/build-everest.sh --target --refresh-sysroot
#
# Дальше: ./scripts/build-project.sh
# На плату: ./scripts/deploy-project.sh

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$_script_dir/.lib/paths.sh"
# shellcheck disable=SC1091
source "$_script_dir/.lib/build.sh"

TARGET="host"
CLEAN_BUILD=false
REFRESH_SYSROOT=false
BUILD_THREADS="$(nproc)"

show_help() {
    echo -e "${BLUE}Сборка ядра EVerest${NC}"
    echo "Использование: $0 [ОПЦИИ]"
    echo ""
    echo "Опции:"
    echo "  --host                 Сборка для ноутбука → \$EVEREST_CORE_SRC/build"
    echo "  --target               Кросс ARM64 Linux → build-aarch64 (+ sysroot с платы, если нет)"
    echo "  --refresh-sysroot      С --target: снять sysroot заново, даже если уже есть"
    echo "  -c, --clean            Удалить каталог сборки перед конфигурацией"
    echo "  -j, --jobs N           Число потоков (по умолчанию: $(nproc))"
    echo "  -h, --help             Справка"
    echo ""
    echo "Дальше: ./scripts/build-project.sh --host"
    echo "Выкладка на плату: ./scripts/deploy-project.sh"
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --host) TARGET="host"; shift ;;
        --target) TARGET="aarch64"; shift ;;
        --refresh-sysroot) REFRESH_SYSROOT=true; shift ;;
        -c|--clean) CLEAN_BUILD=true; shift ;;
        -j|--jobs|-j*|--jobs=*)
            build_take_jobs "$1" "${2:-}" || exit 1
            shift "$BUILD_SHIFT"
            ;;
        -h|--help) show_help ;;
        *) echo -e "${RED}Неизвестный параметр: $1${NC}"; show_help ;;
    esac
done

require_everest_sources || exit 1
if [[ ! -d "$EVEREST_CMAKE" ]]; then
    echo -e "${RED}Ошибка: everest-cmake не найден: $EVEREST_CMAKE${NC}"
    exit 1
fi

if [[ "$TARGET" == "host" ]]; then
    BUILD_DIR="$EVEREST_CORE_SRC/build"
    INSTALL_DIR="$BUILD_DIR/dist"
else
    BUILD_DIR="$EVEREST_CORE_BUILD"
    INSTALL_DIR="${BOARD_PREFIX:-$BUILD_DIR/dist}"
fi

echo -e "${BLUE}Пути:${NC}"
echo "  EVEREST_WORKSPACE = $EVEREST_WORKSPACE"
echo "  EVEREST_VERSION   = $EVEREST_VERSION"
echo "  EVEREST_CORE_SRC  = $EVEREST_CORE_SRC"
echo "  SYSROOT           = $SYSROOT"
echo "  BUILD_DIR         = $BUILD_DIR"

if [[ "$CLEAN_BUILD" == false ]]; then
    build_require_same_arch "$BUILD_DIR" "$TARGET" || exit 1
fi
if [[ "$CLEAN_BUILD" == true ]]; then
    echo -e "${YELLOW}[Очистка] Удаление $BUILD_DIR, venv остаётся${NC}"
    build_reset_dir "$BUILD_DIR"
fi
mkdir -p "$BUILD_DIR" "$CPM_SOURCE_CACHE"

build_cmake_flags "$EVEREST_CORE_SRC" "$BUILD_DIR" "$INSTALL_DIR"

if [[ "$TARGET" == "aarch64" ]]; then
    # shellcheck disable=SC1091
    source "$_script_dir/.lib/board_remote.sh"
    force=0
    [[ "$REFRESH_SYSROOT" == true ]] && force=1
    echo -e "${YELLOW}Sysroot для кросс-сборки…${NC}"
    board_remote_ensure_sysroot "$force"
    _gcc_ver="$(build_aarch64_gcc_major)" || exit 1
    TOOLCHAIN="$PROJECT_ROOT/cmake/toolchain-aarch64.cmake"
    [[ -f "$TOOLCHAIN" ]] || { echo -e "${RED}Ошибка: нет toolchain: $TOOLCHAIN${NC}"; exit 1; }
    CMAKE_FLAGS+=(-DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN")
    echo -e "${BLUE}Плата: aarch64-linux-gnu-g++-${_gcc_ver}, Ninja${NC}"
else
    if [[ "$REFRESH_SYSROOT" == true ]]; then
        echo -e "${YELLOW}--refresh-sysroot без --target игнорируется${NC}"
    fi
    echo -e "${BLUE}Хост: $(uname -s) $(uname -m), Ninja${NC}"
fi

echo -e "${YELLOW}Конфигурация CMake...${NC}"
cmake "${CMAKE_FLAGS[@]}"

echo -e "${YELLOW}Сборка на $BUILD_THREADS потоках...${NC}"
cmake --build "$BUILD_DIR" -j "$BUILD_THREADS"

if [[ "$TARGET" == "host" ]]; then
    echo -e "${YELLOW}Установка в $INSTALL_DIR${NC}"
    cmake --install "$BUILD_DIR" --strip
    MANAGER_BIN="$INSTALL_DIR/bin/manager"
    if [[ -x "$MANAGER_BIN" ]]; then
        echo -e "${GREEN}Готово. $MANAGER_BIN --version${NC}"
        "$MANAGER_BIN" --version || true
    else
        echo -e "${GREEN}Готово: $BUILD_DIR${NC}"
    fi
    echo -e "${BLUE}Дальше: ./scripts/build-project.sh --host${NC}"
else
    MANAGER_BIN="$BUILD_DIR/lib/everest/framework/src/manager"
    if [[ -f "$MANAGER_BIN" ]]; then
        echo -e "${GREEN}Готово. Архитектура:${NC}"
        file "$MANAGER_BIN"
    fi
    echo -e "${GREEN}На плату: ./scripts/deploy-project.sh${NC}"
fi
