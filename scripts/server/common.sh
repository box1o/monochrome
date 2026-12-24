#!/usr/bin/env bash

SERVER_SERVICES=()
SERVER_RESTART=()
SERVER_TEMP=
SERVER_OUTPUT=

server::select() {
    [[ $1 != none ]] || return 0
    local item
    local -a selected=()
    IFS=',' read -r -a selected <<<"$1"
    for item in "${selected[@]}"; do
        case "$item" in
            home | vault)
                [[ " ${SERVER_SERVICES[*]} " == *" $item "* ]] || SERVER_SERVICES+=("$item")
                ;;
            *) log::fatal --code 2 'Services must be home, vault, or home,vault' ;;
        esac
    done
    ((${#SERVER_SERVICES[@]})) || log::fatal 'Choose at least one service'
}

server::directory() {
    case "$1" in home) printf '%s/tailhome\n' "$SERVER_ROOT" ;; vault) printf '%s/vaultwarden\n' "$SERVER_ROOT" ;; esac
}

server::compose() {
    local service=$1
    shift
    exec::run docker compose --project-directory "$(server::directory "$service")" "$@"
}

server::confirm() {
    local answer
    log::info "$1"
    printf 'Type "%s" to continue: ' "$2" >/dev/tty
    IFS= read -r answer </dev/tty || return 1
    [[ $answer == "$2" ]] || {
        log::error 'Cancelled'
        return 1
    }
}

server::restart() {
    local service result=0
    for service in "${SERVER_RESTART[@]}"; do
        server::compose "$service" start || result=1
    done
    if ((result == 0)); then SERVER_RESTART=(); fi
    return "$result"
}

server::cleanup() {
    local result=$?
    server::restart || {
        log::error 'A service could not restart; inspect Docker immediately'
        result=1
    }
    if [[ -n $SERVER_TEMP ]]; then fs::remove_tree "$SERVER_TEMP" || result=1; fi
    if [[ -n $SERVER_OUTPUT ]]; then fs::remove_file "$SERVER_OUTPUT" || result=1; fi
    return "$result"
}

server::stop() {
    local service=$1 running
    running=$(exec::query docker compose --project-directory "$(server::directory "$service")" ps --status running -q)
    if [[ -n $running ]]; then
        SERVER_RESTART+=("$service")
        server::compose "$service" stop --timeout 60
    fi
}

server::health() {
    local endpoint
    case "$1" in home) endpoint=http://127.0.0.1:8123/ ;; vault) endpoint=http://127.0.0.1:8222/alive ;; esac
    exec::run curl --fail --silent --show-error --max-time 5 --retry 20 --retry-delay 2 \
        --retry-connrefused --retry-all-errors --retry-max-time 90 --output /dev/null "$endpoint"
}

server::status() {
    proc::require docker curl
    local service
    for service in "${SERVER_SERVICES[@]}"; do
        log::info "$service: $(server::directory "$service")"
        server::compose "$service" ps
        server::health "$service"
    done
}

server::outside_git() {
    local directory=$1
    while [[ $directory != / ]]; do
        [[ ! -e $directory/.git ]] || log::fatal 'Keep backup files and restored private data outside Git checkouts'
        directory=${directory%/*}
        [[ -n $directory ]] || directory=/
    done
}
