# Окружение тулчейна CLion «Everest toolchain».
# CLion делает source этого файла перед cmake и сборкой.
# Не запускайте как обычный скрипт с set -e: его подключают через source.

_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$_script_dir/paths.sh"

export EVEREST_WORKSPACE
export CPM_SOURCE_CACHE
export SYSROOT
export PIP_DEFAULT_TIMEOUT="${PIP_DEFAULT_TIMEOUT:-100}"

# venv каталога сборки создаёт edm и сам edm не содержит.
# Берём первое окружение, где есть оба: обычно это venv ядра этого релиза.
_venv=""
for _candidate in \
    "$EVEREST_CORE_SRC/build/venv" \
    "$HOST_BUILD_DIR/venv" \
    "$TARGET_BUILD_DIR/venv"
do
    if [[ -x "$_candidate/bin/edm" && -x "$_candidate/bin/ev-cli" ]]; then
        _venv="$_candidate"
        break
    fi
done

if [[ -n "$_venv" ]]; then
    # activate не вызываем: CLion подключает файл в ограниченном окружении.
    export VIRTUAL_ENV="$_venv"
    export PATH="$_venv/bin:${PATH:-/usr/bin:/bin}"
    unset PYTHONHOME
else
    echo "everest_toolchain.env.sh: venv с edm и ev-cli не найден. Сначала: ./scripts/build-everest.sh --host" >&2
fi

unset _script_dir _candidate _venv
