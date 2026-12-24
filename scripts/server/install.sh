#!/usr/bin/env bash

server::dependencies() {
    local -a packages=()
    if proc::exists pacman; then
        packages=(docker docker-compose age curl jq gum rclone)
        exec::run pacman -S --needed "${packages[@]}"
    elif proc::exists apt-get; then
        local compose_package
        if exec::query apt-cache show docker-compose-v2 >/dev/null 2>&1; then
            compose_package=docker-compose-v2
        elif exec::query apt-cache show docker-compose-plugin >/dev/null 2>&1; then
            compose_package=docker-compose-plugin
        else
            log::fatal "Configure a package repository providing Docker Compose v2 first"
        fi
        exec::run apt-get update
        packages=(docker.io "$compose_package" age curl jq gum rclone)
        exec::run apt-get install "${packages[@]}"
    else
        log::fatal 'Install Docker, Docker Compose v2, age, gum, rclone, jq and curl using your package manager'
    fi
    exec::run systemctl enable --now docker
}

server::install() {
    args::has dependencies && server::dependencies
    proc::require docker curl
    exec::query docker compose version >/dev/null
    local service directory templates domain
    templates=$(path::absolute "$MONO_HELPER_DIR/../configs/server")
    [[ -d $templates ]] || templates="$MONO_HELPER_DIR/server/templates"
    for service in "${SERVER_SERVICES[@]}"; do
        directory=$(server::directory "$service")
        local container location
        container=tailhome
        [[ $service != vault ]] || container=vaultwarden
        if exec::query docker container inspect "$container" >/dev/null 2>&1; then
            location=$(exec::query docker inspect --format '{{ index .Config.Labels "com.docker.compose.project.working_dir" }}' "$container")
            [[ $location == "$directory" ]] || log::fatal "Container $container belongs to $location; stop and migrate it explicitly before starting this recovery"
        fi
        if [[ -f $directory/compose.yaml ]]; then
            log::info "Keeping existing $service configuration"
        else
            if [[ -e $directory ]]; then
                log::fatal "Refusing to initialize an existing directory without compose.yaml: $directory"
            fi
            # Container names are fixed, so detect collisions before creating files.
            local name=tailhome
            [[ $service != vault ]] || name=vaultwarden
            if exec::query docker container inspect "$name" >/dev/null 2>&1; then
                log::fatal "Container $name already exists; use --root pointing to its existing directory"
            fi
            if [[ $service == vault ]]; then
                domain=$(args::get domain)
                [[ -n $domain ]] || {
                    printf 'Vault HTTPS URL: ' >/dev/tty
                    IFS= read -r domain </dev/tty
                }
                [[ $domain =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?$ ]] || log::fatal 'Expected https://hostname without a path or trailing slash'
                fs::mkdir "$directory"
                printf 'MONO_VAULT_DOMAIN=%s\n' "$domain" | fs::write "$directory/.env"
                fs::mkdir "$directory/data"
            else
                fs::mkdir "$directory/config"
            fi
            fs::copy_file "$templates/$service.yaml" "$directory/compose.yaml"
        fi
        server::compose "$service" config --quiet
        server::compose "$service" up -d
        server::health "$service"
    done
    log::info 'Services started. Configure Tailscale HTTPS separately; no network access rules were changed.'
}
