#!/usr/bin/env bash
# shellcheck disable=SC2016

backup::saved_folders() {
    if [[ -f $BACKUP_CONFIG/folders.json ]]; then
        exec::query jq -ce 'if type == "array" and all(.[]; type == "string" and startswith("/") and (contains("\n") | not)) then unique else error("Invalid folder list") end' "$BACKUP_CONFIG/folders.json"
    else
        printf '[]\n'
    fi
}

backup::add_folder() {
    local folder folders
    folder=$(menu::input --prompt 'Absolute folder path to back up' --required)
    folder=$(path::absolute "$folder")
    [[ $folder != / && $folder != *$'\n'* ]] || log::fatal 'Choose a regular folder, not the filesystem root'
    fs::require_dir folder "$folder"
    folders=$(backup::saved_folders)
    exec::query jq --arg path "$folder" '. + [$path] | unique' <<<"$folders" |
        fs::atomic_write "$BACKUP_CONFIG/folders.json"
    log::info 'Folder saved in your private local configuration'
}

backup::selection() {
    BACKUP_SERVICES=$(args::get services)
    BACKUP_FOLDERS=$(args::get folders-file)
    [[ -z $BACKUP_SERVICES ]] || return 0
    local folder chosen label saved
    saved=$(backup::saved_folders)
    local -a choices=('All available items') services=() folders=()
    [[ ! -f $BACKUP_ROOT/tailhome/compose.yaml ]] || choices+=('Home Assistant')
    [[ ! -f $BACKUP_ROOT/vaultwarden/compose.yaml ]] || choices+=('Vaultwarden')
    while IFS= read -r folder; do
        [[ -z $folder ]] || choices+=("Folder: $folder")
    done < <(exec::query jq -r '.[]' <<<"$saved")
    if ((${#choices[@]} == 1)); then
        backup::add_folder
        backup::selection
        return
    fi
    choices+=('Add another folder')
    if args::has all; then
        chosen='All available items'
    else
        chosen=$(menu::multi 'Space: select items · Enter: selected items or all' "${choices[@]}") || return
        chosen=${chosen:-All available items}
    fi
    if [[ $'\n'$chosen$'\n' == *$'\nAdd another folder\n'* ]]; then
        backup::add_folder
        backup::selection
        return
    fi
    if [[ $'\n'$chosen$'\n' == *$'\nAll available items\n'* ]]; then
        printf -v chosen '%s\n' "${choices[@]:1:${#choices[@]}-2}"
    fi
    while IFS= read -r label; do
        case "$label" in
            'Home Assistant') services+=(home) ;;
            Vaultwarden) services+=(vault) ;;
            'Folder: '*) folders+=("${label#Folder: }") ;;
        esac
    done <<<"$chosen"
    ((${#services[@]} + ${#folders[@]})) || log::fatal 'No apps or folders selected'
    BACKUP_SERVICES=$(
        IFS=','
        printf '%s' "${services[*]:-none}"
    )
    BACKUP_FOLDERS="$BACKUP_TEMP/folders.json"
    printf '%s\n' "${folders[@]}" | exec::query jq -Rn '[inputs | select(length > 0)]' | fs::write "$BACKUP_FOLDERS"
}
