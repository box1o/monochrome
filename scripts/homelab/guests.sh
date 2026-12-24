#!/usr/bin/env bash

describe_plan() {
    echo 'Add VMs one at a time. Choose storage on the Proxmox node.'
    echo 'Per VM: ID, hostname, vCPUs, RAM (MiB), disk (GiB), Cloud-Init template ID.'
    echo 'Use --plan to review Default config or add VMs manually offline.'
}

valid_storage() { [[ $1 =~ ^[a-zA-Z][a-zA-Z0-9_.-]*$ ]]; }
valid_name() { [[ $1 =~ ^[a-z]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; }

number() {
    [[ $1 =~ ^[1-9][0-9]{0,7}$ ]] && (($1 >= $2 && $1 <= $3))
}

validate_plan() {
    local row id name cores ram disk template extra
    local -A used=()
    total_ram=0 total_cpu=0 total_disk=0
    ((${#plan[@]})) || log::fatal 'No guests selected.'
    for row in "${plan[@]}"; do
        read -r id name cores ram disk template extra <<<"$row"
        if ! { number "$id" 100 99999999 && number "$template" 100 99999999 &&
            number "$cores" 1 256 && number "$ram" 512 1048576 &&
            number "$disk" 4 65536 && [[ -z $extra && $id != "$template" ]] && valid_name "$name"; }; then
            log::fatal "Invalid VM specification: $row"
        fi
        [[ -z ${used[$id]:-} && -z ${used[$name]:-} ]] || log::fatal 'Duplicate VM ID or hostname.'
        used[$id]=1 used[$name]=1
        ((total_ram += ram, total_cpu += cores, total_disk += disk))
    done
}

show_plan() {
    local row
    local -a fields

    printf '\nVM plan\n\nTarget storage: %s\n' "${storage:-choose on Proxmox}"
    printf '\n%-8s %-20s %6s %9s %9s %10s\n' ID Name vCPU MiB GiB Template

    for row in "${plan[@]}"; do
        read -ra fields <<<"$row"
        printf '%-8s %-20s %6s %9s %9s %10s\n' "${fields[@]}"
    done

    for row in "${plan[@]}"; do
        local id=${row%% *}
        if [[ -n ${guest_ip[$id]:-} ]]; then
            printf '\n%s · DHCP %s · %s\n  %s\n' "$id" "${guest_ip[$id]}" "${guest_mac[$id]}" "${guest_services[$id]}"
        elif [[ -n ${guest_services[$id]:-} ]]; then
            printf '\n%s · DHCP · %s\n' "$id" "${guest_services[$id]}"
        fi
    done

    printf '\nTotal · %d vCPU · %d MiB RAM · %d GiB disk\n\n' "$total_cpu" "$total_ram" "$total_disk"
}

vm_storage() {
    pvesh get "/nodes/$(hostname -s)/storage" --output-format json |
        jq -r 'sort_by(.storage)[] | select(.active == 1 and .enabled != 0 and .avail > 0)
            | select((.content // "" | split(",") | index("images")) != null)'
}

storage_choices() {
    vm_storage | jq -r '"\(.storage) · \(.type) · \(.avail / 1073741824 | floor) GiB free"'
}

inventory_row() {
    printf '%-8s %-24s %-12s %5s %10s\n' "$@"
}

list_guests() {
    local rows
    rows=$(pvesh get "/nodes/$(hostname -s)/qemu" --output-format json |
        jq -r 'sort_by(.vmid)[] | [.vmid, (.name // "-"),
            (if .template == 1 then "template" else .status end),
            .cpus, ((.maxmem // 0) / 1048576 | floor)] | @tsv')

    printf '\nLocal VMs\n\n'
    if [[ -z $rows ]]; then
        printf 'No local VMs.\n\n'
        return
    fi

    local id name status cores memory
    inventory_row ID Name State vCPU 'RAM (MiB)'
    while IFS=$'\t' read -r id name status cores memory; do
        inventory_row "$id" "$name" "$status" "$cores" "$memory"
    done <<<"$rows"
    printf '\n'
}

add_guest() {
    local id name cores ram disk template row previous hostname

    id=$(ask 'VM ID (100–99999999)' number 100 99999999)
    name=$(ask 'Hostname (lowercase)' valid_name)
    for row in "${plan[@]}"; do
        read -r previous hostname _ <<<"$row"
        if [[ $id == "$previous" || $name == "$hostname" ]]; then
            log::warn 'ID or hostname already in this plan.'
            return 0
        fi
    done

    cores=$(ask 'vCPUs (1–256)' number 1 256)
    ram=$(ask 'RAM (MiB, 512–1048576)' number 512 1048576)
    disk=$(ask 'System disk (GiB, 4–65536)' number 4 65536)
    template=$(ask 'Cloud-Init template ID (100–99999999)' number 100 99999999)
    if [[ $template == "$id" ]]; then
        log::warn 'The template and new VM need different IDs.'
        return 0
    fi

    plan+=("$id $name $cores $ram $disk $template")
    validate_plan
    show_plan
}

select_storage() {
    local rows choice
    local -a choices
    rows=$(storage_choices)
    if [[ -z $rows ]]; then
        log::warn 'No active storage available for VM disks. Check Datacenter → Storage.'
        return 0
    fi
    mapfile -t choices <<<"$rows"
    choice=$(choose 'VM disk storage' "${choices[@]}" Back)
    if [[ $choice != Back ]]; then
        storage=${choice%% *}
        valid_storage "$storage" || log::fatal 'Unexpected storage ID.'
    fi
}

check_template() {
    local id=$1 disk=$2 config=$3 size bytes

    grep -qx 'template: 1' <<<"$config" || log::fatal "VM $id is not a template."
    grep -q '^net0:' <<<"$config" || log::fatal "Template $id has no net0."
    [[ $config == *cloudinit* ]] || log::fatal "Template $id has no Cloud-Init drive."
    [[ $config != *'onboot: 1'* ]] || log::fatal "Disable start on boot for template $id."

    # Proxmox can report the same disk as 3584M or 3.5G.
    size=$(sed -nE 's/^scsi0: .*,size=([^,[:space:]]+)(,.*)?$/\1/p' <<<"$config")
    [[ $size =~ ^[0-9]+([.][0-9]+)?[KMGT]?$ ]] ||
        log::fatal "Template $id has no readable scsi0 size. Check qm config $id."
    bytes=$(LC_ALL=C numfmt --from=iec "$size") ||
        log::fatal "Cannot convert scsi0 size $size on template $id."
    ((bytes > 0 && bytes <= disk * 1073741824)) ||
        log::fatal "Template $id scsi0 size $size is invalid or exceeds the requested $disk GiB."
}

preflight() {
    local inventory row id name cores ram disk template config bytes allocated

    inventory=$(pvesh get /cluster/resources --type vm --output-format json)
    allocated=$(jq -er --arg node "$(hostname -s)" '[.[] | select(.node==$node and .template!=1) | .maxmem] | add // 0' <<<"$inventory")
    ((allocated / 1048576 + total_ram + 2048 <= $(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo))) ||
        log::fatal 'Plan must leave at least 2 GiB for the host.'

    bytes=$(vm_storage | jq -er --arg id "$storage" 'select(.storage==$id) | .avail')
    ((bytes / 1073741824 > total_disk)) || log::fatal 'Insufficient storage.'
    for row in "${plan[@]}"; do
        read -r id name cores ram disk template <<<"$row"
        jq -e --arg name "$name" --argjson id "$id" 'all(.[]; .vmid != $id and .name != $name)' <<<"$inventory" >/dev/null ||
            log::fatal "VM ID or name already in use: $id $name. Skip existing guests."
        ((cores <= $(nproc))) || log::fatal "Too many CPUs for $name."
        config=$(qm config "$template")
        check_template "$template" "$disk" "$config"
    done
}

create_guests() {
    local row id name cores ram disk template key
    valid_storage "$storage" || log::fatal "Invalid storage ID."
    validate_plan
    proc::require jq ssh-keygen flock
    preflight
    log::info "Full clones on $storage · DHCP · SSH user mono · start on boot"
    confirm CREATE || return 0

    install -d -m 700 "${state:?}"
    exec 8>"$state/create.lock"
    flock -n 8 || log::fatal "Another VM creation is active."
    preflight

    key=$state/admin
    if [[ ! -e $key && ! -e $key.pub ]]; then
        ssh-keygen -q -t ed25519 -N '' -f "$key"
    fi
    [[ -f $key && -f $key.pub ]] || log::fatal 'Incomplete admin key pair.'
    for row in "${plan[@]}"; do
        read -r id name cores ram disk template <<<"$row"
        log::info "Creating $id · $name"
        qm clone "$template" "$id" --name "$name" --full 1 --storage "$storage"
        if [[ -n ${guest_mac[$id]:-} ]]; then
            qm set "$id" --net0 "virtio=${guest_mac[$id]},bridge=${bridge:?}"
        elif [[ -v guest_services[$id] ]]; then
            qm set "$id" --net0 "virtio,bridge=${bridge:?}"
        fi
        qm set "$id" --cpu host --cores "$cores" --memory "$ram" \
            --agent enabled=1 --ciuser mono --sshkeys "$key.pub" --ipconfig0 ip=dhcp
        qm resize "$id" scsi0 "${disk}G"
        qm set "$id" --onboot 1
        qm start "$id"
    done

    exec 8>&-
    plan=() storage="" guest_ip=() guest_mac=() guest_services=()
    log::info 'Wait for Cloud-Init. Select Post-install when SSH is ready.'
}
