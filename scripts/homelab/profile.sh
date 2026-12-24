#!/usr/bin/env bash
# shellcheck disable=SC2034 # Plan fields are consumed by guests.sh.

# A profile is local data, never shell input. Manual plans use empty maps.
declare -A guest_mac=() guest_ip=() guest_services=()
bridge=
preset=${BASH_SOURCE[0]%/*}/default.json
private_profile=${MONO_HOMELAB_CONFIG:-$HOME/.config/monochrome/homelab/default.json}

default_profile=$private_profile
if [[ ! -e $private_profile && -z ${MONO_HOMELAB_CONFIG:-} ]]; then
    default_profile=$preset
fi
profile=$default_profile

show_manual_steps() {
    jq -r '.manual[]? |
        "Separate restore · VM \(.id) · \(.services | join(" + "))",
        "\(.cores) vCPU · \(.ramMiB) MiB · \(.diskGiB) GiB (excluded from clone totals)",
        .restore, ""' "$1"
}

read_profile() {
    local file=$1 rows id name cores ram disk template mac ip services

    rows=$(jq -er '
        def integer: type == "number" and . == floor;
        def unique_field(f): (map(f) | unique | length) == length;
        select(.storage | test("^[a-zA-Z][a-zA-Z0-9_.-]*$"))
        | select(.bridge | test("^[a-zA-Z][a-zA-Z0-9_.-]{0,14}$"))
        | .vms
        | select(type == "array" and length > 0)
        | select(map(select(.mac != null)) | unique_field(.mac | ascii_upcase) and unique_field(.ip))
        | map(select(
            all(.id,.cores,.ramMiB,.diskGiB,.template; integer)
            and (.name | test("^[a-z][a-z0-9-]*$"))
            and ((.mac == null and .ip == null) or ((.mac | test("^[a-fA-F0-9][02468aAcCeE](:[a-fA-F0-9]{2}){5}$"))
            and (.ip | test("^[0-9.]+$"))))
            and (.services | type == "array" and all(.[]; test("^[A-Za-z][A-Za-z0-9-]*$")))
        ) // error("Invalid VM entry"))
        | .[] | [.id,.name,.cores,.ramMiB,.diskGiB,.template,(.mac // "-"),(.ip // "-"),(.services|join(" "))] | @tsv
    ' "$file") || log::fatal "Invalid homelab profile: $file"

    storage=$(jq -r .storage "$file")
    bridge=$(jq -r .bridge "$file")
    plan=() guest_mac=() guest_ip=() guest_services=()

    while read -r id name cores ram disk template mac ip services; do
        if ! number "$id" 100 99999999 || { [[ $ip != - ]] && ! private_ipv4 "$ip"; }; then
            log::fatal "Invalid VM ID or address: $id $ip"
        fi
        plan+=("$id $name $cores $ram $disk $template")
        if [[ $mac != - ]]; then
            guest_mac[$id]=${mac^^}
            guest_ip[$id]=$ip
        fi
        guest_services[$id]=$services
    done <<<"$rows"
    validate_plan
}

load_default() {
    profile=${1:-$default_profile}
    if [[ ! -r $profile ]]; then
        log::warn "Missing private configuration: $profile"
        return 0
    fi
    read_profile "$profile"
    show_plan
    show_manual_steps "$profile"
}

profile_for_guest() {
    local id=$1 name=$2 mac=$3
    [[ -r $profile ]] || return 0
    jq -r --argjson id "$id" --arg name "$name" --arg mac "${mac^^}" '
        .vms[] | select(.id==$id and .name==$name and (.mac == null or (.mac|ascii_upcase)==$mac))
        | [(.ip // "-"), (.services | join(" "))] | @tsv' "$profile"
}
