#!/usr/bin/env bash
# Run with no PVE access. All host operations below are command doubles.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
export HOME=$tmp MONO_PLAIN=1
here=$PWD/scripts/homelab
source scripts/.init.sh
# shellcheck source=scripts/homelab/guests.sh
source "$here/guests.sh"
# shellcheck source=scripts/homelab/apps.sh
source "$here/apps.sh"
# shellcheck source=scripts/homelab/profile.sh
source "$here/profile.sh"
state=$tmp/lab
profile=$state/default.json
inventory_fixture='[]'
pvesh() {
    case $2 in
        /cluster/resources) echo "$inventory_fixture" ;;
        /nodes/*/storage) echo '[
            {"storage":"test-storage","type":"lvmthin","content":"images,rootdir","active":1,"avail":1099511627776},
            {"storage":"iso","content":"iso","active":1,"avail":9000},
            {"storage":"offline","content":"images","active":0,"avail":9000},
            {"storage":"full","content":"images","active":1,"avail":0}]' ;;
        /nodes/*/qemu) echo '[{"vmid":102,"name":"lab","status":"stopped","cpus":2,"maxmem":1073741824},
            {"vmid":100,"name":"core","status":"running","cpus":4,"maxmem":2147483648}]' ;;
        *) return 1 ;;
    esac
}
qm() {
    case $1 in
        config)
            local size=3G
            if [[ $2 == 9001 ]]; then size=${ubuntu_size:-3584M}; fi
            printf 'template: 1\nnet0: virtio=aa:bb:cc:dd:ee:ff\nide2: volume-cloudinit\nscsi0: volume,size=%s,ssd=1\n' "$size"
            ;;
        list) echo '100 core running' ;;
        guest) echo '[]' ;;
        *)
            echo "$*" >>"$tmp/actions"
            [[ $1 != "${fail:-}" ]]
            ;;
    esac
}
ssh-keygen() { touch "$state/admin" "$state/admin.pub"; }
nproc() { echo 24; }
awk() {
    if [[ ${2:-} == /proc/meminfo ]]; then echo 32768; else command awk "$@"; fi
}
[[ $(storage_choices) == 'test-storage · lvmthin · 1024 GiB free' ]]
(
    choose() { echo "$2"; }
    select_storage
    [[ $storage == test-storage ]]
)
list_guests >"$tmp/inventory"
grep -q 'core.*running' "$tmp/inventory"
grep -q 'lab.*stopped' "$tmp/inventory"
private_ipv4 192.168.0.20
if private_ipv4 10.0.0.999; then exit 1; fi
confirm() { [[ ${approved:-no} == yes ]]; }
storage=test-storage
plan=('100 core 2 2048 32 9000' '110 coolify 4 4096 256 9001'
    '120 media 4 6144 128 9000' '130 agents 12 16384 256 9001')
validate_plan
[[ $total_cpu == 22 && $total_ram == 28672 && $total_disk == 672 ]]
for bad in '100 duplicate 1 1024 8 9000' '145 core 2 2048 32 9001' '142 bad/name 2 2048 12 9000' '105 x 0 1 4 9000'; do
    if (
        plan+=("$bad")
        validate_plan
    ) 2>/dev/null; then exit 1; fi
done
create_guests
[[ ! -e $state ]]
ubuntu_size=3.50G preflight
for size in 262145M 256.01G invalid; do
    if (ubuntu_size=$size preflight) 2>/dev/null; then exit 1; fi
done
approved=yes
inventory_fixture='[{"vmid":120,"name":"unrelated"}]'
if (create_guests) 2>/dev/null; then exit 1; fi
[[ ! -e $tmp/actions ]]
inventory_fixture='[]'
(create_guests)
[[ $(grep -c '^start ' "$tmp/actions") == 4 ]]
grep -qx 'resize 120 scsi0 128G' "$tmp/actions"
grep -q 'set 130 .*--cores 12 --memory 16384' "$tmp/actions"
: >"$tmp/actions"
set +e
(
    set -e
    fail=resize
    create_guests
)
rc=$?
set -e
((rc != 0))
! grep -q '^start ' "$tmp/actions" || exit 1

# A different hostname or MAC must never receive a service installer.
choose() { echo '100 core'; }
ask() { echo 192.168.0.20; }
ssh() {
    if [[ $* == *sudo* ]]; then
        touch "$tmp/unexpected"
        return 1
    fi
    printf 'core\nff:ff:ff:ff:ff:ff\n'
}
if (configure_guest) 2>/dev/null; then exit 1; fi
[[ ! -e $tmp/unexpected ]]

# Drive service selection through a fake SSH session. No guest script runs.
for service in FreshRSS Linkding Gitea Excalidraw ITTools CyberChef Jellyfin Immich Seerr Pi-hole HomeAssistant Garage; do
    (
        choose() {
            case "$1" in
                'Post-install · select a running VM') echo '100 core' ;;
                'Access to '*) echo Loopback ;;
                *) return 1 ;;
            esac
        }
        pick_app() {
            if [[ -e $tmp/sent ]]; then echo Back; else echo "$service"; fi
        }
        # shellcheck disable=SC2329 # Called through the remote command array.
        ssh() {
            if [[ $* == *sudo* ]]; then
                [[ $* == *"bash -s -- $service Loopback "* && $* != *"Loopback 0 "* ]]
                cat >"$tmp/sent"
            else
                printf 'core\naa:bb:cc:dd:ee:ff\n'
            fi
        }
        configure_guest
        cmp "$tmp/sent" "$here/service.sh"
        rm "$tmp/sent"
    )
done

# Exercise the domain wizard without contacting a guest or a DNS provider.
# shellcheck source=scripts/homelab/domains.sh
source "$here/domains.sh"
dns_zone example.org
contact_email ops@example.org
tail_host media.lab.ts.net
for bad in 'x..org' '.example.org' 'a.org/' 'bad;id.org' '-name.org'; do
    if dns_zone "$bad"; then exit 1; fi
done
if tail_host media.example.org; then exit 1; fi
(
    # shellcheck disable=SC2329 # Used through the verified SSH command array.
    capture() {
        printf '%s\n' "$@" >"$tmp/args"
        cat >"$tmp/remote"
    }
    remote=(capture)
    token=only-a-test-placeholder
    run_domain setup example.org ops@example.org
    bash -n "$tmp/remote"
    if grep -q "$token" "$tmp/args"; then exit 1; fi
    grep -qx "token=$token" "$tmp/remote"
    run_domain route example.org home 127.0.0.1 3000
    bash -n "$tmp/remote"
    if grep -q "$token" "$tmp/remote"; then exit 1; fi

    cd "$tmp"
    mkdir -p proxy/routes proxy/tls
    echo fixture >proxy/tls/privkey.pem
    echo fixture >proxy/tls/fullchain.pem
    echo example.org >zone
    ip=100.64.0.1
    # shellcheck disable=SC2329 # Test doubles invoked from the sourced domain module.
    docker() {
        if [[ $1 == exec && $2 == -i ]]; then cat >record; fi
        if [[ $1 == container ]]; then return 1; fi
        return 0
    }
    # shellcheck disable=SC2329 # Invoked by domain_route.
    curl() { echo 200; }
    # shellcheck disable=SC2329 # Invoked by domain_route.
    dig() { echo "$ip"; }
    # shellcheck disable=SC2329 # Invoked by domain_route.
    tailscale() { echo '{"Peer":{"key":{"DNSName":"media.lab.ts.net.","Online":true,"TailscaleIPs":["100.64.0.2"]}}}'; }
    domain_route example.org home 127.0.0.1 3000
    grep -qx '100.64.0.1 home.example.org' record
    grep -Fq 'bind 100.64.0.1' proxy/routes/home.example.org.caddy
    if domain_route example.org home 127.0.0.1 8080 2>/dev/null; then exit 1; fi
    domain_route example.org photos media.lab.ts.net 8443
    grep -Fq 'tls_server_name media.lab.ts.net' proxy/routes/photos.example.org.caddy
    grep -Fq 'https://100.64.0.2:8443' proxy/routes/photos.example.org.caddy
)

bash homelab.sh --preview >"$tmp/plan"
bash scripts/homelab/bundle.sh | bash -s -- --preview | cmp - "$tmp/plan"
printf '2\n\n501\n   \nalpha\n0\n3\n3072\n50\n777\n1\n502\nbeta\n2\n1024\n10\n778\n4\n3\n5\n' |
    script -qec 'bash homelab.sh --plan' /dev/null >"$tmp/interactive"
[[ $(grep -c 'Required field' "$tmp/interactive") == 3 ]]
grep -q '3 vCPU · 3072 MiB RAM · 50 GiB disk' "$tmp/interactive"
grep -q '5 vCPU · 4096 MiB RAM · 60 GiB disk' "$tmp/interactive"
# Check generated Docker commands without starting Docker.
(
    # shellcheck source=scripts/homelab/service.sh
    source "$here/service.sh"
    # shellcheck disable=SC2329 # Used by container in service.sh.
    docker() {
        if [[ $1 == container ]]; then return 1; fi
        [[ $1 == run ]] || return 1
        echo "$*" >"$tmp/docker"
    }
    while read -r app internal image; do
        name=mono-${app,,}
        port=${ports[$app]% *}
        install_app
        grep -Fq -- "-p 127.0.0.1:$port:$internal" "$tmp/docker"
        grep -Fq -- "$image" "$tmp/docker"
    done <<'IMAGES'
Gitea 3000 docker.gitea.com/gitea
Linkding 9090 ghcr.io/sissbruecker/linkding
FreshRSS 80 freshrss/freshrss
Excalidraw 80 excalidraw/excalidraw
ITTools 80 ghcr.io/corentinth/it-tools
CyberChef 8080 ghcr.io/gchq/cyberchef
IMAGES
)
# Rehearse every category through a piped standalone bundle.
bash scripts/homelab/bundle.sh >"$tmp/wizard"
{
    echo 3
    echo '1 5' # Back returns to Configure
    echo '1 1 1 2 1 3 2 1 4'
    echo '2 1 1 2 2 1 2 2 2 2 2 3 2 3 1 2 4 1'
    echo '3 1 1 3 2 1 3 3 1 1 3 3 2 1 3 3 3 1 3 3 4 1'
    echo '4 1 1 4 2'
    echo '5 1 1 5 2 2 5 3 5 4 5 5 1'
    echo '6 1 1 6 2 1 6 3 1 7 1 1 7 2 1'
    echo '8 4'
} | tr ' ' '\n' | timeout 15 script -qec "cat '$tmp/wizard' | bash -s -- --dry-run" /dev/null >"$tmp/dry"
for service in "${!ports[@]}" Base Docker Tailscale DeveloperTools Mosquitto PostgreSQL Redis; do
    grep -Fq "Preview · $service ·" "$tmp/dry"
done
grep -q 'wildcard renewal' "$tmp/dry"
grep -q 'HTTPS port 8455' "$tmp/dry"
if grep -Eq 'Type INSTALL|One-use, short-lived|Type ACCEPT|Type ROUTE' "$tmp/dry"; then exit 1; fi
cat >"$profile" <<'JSON'
{"storage":"test-storage","bridge":"vmbr0","vms":[
  {"id":100,"name":"core","cores":2,"ramMiB":2048,"diskGiB":32,"template":9000,
   "mac":"02:00:00:00:00:01","ip":"192.168.0.10","services":["Base","Docker"]}
]}
JSON
(
    load_default "$profile"
    [[ $(profile_for_guest 100 core 02:00:00:00:00:01) == $'192.168.0.10\tBase Docker' ]]
    [[ -z $(profile_for_guest 100 core 02:00:00:00:00:02) ]]
    create_guests
    grep -qx 'set 100 --net0 virtio=02:00:00:00:00:01,bridge=vmbr0' "$tmp/actions"
)
for invalid in '.vms += .vms' '.vms[0].ip="127.0.0.1"' '.vms[0].cores="1 2"'; do
    jq "$invalid" "$profile" >"$tmp/bad"
    if (read_profile "$tmp/bad") 2>/dev/null; then exit 1; fi
done
export MONO_HOMELAB_CONFIG=$profile
printf '1\n5\n' | timeout 10 script -qec "bash '$tmp/wizard' --plan" /dev/null >"$tmp/default"
grep -q '02:00:00:00:00:01' "$tmp/default"
(
    source "$here/service.sh"
    # shellcheck disable=SC2329 # Mock cloud-init output for the guest script.
    cloud-init() {
        if [[ $* == "status --format json" ]]; then echo "$result"; fi
        return 2
    }
    result='{"status":"done","errors":[],"recoverable_errors":{"DEPRECATED":["user"]}}'
    wait_for_cloud_init
    result='{"status":"done","errors":[],"recoverable_errors":{"WARNING":["fail"]}}'
    if wait_for_cloud_init; then exit 1; fi
)
echo 'Offline homelab checks passed.'
