#!/usr/bin/env bash

# The remote name is non-secret. Credentials belong only to this private file.
drive::run() {
    local -a command=(rclone --config "$BACKUP_CONFIG/rclone.conf")
    if ((EUID == 0)) && [[ -n ${SUDO_UID:-} && ${SUDO_UID} != 0 ]]; then
        command=(runuser --user "$USER" -- "${command[@]}")
    fi
    exec::run --quiet -- "${command[@]}" "$@" 2>>"$EXEC_LOG_FILE"
}

drive::name() {
    local name
    name=$(args::get drive)
    [[ $name =~ ^[a-zA-Z0-9_-]+$ ]] || log::fatal 'Invalid Drive remote name'
    printf '%s:monochrome-backups\n' "$name"
}

drive::login() {
    proc::require rclone
    local name
    name=$(args::get drive)
    drive::name >/dev/null
    log::info 'Sign into Google in your browser. On SSH, keep the forwarded OAuth connection open.'
    # --no-output prevents rclone from printing the resulting OAuth token/config.
    exec::run --quiet rclone --config "$BACKUP_CONFIG/rclone.conf" config create "$name" drive \
        scope drive.file config_is_local true config_auth_no_browser true --no-output
    fs::chmod 600 "$BACKUP_CONFIG/rclone.conf"
    drive::run mkdir "$(drive::name)"
    log::info 'Google Drive connected; encrypted files will go into monochrome-backups'
}

drive::ready() {
    proc::require rclone
    local name remotes
    name=$(args::get drive)
    remotes=$(drive::run listremotes)
    if [[ $'\n'$remotes$'\n' != *$'\n'"$name:"$'\n'* ]]; then
        [[ $BACKUP_ACTION != scheduled ]] || log::fatal 'Google Drive needs sign-in; open monochrome backup interactively'
        drive::login
    fi
    fs::chmod 600 "$BACKUP_CONFIG/rclone.conf"
    # An expired/revoked login is handled by rclone; never silently replace credentials.
    drive::run mkdir "$(drive::name)"
}

drive::list() {
    drive::run lsjson "$(drive::name)" --files-only |
        exec::query jq '[.[] | select(.Name | test("^[a-zA-Z0-9_.-]+\\.tar\\.gz\\.age$"))] | sort_by(.ModTime) | reverse'
}

drive::upload() {
    local file
    file=$(path::absolute "$1")
    fs::require_file 'encrypted backup (--file)' "$file"
    [[ $file == *.tar.gz.age ]] || log::fatal 'Only encrypted backup files can be uploaded'
    [[ $(exec::query head -c 21 "$file") == age-encryption.org/v1* ]] || log::fatal 'File is not an age encrypted backup'
    drive::ready
    local name=${file##*/}
    [[ $name =~ ^[a-zA-Z0-9_.-]+$ ]] || log::fatal 'Use a simple filename containing letters, digits, dots or dashes'
    drive::run copyto --immutable --checksum "$file" "$(drive::name)/$name"
    drive::run check "${file%/*}" "$(drive::name)" --include "$name" --one-way --max-depth 1
    log::info "Upload verified: monochrome-backups/$name. Local encrypted copy retained."
}

drive::download() {
    drive::ready
    local listing name choice
    listing=$(drive::list)
    [[ $(exec::query jq length <<<"$listing") != 0 ]] || log::fatal 'No encrypted backups found in monochrome-backups'
    name=$(exec::query jq -r '.[0].Name' <<<"$listing")
    choice=$(menu::select --prompt "Latest backup: $name" -- 'Use latest backup' 'Choose another backup' Cancel)
    case "$choice" in
        'Use latest backup') ;;
        'Choose another backup')
            local -a names=()
            mapfile -t names < <(exec::query jq -r '.[].Name' <<<"$listing")
            name=$(menu::select --prompt 'Choose a backup' -- "${names[@]}")
            ;;
        *) return 1 ;;
    esac
    BACKUP_FILE="$BACKUP_STATE/$name"
    if [[ -e $BACKUP_FILE ]]; then
        fs::require_file 'local encrypted backup' "$BACKUP_FILE"
        drive::run check "$BACKUP_STATE" "$(drive::name)" --include "$name" --one-way --max-depth 1
        return
    fi
    local partial="$BACKUP_TEMP/$name"
    drive::run copyto "$(drive::name)/$name" "$partial"
    drive::run check "$BACKUP_TEMP" "$(drive::name)" --download --one-way --max-depth 1 --include "$name"
    # copyto verifies the transferred file; decryption later authenticates all content.
    exec::run ln -T -- "$partial" "$BACKUP_FILE"
    fs::remove_file "$partial"
}
