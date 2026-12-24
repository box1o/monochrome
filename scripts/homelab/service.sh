#!/usr/bin/env bash
# Streamed over authenticated SSH to one selected Cloud-Init guest.
set -euo pipefail
umask 077
wait_for_cloud_init() {
    local rc status
    command -v cloud-init >/dev/null || return 0
    if cloud-init status --wait; then return 0; else rc=$?; fi
    cloud-init status --long || true
    [[ $rc == 2 ]] || return "$rc"
    status=$(cloud-init status --format json) || [[ $? == 2 ]] || return 1
    python3 -c '
import json, sys
state = json.load(sys.stdin)
warnings = state.get("recoverable_errors", {})
ok = state.get("status") == "done" and state.get("errors") == [] and set(warnings) == {"DEPRECATED"}
sys.exit(0 if ok else 1)
' <<<"$status"
}

packages() {
    apt-get update -qq
    apt-get install -y --no-install-recommends "$@" </dev/null
}

vendor_install() {
    curl --fail --silent --show-error --location --proto '=https' "$1" -o "$work/install.sh"
    bash "$work/install.sh" </dev/null
}

install_docker() {
    if ! docker compose version >/dev/null 2>&1; then
        local -a packages_docker=(docker.io docker-cli docker-compose)
        if [[ $ID == ubuntu ]]; then packages_docker=(docker.io docker-compose-v2); fi
        packages "${packages_docker[@]}"
    fi
    systemctl enable --now docker
    docker compose version
}

join_tailnet() {
    if ! command -v tailscale >/dev/null; then
        packages curl ca-certificates
        vendor_install https://tailscale.com/install.sh
    fi
    systemctl enable --now tailscaled
    if tailscale ip -4 >/dev/null 2>&1 && tailscale status >/dev/null 2>&1; then
        echo 'Already enrolled. Keeping existing preferences.'
        return
    fi
    local -a options=(--accept-dns=false)
    if [[ $mode == Auth-key ]]; then
        printf '%s' "${auth:?}" >"$work/key"
        unset auth
        options+=("--auth-key=file:$work/key")
    fi
    tailscale up "${options[@]}" </dev/null
    tailscale ip -4
}

install_immich() {
    local url=https://github.com/immich-app/immich/releases/download/v4.0.1
    (($(awk '/MemTotal/ {print $2}' /proc/meminfo) >= 5600000)) ||
        {
            echo 'Allocate at least 6 GiB RAM.' >&2
            exit 1
        }
    if [[ ! -e compose.yaml ]]; then
        curl -fsSL "$url/docker-compose.yml" -o "$work/compose"
        echo "d96e7d9233b5117318b7b63576ad16ea85d92d9b633ffd0c70dad0fb132cd42f  $work/compose" | sha256sum -c -
        sed "s/'2283:2283'/'127.0.0.1:2283:2283'/" "$work/compose" >compose.yaml
        grep -q '127.0.0.1:2283:2283' compose.yaml
    fi
    if [[ ! -e .env ]]; then
        local password
        password=$(openssl rand -hex 32)
        cat >.env <<ENV
UPLOAD_LOCATION=./library
DB_DATA_LOCATION=./postgres
TZ=Europe/Chisinau
IMMICH_VERSION=v4.0.1
DB_PASSWORD=$password
DB_USERNAME=postgres
DB_DATABASE_NAME=immich
ENV
    fi
    docker compose config --quiet
    docker compose up -d --wait --wait-timeout 240
}

install_guard() {
    if systemctl is-active --quiet mono-guard.service && nft list table inet mono >/dev/null 2>&1; then return; fi
    packages nftables
    # Filter traffic before Docker translates published ports. Only touch this VM.
    local nic
    nic=$(ip -4 route show default | awk 'NR==1 {print $5}')
    [[ $nic =~ ^[a-zA-Z0-9_-]+$ ]]
    cat >/etc/systemd/system/mono-guard.service <<UNIT
[Unit]
Before=docker.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/mono-guard.nft
[Install]
WantedBy=multi-user.target
UNIT
    cat >/etc/mono-guard.nft <<NFT
table inet mono
flush table inet mono
table inet mono {
    chain ingress {
        type filter hook prerouting priority -150; policy accept;
        iifname "$nic" ct state established,related accept
        iifname "$nic" tcp dport 22 accept
        iifname "$nic" udp dport { 68, 546, 41641 } accept
        iifname "$nic" meta l4proto { tcp, udp } drop
    }
}
NFT
    nft -c -f /etc/mono-guard.nft
    install -d /etc/systemd/system/docker.service.d
    printf '[Unit]\nRequires=mono-guard.service\nAfter=mono-guard.service\n' >/etc/systemd/system/docker.service.d/mono-guard.conf
    systemctl daemon-reload
    systemctl enable mono-guard
    systemctl restart mono-guard
}

install_coolify() {
    if [[ -d /data/coolify ]]; then
        docker inspect -f '{{.State.Running}}' coolify | grep -qx true
        return
    fi
    vendor_install https://cdn.coollabs.io/coolify/install.sh
    docker inspect -f '{{.State.Running}}' coolify | grep -qx true
}

container() {
    local image=$1
    shift
    if docker container inspect "$name" >/dev/null 2>&1; then
        [[ $(docker inspect -f '{{index .Config.Labels "mono.app"}}' "$name") == "$app" ]] || exit 1
        docker start "$name"
        return
    fi
    local -a opts=(--name "$name" --label "mono.app=$app" --restart unless-stopped)
    case $app in
        Jellyfin | Sonarr | Radarr | Prowlarr | Seerr)
            docker network inspect mono-media >/dev/null 2>&1 || docker network create mono-media
            opts+=(--network mono-media)
            ;;
    esac
    if ((port)); then opts+=(-p "127.0.0.1:$port:$internal"); fi
    docker run -d "${opts[@]}" "$@" "$image" "${arguments[@]}"
}

install_garage() {
    if [[ ! -e garage.toml ]]; then
        local rpc
        rpc=$(openssl rand -hex 32)
        cat >garage.toml <<TOML
metadata_dir = "/var/lib/garage/meta"
data_dir = "/var/lib/garage/data"
db_engine = "sqlite"
replication_factor = 1
rpc_bind_addr = "[::]:3901"
rpc_public_addr = "127.0.0.1:3901"
rpc_secret = "$rpc"

[s3_api]
s3_region = "garage"
api_bind_addr = "[::]:3900"
TOML
    fi
    if [[ ! -e bucket.env ]]; then
        local access secret
        access=$(openssl rand -hex 16)
        secret=$(openssl rand -hex 32)
        printf 'GARAGE_DEFAULT_BUCKET=default-bucket\nGARAGE_DEFAULT_ACCESS_KEY=GK%s\nGARAGE_DEFAULT_SECRET_KEY=%s\n' "$access" "$secret" >bucket.env
    fi
    arguments=(server --single-node --default-bucket)
    container dxflrs/garage:v2.6.0 --entrypoint /garage --env-file bucket.env \
        -v "$PWD/garage.toml:/etc/garage.toml:ro" -v mono-garage:/var/lib/garage
    echo "S3 path-style · region garage · guest credentials: $PWD/bucket.env"
}
install_app() {
    local internal=$port
    local -a arguments=()
    case "$app" in
        Gitea)
            internal=3000
            container docker.gitea.com/gitea:latest -v mono-gitea:/data \
                -e GITEA__server__DISABLE_SSH=true -e GITEA__service__DISABLE_REGISTRATION=true
            ;;
        FreshRSS)
            internal=80
            container freshrss/freshrss:latest -e 'CRON_MIN=13,43' \
                -v mono-freshrss:/var/www/FreshRSS/data -v mono-freshrss-extensions:/var/www/FreshRSS/extensions
            ;;
        Linkding) container ghcr.io/sissbruecker/linkding:latest -v mono-linkding:/etc/linkding/data ;;
        Excalidraw)
            internal=80
            container excalidraw/excalidraw:latest
            ;;
        ITTools)
            internal=80
            container ghcr.io/corentinth/it-tools:latest
            ;;
        CyberChef)
            internal=8080
            container ghcr.io/gchq/cyberchef:latest
            ;;
        Garage) install_garage ;;
        Immich) install_immich ;;
        Jellyfin)
            install -d /srv/media
            container jellyfin/jellyfin:latest -v mono-jelly-config:/config -v mono-jelly-cache:/cache -v /srv/media:/media:ro
            ;;
        Seerr)
            install -d -o 1000 -g 1000 config
            container ghcr.io/seerr-team/seerr:latest --init -v "$PWD/config:/app/config"
            ;;
        Sonarr | Radarr | Prowlarr)
            install -d -o mono -g mono /srv/media
            container "lscr.io/linuxserver/${app,,}:latest" -e "PUID=$(id -u mono)" -e "PGID=$(id -g mono)" -v "$name:/config" -v /srv/media:/media
            ;;
        HomeAssistant)
            mkdir -p config
            if [[ $mode == Tailscale && ! -e config/configuration.yaml ]]; then
                local gateway
                gateway=$(docker network inspect bridge -f '{{(index .IPAM.Config 0).Gateway}}')
                printf 'default_config:\nhttp:\n  use_x_forwarded_for: true\n  trusted_proxies:\n    - %s\n' "$gateway" >config/configuration.yaml
            fi
            container ghcr.io/home-assistant/home-assistant:stable -v "$PWD/config:/config" -e TZ=Europe/Chisinau
            ;;
        Homepage) container ghcr.io/gethomepage/homepage:latest -v mono-home:/app/config -e "HOMEPAGE_ALLOWED_HOSTS=localhost:3000,127.0.0.1:3000,${tail_name:-localhost}:$https" ;;
        UptimeKuma) container louislam/uptime-kuma:2 -v mono-uptime:/app/data ;;
        Pi-hole)
            internal=80
            local ip
            ip=$(tailscale ip -4)
            [[ $ip == 100.* ]]
            if [[ ! -e password ]]; then openssl rand -hex 20 >password; fi
            printf 'FTLCONF_webserver_api_password=%s\nFTLCONF_dns_listeningMode=ALL\n' "$(cat password)" >dns.env
            container pihole/pihole:latest --env-file dns.env -p "$ip:53:53/tcp" -p "$ip:53:53/udp" -v mono-pihole:/etc/pihole
            ;;
        Mosquitto)
            if [[ ! -e password ]]; then openssl rand -hex 24 >password; fi
            if [[ ! -e users ]]; then
                printf 'mono:%s\n' "$(cat password)" >users
                docker run --rm -v "$PWD:/broker" --entrypoint mosquitto_passwd eclipse-mosquitto:2 -U /broker/users
                chown 1883:1883 users
            fi
            printf 'listener 1883\nallow_anonymous false\npassword_file /mosquitto/users\n' >broker.conf
            chmod 644 broker.conf
            container eclipse-mosquitto:2 -p 127.0.0.1:1883:1883 -v "$PWD/users:/mosquitto/users:ro" -v "$PWD/broker.conf:/mosquitto/config/mosquitto.conf:ro"
            ;;
        PostgreSQL | Redis)
            if [[ ! -e password ]]; then openssl rand -hex 24 >password; fi
            if [[ $app == PostgreSQL ]]; then
                printf 'POSTGRES_PASSWORD=%s\n' "$(cat password)" >db.env
                container postgres:17 --env-file db.env -p 127.0.0.1:5432:5432 -v mono-postgres:/var/lib/postgresql/data
            else
                printf 'requirepass %s\n' "$(cat password)" >redis.conf
                docker run --rm -v "$PWD/redis.conf:/tmp/redis.conf" --entrypoint chown redis:7 redis:redis /tmp/redis.conf
                arguments=(redis-server /redis.conf)
                container redis:7 -p 127.0.0.1:6379:6379 -v mono-redis:/data -v "$PWD/redis.conf:/redis.conf:ro"
            fi
            ;;
        *) exit 2 ;;
    esac
}

wait_for_http() {
    local port=$1 status attempt
    for ((attempt = 1; attempt <= 26; attempt++)); do
        if status=$(curl --silent --max-time 10 --output /dev/null --write-out '%{http_code}' "http://127.0.0.1:$port/"); then
            # Private endpoints such as Garage can reject anonymous requests.
            case "$status" in
                2?? | 3?? | 401 | 403) return 0 ;;
            esac
        fi
        if ((attempt < 26)); then sleep 2; fi
    done
    printf 'Service on port %s did not become ready (HTTP %s).\n' "$port" "$status" >&2
    return 1
}

main() {
    case "$app" in
        Base)
            packages qemu-guest-agent curl ca-certificates python3
            systemctl enable --now qemu-guest-agent
            exit
            ;;
        Docker)
            install_guard
            install_docker
            exit
            ;;
        DeveloperTools)
            packages git build-essential tmux zsh ripgrep jq
            install_guard
            install_docker
            exit
            ;;
        Tailscale)
            join_tailnet
            exit
            ;;
    esac
    packages openssl curl ca-certificates python3
    if [[ $mode == Tailscale ]]; then
        tailscale status >/dev/null
        tail_name=$(tailscale status --json | python3 -c 'import sys,json;print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
    fi
    name=mono-${app,,}
    install -d -m 700 "/srv/monochrome/$name"
    cd "/srv/monochrome/$name"
    install_guard
    if [[ $app == Coolify ]]; then
        install_coolify
    else
        install_docker
        install_app
    fi
    if [[ -e password ]]; then echo "Guest credential file: $PWD/password"; fi
    if ((port)); then
        wait_for_http "$port" || return 1
        if [[ $mode == Tailscale ]]; then
            tailscale serve --bg --https="$https" "http://127.0.0.1:$port"
        else
            echo "Guest loopback: http://127.0.0.1:$port/"
        fi
    fi
}
if [[ ${BASH_SOURCE[0]:-} == "$0" || -z ${BASH_SOURCE[0]:-} ]]; then
    app=$1 mode=$2 port=$3 https=$4
    export DEBIAN_FRONTEND=noninteractive
    source /etc/os-release
    [[ $EUID == 0 && ! -d /etc/pve && ($ID == debian || $ID == ubuntu) ]] ||
        {
            echo 'Expected Debian or Ubuntu guest.' >&2
            exit 1
        }
    exec 9>/run/mono-install.lock
    flock -n 9 || exit 1
    wait_for_cloud_init
    work=$(mktemp -d)
    trap 'rm -r -- "$work"' EXIT

    main </dev/null
fi
