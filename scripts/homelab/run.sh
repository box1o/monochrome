#!/usr/bin/env bash
set -euo pipefail
umask 077

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$here/../.init.sh"
# shellcheck source=scripts/homelab/guests.sh
source "$here/guests.sh"
# shellcheck source=scripts/homelab/apps.sh
source "$here/apps.sh"
# shellcheck source=scripts/homelab/domains.sh
source "$here/domains.sh"
# shellcheck source=scripts/homelab/profile.sh
source "$here/profile.sh"

choose() {
    local prompt=$1 answer index=0
    shift
    if [[ ${MONO_PLAIN:-0} != 1 ]] && command -v gum >/dev/null; then
        menu::select --prompt "$prompt" -- "$@"
    else
        printf '\n%s\n\n' "$prompt" >&2
        local choice
        for choice in "$@"; do
            printf '  %d  %s\n' "$((++index))" "$choice" >&2
        done
        printf '\n' >&2
        while read -r -p 'Choose a number: ' answer; do
            if number "$answer" 1 "$#"; then
                printf '%s\n' "${!answer}"
                return
            fi
        done
        return 1
    fi
}

ask() {
    local prompt=$1 validator=$2 value
    shift 2

    while true; do
        if [[ ${MONO_PLAIN:-0} != 1 ]] && command -v gum >/dev/null; then
            value=$(menu::input --prompt "$prompt" --required) || return 1
        else
            read -r -p "$prompt: " value || return 1
        fi
        if [[ -n $value ]] && "$validator" "$value" "$@"; then
            printf '%s\n' "$value"
            return 0
        fi
        echo "Required field. Enter a valid value for $prompt." >&2
    done
    return 1
}

confirm() {
    local answer
    read -r -p "Type $1 to continue, or Enter to cancel: " answer || exit 1
    [[ $answer == "$1" ]]
}

is_pve() {
    [[ -d /etc/pve/qemu-server && -f /etc/pve/.members ]] &&
        command -v qm >/dev/null && command -v pvesh >/dev/null
}

offer_ui() {
    [[ ${MONO_PLAIN:-0} != 1 ]] || return 0
    if command -v gum >/dev/null; then return 0; fi
    echo 'Gum adds arrow-key menus and input forms. Install Gum 2.0.2 from the official GitHub release?'
    confirm GUM || return 0
    if ! install_ui; then
        log::warn 'Gum installation failed. Continuing with numbered menus.'
    fi
}

install_ui() (
    [[ $(dpkg --print-architecture) == amd64 ]] || return 1
    local dir
    dir=$(mktemp -d) || return 1
    trap 'rm -rf -- "$dir"' EXIT
    cd "$dir" || return 1
    curl -fsSL --proto '=https' --proto-redir '=https' \
        https://github.com/charmbracelet/gum/releases/download/v2.0.2/gum_2.0.2_amd64.deb -o gum.deb || return 1
    echo '9aad8600d9d280d91544439f35db4c9583cc0201bb718ac6afcc0f4989ea945b  gum.deb' | sha256sum -c - || return 1
    dpkg -i gum.deb
)

dashboard() {
    local operation=$1 action title
    local -a options

    plan=() storage=

    while true; do
        if [[ $operation == live ]]; then
            title='Monochrome · Proxmox'
            options=('Add VM' 'List VMs' Post-install)
        else
            title='Offline · no host changes'
            options=('Add VM' 'Browse services')
        fi

        if ((${#plan[@]})); then
            options+=('Review plan' 'Undo last VM')
            if [[ $operation == live ]]; then options+=('Change storage' 'Create VMs'); fi
        fi

        if ((${#plan[@]} == 0)); then
            if [[ -r $default_profile && $default_profile != "$preset" ]]; then
                options=('Portable preset' "${options[@]}")
            fi
            options=('Default config' "${options[@]}")
        fi

        action=$(choose "$title · ${#plan[@]} planned" "${options[@]}" Exit)
        case $action in
            'Portable preset') load_default "$preset" ;;
            'Default config') load_default ;;
            'Add VM')
                if [[ $operation == live && -z $storage ]]; then
                    select_storage
                    [[ -n $storage ]] || continue
                fi
                add_guest
                ;;
            'List VMs') list_guests ;;
            'Review plan')
                validate_plan
                show_plan
                ;;
            'Undo last VM')
                local last=${plan[-1]%% *}
                unset "guest_mac[$last]" "guest_ip[$last]" "guest_services[$last]" 'plan[-1]'
                if ((${#plan[@]} == 0)); then storage=; fi
                ;;
            'Change storage') select_storage ;;
            'Create VMs')
                validate_plan
                show_plan
                create_guests
                ;;
            Post-install) configure_guest ;;
            'Browse services') service_menu preview 'a guest' 'Preview' ;;
            Exit) return 0 ;;
        esac
    done
}

case "${1:-menu}" in
    --help | -h)
        echo 'Usage: monochrome homelab [--defaults | --preview | --plan | --dry-run | --help]'
        exit
        ;;
    --defaults)
        load_default "$preset"
        exit
        ;;
    --preview)
        describe_plan
        exit
        ;;
    --dry-run | --plan | menu) ;;
    *) log::fatal 'Unknown action. See --help.' ;;
esac

if [[ ${SHELL_LIB_DRY_RUN:-false} == true ]]; then
    describe_plan
    exit 0
fi

exec </dev/tty
if [[ ${1:-menu} != menu ]] || ! is_pve; then
    dashboard preview
    exit
fi

[[ $EUID == 0 ]] || log::fatal 'Run from the Proxmox node root shell.'
state=/root/.config/monochrome/homelab
offer_ui
if ! command -v jq >/dev/null; then
    log::warn 'Proxmox inventory checks need jq. This installs jq on the node.'
    confirm JQ || exit 0
    apt-get install -y --no-install-recommends jq
fi

dashboard live
