#!/usr/bin/env bash
# Offline only. No Proxmox, SSH or service calls.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp"
unset MONO_HOMELAB_CONFIG

log::fatal() { exit 1; }
source scripts/homelab/apps.sh
source scripts/homelab/guests.sh
source scripts/homelab/profile.sh

load_default >"$tmp/plan"
[[ ${#plan[@]} == 5 && $total_ram == 26624 && $total_disk == 688 ]]
[[ $(profile_for_guest 150 mqtt any) == *Mosquitto ]]
grep -q 'VM 140' "$tmp/plan"

jq '.vms[0] += {ip:"192.168.1.10",mac:"02:00:00:00:00:01"}' "$preset" >"$tmp/site.json"
load_default "$tmp/site.json" >/dev/null
[[ $(profile_for_guest 100 core 02:00:00:00:00:01) == 192.168.1.10* ]]
[[ -z $(profile_for_guest 100 core 02:00:00:00:00:02) ]]

for edit in 'del(.vms[0].mac)' 'del(.vms[0].ip)' '.vms[1].id=100' '.vms[0].ip="8.8.8.8"' '.vms[1].ramMiB=0'; do
    jq "$edit" "$tmp/site.json" >"$tmp/invalid.json"
    if (read_profile "$tmp/invalid.json") 2>/dev/null; then
        echo "Unexpectedly accepted $edit" >&2
        exit 1
    fi
done

bash scripts/homelab/bundle.sh >"$tmp/bundle.sh"
bash "$tmp/bundle.sh" --defaults >"$tmp/bundled"
diff -u "$tmp/plan" "$tmp/bundled"
echo 'Profile and bundle checks passed.'
