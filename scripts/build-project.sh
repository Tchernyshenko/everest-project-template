#!/usr/bin/env bash

# Собирает этот репозиторий: модули и интерфейсы станции.
# Ядро EVerest не пересобирает. Станцию не запускает.
#
#   ./scripts/build-project.sh --host
#   ./scripts/build-project.sh --target
#
# Перед --target один раз нужен ./scripts/build-core.sh --target: там же снимается sysroot.
# На плату: ./scripts/deploy-project.sh

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$_script_dir/paths.sh"
# shellcheck disable=SC1091
source "$_script_dir/.lib/build-common.sh"

TARGET="host"
CLEAN_BUILD=false
RUN_GENERATOR=true
RUN_BUILD=true
BUILD_THREADS="$(nproc)"

show_help() {
    echo -e "${BLUE}Сборка станции (проект)${NC}"
    echo "Использование: $0 [ОПЦИИ]"
    echo ""
    echo "Опции:"
    echo "  --host           Собрать на ноутбуке → build/ (по умолчанию)"
    echo "  --target         Кросс ARM64 Linux → build-aarch64/"
    echo "  -g, --gen-only   Только ev-cli"
    echo "  -b, --build-only Только CMake, без ev-cli"
    echo "  -c, --clean      Удалить каталог сборки"
    echo "  -j, --jobs N     Число потоков"
    echo "  -h, --help       Справка"
    echo ""
    echo "После --host:   установка в build/dist, станция не запускается"
    echo "После --target: ./scripts/deploy-project.sh"
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --host) TARGET="host"; shift ;;
        --target) TARGET="aarch64"; shift ;;
        -g|--gen-only) RUN_BUILD=false; shift ;;
        -b|--build-only) RUN_GENERATOR=false; shift ;;
        -c|--clean) CLEAN_BUILD=true; shift ;;
        -j|--jobs|-j*|--jobs=*)
            build_take_jobs "$1" "${2:-}" || exit 1
            shift "$BUILD_SHIFT"
            ;;
        -h|--help) show_help ;;
        *) echo -e "${RED}Неизвестный параметр: $1${NC}"; show_help ;;
    esac
done

if [[ "$TARGET" == "host" ]]; then
    BUILD_DIR="$HOST_BUILD_DIR"
    INSTALL_DIR="$HOST_INSTALL_DIR"
else
    BUILD_DIR="$TARGET_BUILD_DIR"
    INSTALL_DIR="$BOARD_DEST"
fi

echo -e "${BLUE}Пути:${NC}"
echo "  PROJECT_ROOT     = $PROJECT_ROOT"
echo "  EVEREST_CORE_SRC = $EVEREST_CORE_SRC"
echo "  BUILD_DIR        = $BUILD_DIR"
echo "  SYSROOT          = $SYSROOT"
echo "  конфиги          = config/config-*.yaml"

require_everest_sources || exit 1
if [[ ! -d "$EVEREST_CMAKE" ]]; then
    echo -e "${RED}Ошибка: everest-cmake не найден: $EVEREST_CMAKE${NC}"
    exit 1
fi

if [[ "$CLEAN_BUILD" == false ]]; then
    build_require_same_arch "$BUILD_DIR" "$TARGET" || exit 1
fi
if [[ "$CLEAN_BUILD" == true ]]; then
    echo -e "${YELLOW}[Очистка] Удаление $BUILD_DIR, venv остаётся${NC}"
    build_reset_dir "$BUILD_DIR"
fi
mkdir -p "$BUILD_DIR" "$CPM_SOURCE_CACHE"

# venv каталога сборки создаёт edm и не содержит сам edm. Берём первое окружение,
# где есть оба: обычно это venv ядра в $EVEREST_CORE_SRC/build.
echo -e "${YELLOW}[1/4] Поиск venv с edm и ev-cli...${NC}"
VENV_ACTIVATE=""
for path in "$EVEREST_CORE_SRC/build/venv" "$HOST_BUILD_DIR/venv" "$TARGET_BUILD_DIR/venv"; do
    if [[ -x "$path/bin/edm" && -x "$path/bin/ev-cli" ]]; then
        VENV_ACTIVATE="$path/bin/activate"
        break
    fi
done
if [[ -n "$VENV_ACTIVATE" ]]; then
    echo -e "${GREEN}  -> $VENV_ACTIVATE${NC}"
    # shellcheck disable=SC1090
    source "$VENV_ACTIVATE"
else
    echo -e "${YELLOW}  -> venv не найден, edm и ev-cli должны быть в PATH${NC}"
fi

if [[ "$RUN_GENERATOR" == true ]]; then
    if [[ ! -d "$SCHEMAS_DIR" ]]; then
        echo -e "${RED}Ошибка: схемы ev-cli не найдены: $SCHEMAS_DIR${NC}"
        echo "Сначала: ./scripts/build-core.sh --host"
        exit 1
    fi
    if ! command -v ev-cli >/dev/null 2>&1; then
        echo -e "${RED}Ошибка: ev-cli не найден в PATH${NC}"
        exit 1
    fi

    mapfile -t INTERFACES < <(
        {
            find "$PROJECT_ROOT/interfaces" -maxdepth 1 -type f -name '*.yaml' -printf '%f\n' 2>/dev/null | sed 's/\.yaml$//'
            find "$PROJECT_ROOT/interfaces" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null
        } | sort -u
    )
    mapfile -t MODULES < <(
        find "$PROJECT_ROOT/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort
    )

    EVEREST_DIRS=("$PROJECT_ROOT" "$EVEREST_CORE_SRC")
    EVEREST_PROJECTS=(everest-core "$(basename "$EVEREST_CORE_SRC")")

    echo -e "${YELLOW}[2/4] Генерация заголовков интерфейсов...${NC}"
    if [[ ${#INTERFACES[@]} -eq 0 ]]; then
        echo -e "${BLUE}  -> interfaces/ пуст — пропуск${NC}"
    else
        for iface in "${INTERFACES[@]}"; do
            echo "  -> $iface"
            ev-cli interface generate-headers \
                --work-dir "$PROJECT_ROOT" \
                --everest-dir "${EVEREST_DIRS[@]}" \
                --everest-projects "${EVEREST_PROJECTS[@]}" \
                --schemas-dir "$SCHEMAS_DIR" \
                "$iface"
        done
    fi

    echo -e "${YELLOW}[3/4] Скелеты модулей...${NC}"
    if [[ ${#MODULES[@]} -eq 0 ]]; then
        echo -e "${YELLOW}  -> modules/ пуст${NC}"
    else
        for mod in "${MODULES[@]}"; do
            echo "  -> $mod"
            ev-cli module create \
                --work-dir "$PROJECT_ROOT" \
                --everest-dir "${EVEREST_DIRS[@]}" \
                --everest-projects "${EVEREST_PROJECTS[@]}" \
                --schemas-dir "$SCHEMAS_DIR" \
                "$mod"
        done
    fi
else
    echo -e "${BLUE}[Пропуск] ev-cli${NC}"
fi

if [[ "$RUN_BUILD" != true ]]; then
    echo -e "${BLUE}[Пропуск] CMake${NC}"
    exit 0
fi

if ! command -v edm >/dev/null 2>&1; then
    echo -e "${RED}Ошибка: edm не найден в PATH${NC}"
    exit 1
fi

build_cmake_flags "$PROJECT_ROOT" "$BUILD_DIR" "$INSTALL_DIR"

if [[ "$TARGET" == "aarch64" ]]; then
    if [[ ! -f "$SYSROOT/.complete" ]]; then
        echo -e "${RED}Ошибка: нет готового sysroot: $SYSROOT${NC}"
        echo "Один раз: ./scripts/build-core.sh --target"
        echo "или обновить: ./scripts/build-core.sh --target --refresh-sysroot"
        exit 1
    fi
    if [[ -z "$INSTALL_DIR" ]]; then
        echo -e "${RED}Ошибка: задайте BOARD_USER в board.env — префикс установки на плате пуст${NC}"
        exit 1
    fi
    _gcc_ver="$(build_aarch64_gcc_major)" || exit 1
    CMAKE_FLAGS+=(-DCMAKE_TOOLCHAIN_FILE="$PROJECT_ROOT/cmake/toolchain-aarch64.cmake")
    echo -e "${BLUE}Плата: aarch64-linux-gnu-g++-${_gcc_ver}, Ninja${NC}"
else
    echo -e "${BLUE}Хост: $(uname -s) $(uname -m)${NC}"
fi

echo -e "${YELLOW}[4/4] Конфигурация CMake...${NC}"
cmake "${CMAKE_FLAGS[@]}"

echo -e "${YELLOW}Сборка на $BUILD_THREADS потоках...${NC}"
cmake --build "$BUILD_DIR" -j "$BUILD_THREADS"

if [[ "$TARGET" == "host" ]]; then
    echo -e "${YELLOW}Установка в $INSTALL_DIR${NC}"
    cmake --install "$BUILD_DIR" --strip
    echo -e "${GREEN}Готово. Станция не запускалась. Скрипты лежат в $BUILD_DIR/run-scripts/${NC}"
else
    echo -e "${GREEN}Готово. На плату: ./scripts/deploy-project.sh${NC}"
fi
