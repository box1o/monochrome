#!/usr/bin/env bash
# shellcheck disable=SC2016 # jq expressions.

server::restore() {
    local target service directory rollback
    target=$(args::get target)
    if ! args::has apply; then
        [[ $target == /* && ! -e $target ]] || log::fatal 'Preview requires --target with a new absolute directory'
        server::outside_git "$(path::absolute "$target")"
    fi
    server::verify
    for service in "${SERVER_SERVICES[@]}"; do
        directory=$(server::directory "$service")
        exec::query jq -e --arg service "$service" '.services | index($service) != null' "$SERVER_TEMP/restored/manifest.json" >/dev/null ||
            log::fatal "Backup does not contain $service"
        fs::require_file 'restored Compose configuration' "$SERVER_TEMP/restored/${directory##*/}/compose.yaml"
    done
    if ! args::has apply; then
        fs::move "$SERVER_TEMP/restored" "$target"
        if [[ -n ${SUDO_UID:-} && -n ${SUDO_GID:-} ]]; then exec::run chown -R "$SUDO_UID:$SUDO_GID" "$target"; fi
        log::info "Verified restore preview saved to $target; no containers started"
        return
    fi
    exec::query jq -e '(.folders // []) | length == 0' "$SERVER_TEMP/restored/manifest.json" >/dev/null || log::fatal 'Use a recovery directory for archives containing custom folders'
    proc::require docker
    for service in "${SERVER_SERVICES[@]}"; do
        directory=$(server::directory "$service")
        exec::query docker compose --project-directory "$SERVER_TEMP/restored/${directory##*/}" config --quiet
    done
    server::confirm "Replace ${SERVER_SERVICES[*]} in $SERVER_ROOT? Existing directories will be preserved." 'restore server'
    fs::mkdir "$SERVER_ROOT"
    rollback=$(exec::capture mktemp -d "$SERVER_ROOT/.before-restore.XXXXXXXX")
    log::info "Previous data will be preserved at $rollback"
    # Do not automatically restart either generation if applying fails halfway.
    for service in "${SERVER_SERVICES[@]}"; do
        directory=$(server::directory "$service")
        if [[ -f $directory/compose.yaml ]]; then server::compose "$service" stop --timeout 60; fi
    done
    for service in "${SERVER_SERVICES[@]}"; do
        directory=$(server::directory "$service")
        if [[ -e $directory ]]; then fs::move "$directory" "$rollback/${directory##*/}"; fi
        fs::move "$SERVER_TEMP/restored/${directory##*/}" "$directory"
    done
    log::info "Previous data preserved at $rollback"
    for service in "${SERVER_SERVICES[@]}"; do server::compose "$service" config --quiet; done
    if args::has start; then
        for service in "${SERVER_SERVICES[@]}"; do
            server::compose "$service" up -d
            server::health "$service"
        done
    else
        log::info 'Restored services remain stopped. Run server install to start them after reviewing URLs and devices.'
    fi
}
