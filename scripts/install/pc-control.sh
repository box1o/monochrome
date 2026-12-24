#!/usr/bin/env bash

pc_control::deploy() {
    local target_user=$1 dry_run=$2 home=$3 uid runtime
    deploy::replace "$target_user" "$dry_run" "$MONO_ROOT/scripts/pc-control/agent.py" \
        "$home/.local/libexec/mono/pc-control/agent.py" || return
    deploy::replace "$target_user" "$dry_run" "$MONO_ROOT/scripts/pc-control/mono-pc-control.service" \
        "$home/.local/share/systemd/user/mono-pc-control.service" || return
    deploy::replace "$target_user" "$dry_run" "$MONO_ROOT/scripts/pc-control/mono-pc-control-tunnel.service" \
        "$home/.local/share/systemd/user/mono-pc-control-tunnel.service" || return
    deploy::replace "$target_user" "$dry_run" "$MONO_ROOT/scripts/pc-control/mono-playerctld.service" \
        "$home/.local/share/systemd/user/mono-playerctld.service" || return
    deploy::run "$target_user" "$dry_run" python3 "$home/.local/libexec/mono/pc-control/agent.py" \
        --config "$home/.config/mono/pc-control.json" --init || return
    # Install the root-owned helper only on laptops exposing ASUS fan curves.
    if grep -qs '^asus_custom_fan_curve$' /sys/class/hwmon/hwmon*/name; then
        setup::_run "$dry_run" install -Dm644 "$MONO_ROOT/scripts/pc-control/fan_service.py" \
            /usr/local/lib/mono-fans/fan_service.py || return
        setup::_run "$dry_run" install -Dm644 "$MONO_ROOT/scripts/pc-control/mono-fans@.service" \
            /etc/systemd/system/mono-fans@.service || return
        setup::_run "$dry_run" systemctl daemon-reload || return
        setup::_run "$dry_run" systemctl enable --now "mono-fans@$target_user.service" || return
    fi
    uid=$(user::uid "$target_user") || return
    runtime="/run/user/$uid"
    if [[ $dry_run == true || -S $runtime/bus ]]; then
        deploy::run "$target_user" "$dry_run" env "XDG_RUNTIME_DIR=$runtime" \
            "DBUS_SESSION_BUS_ADDRESS=unix:path=$runtime/bus" systemctl --user daemon-reload || return
        deploy::run "$target_user" "$dry_run" env "XDG_RUNTIME_DIR=$runtime" \
            "DBUS_SESSION_BUS_ADDRESS=unix:path=$runtime/bus" systemctl --user enable --now mono-pc-control.service || return
        deploy::run "$target_user" "$dry_run" env "XDG_RUNTIME_DIR=$runtime" \
            "DBUS_SESSION_BUS_ADDRESS=unix:path=$runtime/bus" systemctl --user enable --now mono-pc-control-tunnel.service || return
    else
        deploy::run "$target_user" "$dry_run" systemctl --user --no-reload enable mono-pc-control.service || return
        deploy::run "$target_user" "$dry_run" systemctl --user --no-reload enable mono-pc-control-tunnel.service || return
        log::info 'PC controls start with the next user session; enable lingering for boot without login'
    fi
}
