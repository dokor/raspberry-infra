#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
env_file=/data/coolify/source/.env
docker_local=(docker --host unix:///var/run/docker.sock)

if [[ ! -r $env_file ]]; then
    printf 'Prépare les fichiers sur le Pi avec sudo bash infra/coolify/prepare.sh IPv4-du-Pi.\n' >&2
    exit 1
fi

bind_ip=$(sed -n 's/^COOLIFY_BIND_IP=//p' "$env_file")
if [[ ! $bind_ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ || $bind_ip == 0.0.0.0 ||
    -z $(ip -o -4 address show to "$bind_ip/32") ]]; then
    printf 'COOLIFY_BIND_IP doit correspondre à une adresse IPv4 configurée sur le Pi.\n' >&2
    exit 1
fi
# Use the address that was just validated even when the caller has a stale shell variable.
export COOLIFY_BIND_IP="$bind_ip"

compose=("${docker_local[@]}" compose --env-file "$env_file" -f "$script_dir/docker-compose.yml")
"${compose[@]}" config --quiet
if ! "${docker_local[@]}" network inspect coolify >/dev/null 2>&1; then
    "${docker_local[@]}" network create --attachable coolify >/dev/null
fi

"${compose[@]}" up --detach --wait --wait-timeout 240
curl --fail --silent --show-error --noproxy '*' "http://$bind_ip:8000/api/health" >/dev/null
"${compose[@]}" ps
printf 'Coolify répond sur http://%s:8000.\n' "$bind_ip"
