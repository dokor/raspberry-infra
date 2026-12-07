#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

version=4.7.10
data=/data/coolify
source_dir="$data/source"
marker="$source_dir/.raspberry-infra-bootstrap"
override="$source_dir/docker-compose.custom.yml"
upstream="https://raw.githubusercontent.com/coollabsio/coolify/v$version"
expected_image="docker.io/coollabsio/coolify:$version"
docker_local=(docker --host unix:///var/run/docker.sock)

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

check_only=false
if [[ ${1:-} == --check ]]; then
    check_only=true
    shift
fi
[[ $# -le 1 ]] || fail 'Commande attendue « sudo bash bootstrap.sh [--check] [IPv4-du-Pi] ».'
[[ $EUID -eq 0 ]] || fail 'Lance ce script avec sudo depuis le Raspberry web.'
[[ $(uname -m) == aarch64 && $(getconf LONG_BIT) == 64 ]] || fail 'Coolify attend ici un Raspberry Pi avec un OS ARM64.'
[[ ! -L $data ]] || fail "$data doit être un répertoire local."

port_override() {
    cat <<YAML
name: coolify
services:
  coolify:
    ports: !override
      - '$1:8000:8080'
      - '$1:6001:6001'
      - '$1:6002:6002'
YAML
}

saved_ip=
requested_ip=${1:-}
if [[ -f $marker && -s $override ]]; then
    saved_ip=$(sed -nE "s/^[[:space:]]+- '([0-9.]+):8000:8080'$/\1/p" "$override")
    if [[ -n $requested_ip && $requested_ip != "$saved_ip" ]]; then
        [[ -n $saved_ip && $(<"$override") == "$(port_override "$saved_ip")" ]] ||
            fail "Modifie les ports dans $override pour conserver ta configuration personnalisée."
    fi
fi
listen_ip=${requested_ip:-${saved_ip:-127.0.0.1}}
[[ $listen_ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ && $listen_ip != 0.0.0.0 ]] ||
    fail 'Indique une adresse IPv4 précise du Raspberry.'
[[ -n $(ip -o -4 address show to "$listen_ip/32") ]] ||
    fail "L’adresse $listen_ip doit être configurée sur le Raspberry."

printf 'Hôte %s, panneau Coolify http://%s:8000\n' "$(hostname -s)" "$listen_ip"
free -h
docker_root=$("${docker_local[@]}" info --format '{{.DockerRootDir}}')
if [[ -d /data ]]; then
    df -h /data "$docker_root"
else
    df -h / "$docker_root"
fi
docker_version=$("${docker_local[@]}" version --format '{{.Server.Version}}')
(( ${docker_version%%.*} >= 24 )) || fail 'Coolify requiert Docker Engine 24 ou plus récent.'
printf 'Docker Engine %s\n' "$docker_version"
"${docker_local[@]}" compose version
"${docker_local[@]}" compose -f - config --quiet <<YAML
services:
  coolify:
    image: $expected_image
    ports: !override
      - '$listen_ip:8000:8080'
YAML

if [[ -f $marker ]]; then
    [[ $(<"$marker") == "$version" ]] || fail 'Une autre version de Coolify utilise déjà ce répertoire.'
    current_image=$("${docker_local[@]}" container inspect -f '{{.Config.Image}}' coolify 2>/dev/null || true)
    [[ -z $current_image || $current_image == "$expected_image" ]] ||
        fail 'Coolify a été mis à jour. Utilise sa procédure de mise à jour.'
else
    [[ ! -e $data ]] || fail "$data existe déjà. Identifie cette installation avant de continuer."
    for container in coolify coolify-db coolify-redis coolify-proxy; do
        if "${docker_local[@]}" container inspect "$container" >/dev/null 2>&1; then
            fail "Le conteneur $container existe déjà."
        fi
    done
    if "${docker_local[@]}" network inspect coolify >/dev/null 2>&1 ||
        "${docker_local[@]}" volume inspect coolify-db >/dev/null 2>&1 ||
        "${docker_local[@]}" volume inspect coolify-redis >/dev/null 2>&1; then
        fail 'Un réseau ou volume Coolify existe déjà. Identifie cette installation avant de continuer.'
    fi
    listeners=$(ss -H -ltn '( sport = :8000 or sport = :6001 or sport = :6002 )')
    [[ -z $listeners ]] || fail $'Un port Coolify est déjà occupé.\n'"$listeners"
fi

if [[ $check_only == true ]]; then
    printf 'Préflight Coolify terminé.\n'
    exit 0
fi

exec 9>/run/lock/raspberry-infra-coolify.lock
flock -n 9 || fail 'Une installation Coolify est déjà en cours.'

if [[ ! -f $marker ]]; then
    mkdir -p /data
    mkdir -m 0700 "$data"
    install -d -m 0700 "$source_dir"
    printf '%s\n' "$version" > "$marker"
fi

install -d -m 0700 -o 9999 -g root "$data" "$source_dir" \
    "$data"/{applications,databases,backups,services,images,webhooks-during-maintenance,ssh,ssh/keys,ssh/mux,proxy,proxy/dynamic}

download() {
    local remote_path=$1 local_path=$2
    if [[ ! -s $local_path ]]; then
        curl --fail --silent --show-error --location "$upstream/$remote_path" -o "$local_path.part"
        chown 9999:root "$local_path.part"
        mv -T -- "$local_path.part" "$local_path"
    fi
}

download docker-compose.yml "$source_dir/docker-compose.yml"
download docker-compose.prod.yml "$source_dir/docker-compose.prod.yml"
download scripts/upgrade.sh "$source_dir/upgrade.sh"
chmod 0700 "$source_dir/upgrade.sh"

if [[ ! -s $source_dir/.env ]]; then
    download .env.production "$source_dir/.env.production"
    app_id=$(openssl rand -hex 16)
    app_key=$(openssl rand -base64 32)
    db_password=$(openssl rand -hex 32)
    redis_password=$(openssl rand -hex 32)
    pusher_app_id=$(openssl rand -hex 16)
    pusher_app_key=$(openssl rand -hex 32)
    pusher_app_secret=$(openssl rand -hex 32)
    sed \
        -e "s|^APP_ID=.*|APP_ID=$app_id|" \
        -e "s|^APP_KEY=.*|APP_KEY=base64:$app_key|" \
        -e "s|^DB_PASSWORD=.*|DB_PASSWORD=$db_password|" \
        -e "s|^REDIS_PASSWORD=.*|REDIS_PASSWORD=$redis_password|" \
        -e "s|^PUSHER_APP_ID=.*|PUSHER_APP_ID=$pusher_app_id|" \
        -e "s|^PUSHER_APP_KEY=.*|PUSHER_APP_KEY=$pusher_app_key|" \
        -e "s|^PUSHER_APP_SECRET=.*|PUSHER_APP_SECRET=$pusher_app_secret|" \
        "$source_dir/.env.production" > "$source_dir/.env.part"
    printf '\nLATEST_IMAGE=%s\n' "$version" >> "$source_dir/.env.part"
    chown 9999:root "$source_dir/.env.part"
    mv -T -- "$source_dir/.env.part" "$source_dir/.env"
fi

if [[ ! -s $override || ( -n $requested_ip && $requested_ip != "$saved_ip" ) ]]; then
    port_override "$listen_ip" > "$override.part"
    chown 9999:root "$override.part"
    mv -T -- "$override.part" "$override"
fi

compose=("${docker_local[@]}" compose --env-file "$source_dir/.env"
    -f "$source_dir/docker-compose.yml" -f "$source_dir/docker-compose.prod.yml" -f "$override")
"${compose[@]}" config --quiet

key="$data/ssh/keys/id.root@host.docker.internal"
if [[ ! -s $key ]]; then
    ssh-keygen -q -t ed25519 -N '' -C root@coolify -f "$key"
fi
if [[ ! -s $key.pub ]]; then
    ssh-keygen -y -f "$key" > "$key.pub"
fi
chown 9999:root "$key" "$key.pub"

root_dir=$(getent passwd root | cut -d: -f6)
[[ -d $root_dir ]] || fail 'Le répertoire du compte root est introuvable.'
mkdir -p "$root_dir/.ssh"
authorized_keys="$root_dir/.ssh/authorized_keys"
touch "$authorized_keys"
chmod 0700 "$root_dir/.ssh"
chmod 0600 "$authorized_keys"
if ! grep -Fxq -f "$key.pub" "$authorized_keys"; then
    printf '\n%s\n' "$(<"$key.pub")" >> "$authorized_keys"
fi

if ! "${docker_local[@]}" network inspect coolify >/dev/null 2>&1; then
    "${docker_local[@]}" network create coolify >/dev/null
fi

"${compose[@]}" up --detach --wait --wait-timeout 240
curl --fail --silent --show-error --noproxy '*' "http://$listen_ip:8000/api/health" >/dev/null
"${compose[@]}" ps
printf 'Coolify %s répond sur http://%s:8000.\n' "$version" "$listen_ip"
