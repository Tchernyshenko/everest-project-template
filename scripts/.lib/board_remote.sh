# Внутренние SSH-хелперы для платы. Не запускать вручную.
# Подключать после paths.sh: source "…/.lib/board_remote.sh"

# shellcheck shell=bash

ASKPASS_FILE=""
SSH_OPTS=()
BOARD_SSH_RSH=""
_board_extra_cleanups=()

board_remote_cleanup() {
    local fn
    for fn in "${_board_extra_cleanups[@]+"${_board_extra_cleanups[@]}"}"; do
        "$fn" || true
    done
    if [[ -n "${ASKPASS_FILE:-}" ]]; then
        rm -f "$ASKPASS_FILE"
        ASKPASS_FILE=""
    fi
}

board_remote_on_exit() { _board_extra_cleanups+=("$1"); }

board_remote_ssh_init() {
    if [[ -z "${BOARD_SSH:-}" ]]; then
        echo "Ошибка: задайте BOARD_USER и BOARD_HOST в board.env (образец: board.env.example)" >&2
        exit 1
    fi
    SSH_OPTS=(-o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)
    if [[ -n "${ASKPASS_FILE:-}" ]]; then rm -f "$ASKPASS_FILE"; fi
    ASKPASS_FILE=""
    if [[ -n "${BOARD_SSH_PASSWORD:-}" ]]; then
        ASKPASS_FILE="$(mktemp)"
        cat > "$ASKPASS_FILE" << 'EOF'
#!/bin/sh
printf '%s\n' "$BOARD_SSH_PASSWORD"
EOF
        chmod 700 "$ASKPASS_FILE"
        export SSH_ASKPASS="$ASKPASS_FILE"
        export SSH_ASKPASS_REQUIRE=force
        SSH_OPTS+=(-o PreferredAuthentications=password -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1)
    else
        SSH_OPTS+=(-o BatchMode=yes)
    fi
    BOARD_SSH_RSH="$(printf '%q ' ssh "${SSH_OPTS[@]}")"
    trap board_remote_cleanup EXIT
}

board_remote_ssh() { ssh "${SSH_OPTS[@]}" "$BOARD_SSH" "$@"; }

board_remote_ensure_dir() {
    local remote_dir="$1"
    if ! board_remote_ssh \
        "mkdir -p '$remote_dir' 2>/dev/null || true; if test -w '$remote_dir'; then exit 0; fi; sudo -n mkdir -p '$remote_dir' && sudo -n chown \$(id -u):\$(id -g) '$remote_dir' && test -w '$remote_dir'"; then
        echo "Ошибка: нет входа на $BOARD_SSH или каталог $remote_dir недоступен для записи" >&2
        exit 1
    fi
}

board_remote_sysroot_ok() {
    [[ -f "${SYSROOT}/.complete" ]]
}

# Абсолютные ссылки внутри sysroot делает относительными, иначе они ведут в систему хоста.
board_remote_relink() {
    local root="$1" link target rel
    while IFS= read -r -d '' link; do
        target="$(readlink "$link")"
        rel="$(realpath -s -m --relative-to="$(dirname "$link")" "$root$target")" || return 1
        ln -sfn "$rel" "$link" || return 1
    done < <(find "$root" -type l -lname '/*' -print0)
}

# Снимает sysroot с платы в $SYSROOT. На плате должны стоять все нужные -dev пакеты.
board_remote_fetch_sysroot() {
    local final="${SYSROOT:?SYSROOT не задан}"
    local tmp="${final%/}.tmp"
    board_remote_ssh_init
    echo "Sysroot с $BOARD_SSH → $final"
    rm -rf "$tmp"
    mkdir -p "$tmp" || exit 1

    # Каталоги целиком: новая зависимость не требует правки скрипта.
    # Если на плате /lib это ссылка на usr/lib, она скопируется как ссылка.
    local paths=(/lib /lib64 /usr/include /usr/lib /usr/share/pkgconfig /etc/alternatives)
    rsync -aR --ignore-missing-args -e "$BOARD_SSH_RSH" \
        --exclude='/lib/firmware' --exclude='/lib/modules' \
        --exclude='/usr/lib/firmware' --exclude='/usr/lib/modules' \
        "${paths[@]/#/$BOARD_SSH:}" "$tmp/" || exit 1

    board_remote_relink "$tmp" || exit 1
    touch "$tmp/.complete" || exit 1
    rm -rf "$final"
    mv "$tmp" "$final" || exit 1
    echo "Sysroot готов: $final"
}

# Если sysroot нет или force=1 — снять с платы.
board_remote_ensure_sysroot() {
    local force="${1:-0}"
    if [[ "$force" != "1" ]] && board_remote_sysroot_ok; then
        echo "Sysroot уже есть: $SYSROOT"
        return 0
    fi
    board_remote_fetch_sysroot
}
