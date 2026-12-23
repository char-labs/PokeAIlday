#!/bin/sh
# Run from the extracted release. Keep credentials outside each release directory.
set -eu
cd "$(dirname "$0")"
config=/etc/pokeailday/host.env
case "${1:-check}" in
    check) set -- config --quiet ;;
    start) set -- up -d --remove-orphans ;;
    status) set -- ps ;;
    reload) set -- exec -T nginx sh -c 'nginx -t && nginx -s reload' ;;
    backup) set -- exec -T db pg_dump -Fc -U pokeailday pokeailday ;;
    *) echo "Usage: sh host.sh [check|start|status|reload|backup]" >&2; exit 2 ;;
esac
test -r "$config" || { echo "Missing $config" >&2; exit 1; }
exec docker compose --env-file "$config" -p pokeailday-host -f compose.yaml -f compose.host.yaml "$@"
