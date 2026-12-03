#!/bin/bash
set -u
export LC_ALL=C

if [[ ! ${GITHUB_APP_SLUG:-} =~ ^[a-z0-9]([a-z0-9-]{0,98}[a-z0-9])?$ ]]; then
    echo "GITHUB_APP_SLUG must be a lowercase GitHub App slug (1–100 characters)." >&2
    exit 1
fi

stopping=0
pids=()
stop_children() {
    stopping=1
    kill -TERM "${pids[@]}" 2>/dev/null || :
}
trap stop_children TERM INT

token-mediator &
pids+=("$!")
caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
pids+=("$!")

status=0
if (( ! stopping )); then
    wait -n "${pids[@]}"
    if (( ! stopping )); then
        echo "Caddy or the token mediator exited unexpectedly; stopping both." >&2
        status=1
    fi
fi

trap '' TERM INT
stop_children
wait "${pids[@]}" 2>/dev/null
exit "$status"
