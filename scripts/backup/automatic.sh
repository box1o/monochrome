#!/usr/bin/env bash
# shellcheck disable=SC2016

backup::save_selection() {
    local folders='[]'
    [[ -z $BACKUP_FOLDERS ]] || folders=$(exec::query jq -c . "$BACKUP_FOLDERS")
    exec::query jq -n --arg root "$BACKUP_ROOT" --arg services "$BACKUP_SERVICES" \
        --arg drive "$(args::get drive)" --argjson folders "$folders" \
        '{root:$root,services:$services,drive:$drive,folders:$folders}' |
        fs::atomic_write "$BACKUP_CONFIG/selection.json"
}

backup::automatic() {
    local action=$1
    if [[ $action == toggle ]] && systemctl is-enabled --quiet monochrome-backup.timer 2>/dev/null; then
        exec::run --quiet sudo systemctl disable --now monochrome-backup.timer >>"$EXEC_LOG_FILE" 2>&1
        log::info 'Automatic backup: OFF'
        return
    fi
    drive::ready
    if [[ ! -f $BACKUP_CONFIG/selection.json ]]; then
        backup::selection
        backup::save_selection
    fi
    proc::require age-keygen systemctl
    if [[ ! -f $BACKUP_CONFIG/identity.txt ]]; then
        exec::run age-keygen --output "$BACKUP_CONFIG/identity.txt" 2>>"$EXEC_LOG_FILE"
    fi
    fs::chmod 600 "$BACKUP_CONFIG/identity.txt"
    # Pass only paths and public metadata to the privileged installer.
    exec::run --quiet sudo env MONO_LIB_DIR="$MONO_LIB_DIR" MONO_HELPER_DIR="$MONO_HELPER_DIR" \
        bash "$MONO_HELPER_DIR/backup/schedule.sh" "$USER" "$HOME" "$BACKUP_CONFIG" "$BACKUP_STATE" >>"$EXEC_LOG_FILE" 2>&1
    log::info 'Automatic backup: ON · Monday and Thursday, 03:00 (Chisinau)'
    log::info "Recovery key: $BACKUP_CONFIG/identity.txt — keep a copy off this machine"
}
