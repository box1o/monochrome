#!/usr/bin/env bash
# shellcheck disable=SC2016

backup::worker() {
    if ! bash "$MONO_HELPER_DIR/server/server.sh" "$@" >>"$EXEC_LOG_FILE" 2>&1; then
        log::fatal "Operation failed. Details: $EXEC_LOG_FILE"
    fi
}

backup::create() {
    local output machine suffix
    backup::selection
    [[ $BACKUP_ACTION == scheduled ]] || backup::save_selection
    if ! args::has local-only; then drive::ready; fi
    output=$(args::get output)
    if [[ -z $output ]]; then
        machine=$(exec::query uname -n)
        machine=${machine//[^a-zA-Z0-9_-]/-}
        suffix=$(exec::query date -u +%Y%m%dT%H%M%SZ)
        output="$BACKUP_STATE/$machine-$suffix-$RANDOM.tar.gz.age"
    fi
    local -a options=(backup --root "$BACKUP_ROOT" --services "$BACKUP_SERVICES" --output "$output")
    [[ -z $BACKUP_FOLDERS ]] || options+=(--folders-file "$BACKUP_FOLDERS")
    local recipient
    recipient=$(args::get recipient)
    [[ -z $recipient ]] || options+=(--recipient "$recipient")
    log::info 'Creating encrypted backup…'
    backup::worker "${options[@]}"
    if ! args::has local-only; then drive::upload "$output"; fi
    log::info "Encrypted backup: $output"
}

backup::restore() {
    BACKUP_FILE=$(args::get file)
    if [[ -z $BACKUP_FILE ]]; then
        args::has local-only && log::fatal 'Local restore requires --file'
        drive::download
    fi
    fs::require_file 'encrypted backup' "$BACKUP_FILE"
    local target
    target=$(args::get target)
    if [[ -z $target ]]; then
        target=$(menu::input --prompt 'NEW directory for recovery data' --default "$HOME/monochrome-recovery" --required)
    fi
    [[ $target == /* && ! -e $target ]] || log::fatal 'Choose a new absolute restore directory'
    local identity
    identity=$(args::get identity)
    [[ -n $identity || ! -f $BACKUP_CONFIG/identity.txt ]] || identity="$BACKUP_CONFIG/identity.txt"
    if [[ -z $identity && $(exec::query head -n 2 "$BACKUP_FILE") != *'-> scrypt '* ]]; then
        local key
        local -a keys=()
        for key in "$BACKUP_CONFIG"/recovery/*.agekey; do [[ ! -f $key ]] || keys+=("$key"); done
        if ((${#keys[@]} == 1)); then
            identity=${keys[0]}
        elif ((${#keys[@]} > 1)); then
            identity=$(menu::select --prompt 'Recovery key' -- "${keys[@]}")
        else
            identity=$(menu::input --prompt 'Recovery key file' --required)
        fi
    fi
    backup::worker restore --services none --file "$BACKUP_FILE" --target "$target" --identity "$identity"
    log::info "Recovery data is in $target. Extra folders are under folders/; manifest.json maps them to original paths."
    local available selected
    local -a services=() choices=()
    available=$(exec::query jq -r '.services[]' "$target/manifest.json")
    while IFS= read -r selected; do
        case "$selected" in home) choices+=('Home Assistant') ;; vault) choices+=(Vaultwarden) ;; esac
    done <<<"$available"
    if ((${#choices[@]} == 0)); then return; fi
    menu::confirm --default-no 'Install and start recovered server apps? Home Assistant automations will become active.' || return 0
    selected=$(menu::multi 'Select recovered apps to install' "${choices[@]}")
    while IFS= read -r selected; do
        case "$selected" in 'Home Assistant') services+=(home) ;; Vaultwarden) services+=(vault) ;; esac
    done <<<"$selected"
    ((${#services[@]})) || return 0
    selected=$(
        IFS=','
        printf '%s' "${services[*]}"
    )
    backup::worker install --root "$target" --services "$selected"
    log::info 'Recovered apps installed. Review Tailscale access, vault URL and hardware mappings on this machine.'
}
