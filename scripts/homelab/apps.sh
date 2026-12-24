#!/usr/bin/env bash
# Port on guest loopback, then the optional tailnet HTTPS port.
declare -A ports=(
    [Gitea]='3100 8455' [FreshRSS]='8180 8456' [Linkding]='9090 8457'
    [Excalidraw]='8181 8458' [ITTools]='8182 8459' [CyberChef]='8183 8460'
    [Immich]='2283 8443' [Jellyfin]='8096 8444' [Seerr]='5055 8445'
    [HomeAssistant]='8123 8446' [Homepage]='3000 8447' [UptimeKuma]='3001 8448'
    [Sonarr]='8989 8449' [Radarr]='7878 8450' [Prowlarr]='9696 8451'
    [Garage]="3900 8454" [Coolify]='8000 8452' ['Pi-hole']='8081 8453'
)

pick_app() {
    local category app
    while true; do
        category=$(choose 'Configure' System Core Media Automation Development Productivity Utilities Back) || return 1
        case "$category" in
            System) app=$(choose 'Guest setup' Base Docker Tailscale DeveloperTools Back) ;;
            Core) app=$(choose 'Core' Pi-hole Domains Homepage UptimeKuma Back) ;;
            Media)
                app=$(choose 'Media' Immich Jellyfin 'Media tools' Back)
                if [[ $app == 'Media tools' ]]; then
                    app=$(choose 'Media tools' Seerr Sonarr Radarr Prowlarr Back)
                fi
                ;;
            Automation) app=$(choose 'Automation' HomeAssistant Mosquitto Back) ;;
            Development) app=$(choose 'Development' Coolify Gitea PostgreSQL Redis Garage Back) ;;
            Productivity) app=$(choose 'Productivity' FreshRSS Linkding Excalidraw Back) ;;
            Utilities) app=$(choose 'Utilities' ITTools CyberChef Back) ;;
            Back)
                echo Back
                return
                ;;
        esac
        if [[ $app != Back ]]; then
            echo "$app"
            return
        fi
    done
}

private_ipv4() {
    local octet
    local -a parts
    [[ $1 =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.) && $1 =~ ^[0-9]+(\.[0-9]+){3}$ ]] || return 1
    IFS=. read -ra parts <<<"$1"
    for octet in "${parts[@]}"; do
        [[ $octet == 0 ]] || number "$octet" 1 255 || return 1
    done
}

configure_guest() {
    local target id name ip key config mac
    local -a machines remote

    proc::require jq ssh
    mapfile -t machines < <(qm list | awk '$3=="running" {print $1 " " $2}')
    ((${#machines[@]})) || {
        log::warn 'No running VMs.'
        return 0
    }

    target=$(choose 'Post-install · select a running VM' "${machines[@]}" Back)
    [[ $target != Back ]] || return 0
    read -r id name <<<"$target"
    number "$id" 100 99999999 && [[ $name =~ ^[a-z][a-z0-9-]*$ ]] || log::fatal 'Invalid guest.'
    config=$(qm config "$id")
    [[ $config =~ net0:\ [^=]+=([0-9a-fA-F:]{17}) ]] || log::fatal 'Missing net0 MAC.'
    mac=${BASH_REMATCH[1]}
    key=${state:?}/admin
    [[ -f $key ]] || log::fatal "Missing $key. Use a VM provisioned by this wizard."
    local entry suggestions
    entry=$(profile_for_guest "$id" "$name" "$mac")
    read -r ip suggestions <<<"$entry"
    if [[ -z $ip || $ip == - ]]; then
        ip=$(ask 'Guest private IPv4 (check DHCP leases)' private_ipv4)
    else
        private_ipv4 "$ip" || log::fatal 'Invalid profile address.'
    fi
    if [[ -n $suggestions ]]; then log::info "$name · $ip · Suggested order: $suggestions"; fi

    remote=(ssh -o StrictHostKeyChecking=ask -o UserKnownHostsFile="$state/known_hosts"
        -o IdentitiesOnly=yes -o ForwardAgent=no -o PasswordAuthentication=no
        -o KbdInteractiveAuthentication=no -o ConnectTimeout=10 -i "$key")

    if [[ $config =~ smbios1:.*uuid=([a-fA-F0-9-]{36}) ]]; then
        remote+=(-o "HostKeyAlias=mono-$id-${BASH_REMATCH[1]}")
    fi

    remote+=("mono@$ip")
    log::info 'Verify the first SSH fingerprint against the VM console before accepting.'
    local identity
    identity=$("${remote[@]}" 'hostname -s; cat /sys/class/net/*/address')
    if ! [[ ${identity%%$'\n'*} == "$name" ]] || ! grep -Fxiq "$mac" <<<"$identity"; then
        log::fatal 'Guest hostname or MAC does not match the selected VM.'
    fi
    service_menu live "$name" "$target · $ip"
}

show_service_summary() {
    local context=$1 app=$2 mode=$3 port=$4 https=$5

    printf '\n'
    log::info "$context · $app · $mode"
    printf '\n'

    if ((port)); then
        echo "Guest loopback · http://127.0.0.1:$port"
        if [[ $mode == Tailscale ]]; then echo "Tailscale Serve · HTTPS port $https"; fi
    fi

    case "$app" in
        Gitea) log::info 'Git hosting over HTTP(S). Finish the first-run wizard and create the administrator.' ;;
        FreshRSS) log::info 'Feed reader. Complete setup in the browser with SQLite.' ;;
        Linkding) log::info 'Bookmarks. On the guest run sudo docker exec -it mono-linkding python manage.py createsuperuser' ;;
        Excalidraw) log::info 'Whiteboard. Save drawings in the browser or export them.' ;;
        ITTools) log::info 'Browser-based developer utilities.' ;;
        CyberChef) log::info 'Browser-based data conversion and analysis.' ;;
        Immich) log::info 'Requires at least 6 GiB RAM. Keep an independent photo backup.' ;;
        Coolify) log::warn 'Use a fresh dedicated VM for the official Coolify stack.' ;;
        HomeAssistant) log::info 'Home Assistant Container, without OS add-ons or host discovery.' ;;
        Pi-hole) log::info 'DNS listens on the tailnet IPv4 address only. No client DNS changes.' ;;
        DeveloperTools) log::info 'Install Git, build tools, tmux, zsh and Docker Compose. Desktop setup stays manual.' ;;
        Tailscale) log::info 'No route advertisement, DNS changes or SSH integration.' ;;
    esac

    printf '\n'
    case "$app" in
        Base | Tailscale) ;;
        *) log::warn 'Dedicated guests only. The guest firewall blocks new LAN TCP/UDP except SSH, DHCP and Tailscale on its primary NIC.' ;;
    esac
}

service_menu() {
    local operation=$1 name=$2 context=$3 app mode port https
    while true; do
        app=$(pick_app)
        [[ $app != Back ]] || break
        if [[ $app == Domains ]]; then
            domain_menu "$operation"
            continue
        fi

        mode=none
        if [[ $app == Tailscale ]]; then
            mode=$(choose 'Tailscale authentication' Browser 'Auth-key' Back)
            [[ $mode != Back ]] || continue
        fi

        port=0 https=0
        if [[ -v ports[$app] ]]; then
            read -r port https <<<"${ports[$app]}"
            mode=$(choose "Access to $app on $name" Loopback Tailscale Back)
            [[ $mode != Back ]] || continue
        fi

        show_service_summary "$context" "$app" "$mode" "$port" "$https"

        if [[ $operation == preview ]]; then continue; fi
        [[ $operation == live ]] || return 1
        confirm INSTALL || continue

        if [[ $mode == Auth-key ]]; then
            local secret
            read -rs -p 'One-use, short-lived Tailscale auth key: ' secret || exit 1
            printf '\n'
            [[ $secret =~ ^tskey-auth-[a-zA-Z0-9_-]+$ ]] || log::fatal 'Invalid auth key format.'
            {
                printf 'auth=%q\n' "$secret"
                cat "${here:?}/service.sh"
            } |
                "${remote[@]}" sudo -n bash -s -- "$app" "$mode" "$port" "$https"
            unset secret
        else
            "${remote[@]}" sudo -n bash -s -- "$app" "$mode" "$port" "$https" <"${here:?}/service.sh"
        fi
    done
}
