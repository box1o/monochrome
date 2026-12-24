#!/usr/bin/env bash
# shellcheck disable=SC2016 # jq expressions.

server::temporary() {
    SERVER_TEMP=$(exec::capture mktemp -d /var/tmp/monochrome-server.XXXXXXXX)
}

server::validate_mounts() {
    local service=$1 directory source type mounts
    mounts=$(exec::query docker compose --project-directory "$(server::directory "$service")" config --format json |
        exec::query jq -r '.services[].volumes[]? | [.type, .source] | @tsv')
    directory=$(server::directory "$service")
    while IFS=$'\t' read -r type source; do
        [[ -n $type ]] || continue
        [[ $type == bind ]] || log::fatal "Unsupported non-bind volume in $service; back it up separately"
        [[ $source != /run/dbus ]] || continue
        source=$(path::absolute "$source")
        [[ $source == "$directory/"* ]] || log::fatal "A $service bind mount is outside its service directory; backup refused"
    done <<<"$mounts"
}

server::verify() {
    proc::require age jq
    local file item contents
    file=$(args::get file)
    fs::require_file 'encrypted backup (--file)' "$file"
    server::temporary
    local identity header
    local -a options=()
    identity=$(args::get identity)
    header=$(exec::query head -n 2 "$file")
    if [[ -n $identity && $header != *'-> scrypt '* ]]; then options=(--identity "$identity"); fi
    exec::run age --decrypt "${options[@]}" --output "$SERVER_TEMP/services.tar.gz" "$file"
    contents=$(exec::query tar -tzf "$SERVER_TEMP/services.tar.gz")
    while IFS= read -r item; do
        [[ $item != /* && $item != ../* && $item != */../* && $item != */.. ]] || log::fatal 'Unsafe backup path'
        case "$item" in manifest.json | tailhome/ | tailhome/* | vaultwarden/ | vaultwarden/* | folders/ | folders/*) ;; *) log::fatal 'Unexpected backup contents' ;; esac
    done <<<"$contents"
    fs::mkdir "$SERVER_TEMP/restored"
    exec::run tar -xzf "$SERVER_TEMP/services.tar.gz" -C "$SERVER_TEMP/restored" --numeric-owner
    exec::query jq -e '(.format == 1 or .format == 2) and (.services | type == "array") and all(.services[]; . == "home" or . == "vault") and all(.folders[]?; (.id | test("^f[0-9]+$")) and (.source | startswith("/")))' "$SERVER_TEMP/restored/manifest.json" >/dev/null
    log::info 'Backup decrypted and archive validated successfully'
}
