#!/usr/bin/env bash
# Loaded on the node and streamed to Core. Never put credentials in SSH arguments.
dns_label() {
    [[ $1 =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]
}

dns_zone() {
    local label
    local -a labels
    [[ ${#1} -le 189 && $1 =~ \.[a-z]{2,63}$ ]] || return 1
    IFS=. read -ra labels <<<"$1"
    for label in "${labels[@]}"; do dns_label "$label" || return 1; done
}

tail_host() {
    dns_zone "$1" && [[ $1 =~ ^[a-z0-9-]+\.[a-z0-9-]+\.ts\.net$ ]]
}

contact_email() {
    [[ $1 =~ ^[a-zA-Z0-9_.+-]+@(.+)$ ]] && dns_zone "${BASH_REMATCH[1]}"
}

# remote is the verified SSH command built by configure_guest.
# shellcheck disable=SC2154
domain_menu() {
    local action zone email token label location host port
    action=$(choose 'Private domains · Core' 'Set up HTTPS' 'Add a route' 'Show routes' Back)
    if [[ $1 == preview ]]; then
        case $action in
            'Set up HTTPS') echo 'Requires enrolled Core, Pi-hole, Cloudflare DNS token, zone and email. Enables wildcard renewal.' ;;
            'Add a route') echo 'Choose a subdomain and local HTTP or peer HTTPS port. Add the split DNS rule in Tailscale.' ;;
            'Show routes') echo 'Live mode lists Core DNS and configured hostnames.' ;;
        esac
        return 0
    fi
    [[ $1 == live ]] || return 1
    case $action in
        Back) return 0 ;;
        'Set up HTTPS')
            zone=$(ask 'Cloudflare zone' dns_zone)
            email=$(ask 'ACME account email' contact_email)
            printf '\n'
            log::info "Request *.$zone via DNS-01. Stores a zone token on Core and enables renewal."
            log::info 'Review https://letsencrypt.org/repository/ before accepting the subscriber agreement.'
            printf '\n'
            confirm ACCEPT || return 0
            read -rs -p 'Cloudflare DNS token: ' token || return 1
            echo
            [[ $token =~ ^[a-zA-Z0-9_-]{20,256}$ ]] || log::fatal 'Invalid token format.'
            run_domain setup "$zone" "$email"
            unset token
            ;;
        'Add a route')
            zone=$("${remote[@]}" sudo -n cat /srv/monochrome/domains/zone)
            dns_zone "$zone" || log::fatal 'Run HTTPS setup on Core first.'
            label=$(ask 'Subdomain label' dns_label)
            location=$(choose 'Backend' 'Core loopback HTTP' 'Tailscale Serve HTTPS' Back)
            case $location in
                Back) return 0 ;;
                'Core loopback HTTP') host=127.0.0.1 ;;
                *) host=$(ask 'Guest DNS name ending in .ts.net' tail_host) ;;
            esac
            port=$(ask 'Backend port' number 1 65535)
            log::info "https://$label.$zone → $host:$port · accessible to tailnet clients allowed to reach Core"
            confirm ROUTE || return 0
            run_domain route "$zone" "$label" "$host" "$port"
            ;;
        'Show routes') run_domain status ;;
    esac
}

run_domain() {
    {
        if [[ $1 == setup ]]; then printf 'set +x\ntoken=%q\n' "${token:?}"; fi
        cat "${here:?}/domains.sh"
        printf '\ndomain_main'
        printf ' %q' "$@"
        printf '\n'
    } | "${remote[@]}" sudo -n bash -s
}

domain_setup() {
    local zone=$1 email=$2
    dns_zone "$zone" && contact_email "$email" || return 1
    [[ ! -e zone || $(<zone) == "$zone" ]] || {
        echo 'Core already manages another zone.' >&2
        return 1
    }
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends certbot python3-certbot-dns-cloudflare dnsutils jq </dev/null
    install -d -m 700 proxy/routes proxy/tls
    printf 'dns_cloudflare_api_token = %s\n' "${token:?}" >cloudflare.ini
    unset token
    cat >renew <<'HOOK'
#!/usr/bin/env bash
set -eu
cd /srv/monochrome/domains
[[ $RENEWED_LINEAGE == /etc/letsencrypt/live/mono-private ]] || exit 0
for file in fullchain.pem privkey.pem; do
    install -m 600 "$RENEWED_LINEAGE/$file" "proxy/tls/$file"
done
if docker container inspect mono-private-proxy >/dev/null 2>&1; then
    docker restart mono-private-proxy
fi
HOOK
    chmod 700 renew
    certbot certonly --non-interactive --agree-tos --email "$email" --keep-until-expiring \
        --cert-name mono-private --dns-cloudflare --dns-cloudflare-credentials "$PWD/cloudflare.ini" \
        --dns-cloudflare-propagation-seconds 60 --deploy-hook "$PWD/renew" -d "*.$zone"
    RENEWED_LINEAGE=/etc/letsencrypt/live/mono-private ./renew
    systemctl enable --now certbot.timer
    printf '%s\n' "$zone" >zone
    echo "Ready. Use $ip for Tailscale split DNS."
}

render_site() {
    local fqdn=$1 ip=$2 host=$3 port=$4 address=$5 scheme=https transport=
    if [[ $host == 127.0.0.1 ]]; then
        scheme=http
    else
        transport="transport http {
            tls_server_name $host
        }"
    fi
    cat <<SITE
https://$fqdn {
    bind $ip
    tls /etc/caddy/tls/fullchain.pem /etc/caddy/tls/privkey.pem
    reverse_proxy $scheme://$address:$port {
        header_up Host $host:$port
        $transport
    }
}
SITE
}

domain_route() {
    local zone=$1 label=$2 host=$3 port=$4 url fqdn site hosts address=$4
    dns_zone "$zone" && dns_label "$label" && [[ $(<zone) == "$zone" ]] || return 1
    [[ $port =~ ^[1-9][0-9]{0,4}$ ]] && ((port <= 65535)) || return 1
    if [[ $host == 127.0.0.1 ]]; then url=http; else
        tail_host "$host" || return 1
        address=$(tailscale status --json | jq -er --arg name "$host." '
            [.Peer[] | select(.DNSName == $name and .Online) | .TailscaleIPs[] | select(startswith("100."))]
            | if length == 1 then .[0] else error("Expected one online Tailscale peer") end')
        [[ $address =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
        url=https
    fi
    fqdn=$label.$zone
    site=proxy/routes/$fqdn.caddy
    hosts=/etc/pihole/hosts/mono-$fqdn.list
    [[ -s proxy/tls/fullchain.pem && -s proxy/tls/privkey.pem ]] || return 1
    docker exec mono-pi-hole grep -Eq '^hostsdir=/etc/pihole/hosts/?$' /etc/pihole/dnsmasq.conf
    curl --noproxy "*" --resolve "$host:$port:$address" -sS --max-time 10 -o /dev/null "$url://$host:$port/"
    render_site "$fqdn" "$ip" "$host" "$port" "$address" >candidate
    if [[ -e $site ]] && ! cmp -s candidate "$site"; then
        echo 'Route exists with a different target. Refusing to replace it.' >&2
        return 1
    fi
    printf '{\n admin off\n auto_https off\n}\nimport routes/*.caddy\n' >proxy/Caddyfile
    local new_site=no
    [[ -e $site ]] || new_site=yes
    mv candidate "$site"
    local -a mount=(-v "$PWD/proxy:/etc/caddy:ro")
    if ! docker run --rm --network none "${mount[@]}" caddy:2 caddy validate --config /etc/caddy/Caddyfile; then
        if [[ $new_site == yes ]]; then rm -- "$site"; fi
        return 1
    fi
    if docker container inspect mono-private-proxy >/dev/null 2>&1; then
        docker restart mono-private-proxy
    else
        docker run -d --name mono-private-proxy --network host --restart unless-stopped "${mount[@]}" caddy:2
    fi
    local code
    code=$(curl --noproxy '*' -sS --retry 6 --retry-connrefused --max-time 10 --resolve "$fqdn:443:$ip" -o /dev/null -w '%{http_code}' "https://$fqdn/")
    [[ $code != 5* ]] || {
        echo "Proxy returned HTTP $code" >&2
        return 1
    }
    printf '%s %s\n' "$ip" "$fqdn" | docker exec -i mono-pi-hole sh -c 'cat >"$1" && chmod 644 "$1"' sh "$hosts"
    for _ in {1..10}; do
        if [[ $(dig +short +tries=1 +time=2 "@$ip" "$fqdn" A) == "$ip" ]]; then
            echo "https://$fqdn · restrict $fqdn to nameserver $ip in Tailscale DNS"
            return
        fi
        sleep 1
    done
    echo 'Pi-hole did not resolve this route. Check for conflicting records.' >&2
    return 1
}

domain_main() {
    set -euo pipefail
    umask 077
    local ip
    [[ $EUID == 0 && ! -d /etc/pve && -d /srv/monochrome ]]
    exec 9>/run/mono-install.lock
    flock -n 9
    ip=$(tailscale ip -4)
    [[ $ip =~ ^100\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
    docker exec mono-pi-hole pihole status >/dev/null
    systemctl is-active --quiet mono-guard.service || {
        echo "Core requires the Monochrome firewall." >&2
        return 1
    }
    install -d -m 700 /srv/monochrome/domains
    cd /srv/monochrome/domains
    case $1 in
        setup) domain_setup "$2" "$3" ;;
        route) domain_route "$2" "$3" "$4" "$5" ;;
        status)
            printf '\nDNS server  %s\nZone        %s\n\nPrivate routes\n\n' "$ip" "$(<zone)"
            local route
            for route in proxy/routes/*.caddy; do
                [[ -f $route ]] || {
                    echo 'No routes configured.'
                    break
                }
                route=${route##*/}
                printf '  https://%s\n' "${route%.caddy}"
            done
            printf '\n'
            ;;
        *) return 1 ;;
    esac
}
