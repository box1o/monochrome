#!/usr/bin/env bash

backup::logging() {
    local directory="${XDG_STATE_HOME:-$HOME/.local/state}/monochrome/backups"
    umask 077
    server::outside_git "$(path::absolute "$directory")"
    exec::run --quiet mkdir -p -- "$directory"
    exec::run --quiet chmod 700 "$directory"
    EXEC_LOG_FILE="$directory/backup.log"
    if [[ -f $EXEC_LOG_FILE ]] && (($(exec::query stat -c %s "$EXEC_LOG_FILE") > 5242880)); then
        exec::run --quiet mv -f -- "$EXEC_LOG_FILE" "$EXEC_LOG_FILE.previous"
    fi
    export EXEC_LOG_FILE
    printf '\n--- %(%Y-%m-%d %H:%M:%S%z)T ---\n' -1 >>"$EXEC_LOG_FILE"
    exec::run --quiet chmod 600 "$EXEC_LOG_FILE"
    trap 'result=$?; if ((result != 0)); then log::error "Backup operation failed. Details: $EXEC_LOG_FILE"; fi' EXIT
}
