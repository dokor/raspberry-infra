#!/usr/bin/env bash
set -euo pipefail
umask 077

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
data_dir=/data/coolify
env_file="$data_dir/source/.env"
marker="$data_dir/source/.raspberry-infra-bootstrap"
app_uid=9999

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

[[ $EUID -eq 0 ]] || fail 'Lance la préparation avec sudo sur le Raspberry web.'
[[ $# -eq 1 ]] || fail 'Commande attendue « sudo bash infra/coolify/prepare.sh IPv4-du-Pi ».'
bind_ip=$1
[[ $bind_ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ && $bind_ip != 0.0.0.0 ]] ||
    fail 'Indique une adresse IPv4 précise du Raspberry.'
[[ -n $(ip -o -4 address show to "$bind_ip/32") ]] ||
    fail "L’adresse $bind_ip doit être configurée sur le Raspberry."

[[ -S /var/run/docker.sock ]] || fail 'Le socket Docker local est introuvable.'
docker_gid=$(stat -c '%g' /var/run/docker.sock)
[[ ! -L $data_dir ]] || fail "$data_dir doit être un répertoire local."

exec 9>/run/lock/raspberry-infra-coolify.lock
flock -n 9 || fail 'La préparation de Coolify est déjà en cours.'

if [[ -e $data_dir && ! -f $marker ]]; then
    fail "Identifie l’installation existante dans $data_dir avant de préparer la stack."
fi

install -d -m 0750 -o "$app_uid" -g "$docker_gid" "$data_dir" "$data_dir/source"
printf 'raspberry-infra\n' > "$marker"
install -d -m 0700 -o "$app_uid" -g root \
    "$data_dir"/{applications,databases,backups,services,images,webhooks-during-maintenance,ssh,ssh/keys,ssh/mux,proxy,proxy/dynamic}

temp_env=$(mktemp "$data_dir/source/.env.XXXXXXXX")
trap 'rm -f -- "$temp_env"' EXIT
if [[ -s $env_file ]]; then
    cp -- "$env_file" "$temp_env"
else
    cp -- "$script_dir/.env.example" "$temp_env"
    for key in APP_ID DB_PASSWORD REDIS_PASSWORD PUSHER_APP_ID PUSHER_APP_KEY PUSHER_APP_SECRET; do
        value=$(openssl rand -hex 32)
        sed -i "s|^$key=.*|$key=$value|" "$temp_env"
    done
    app_key=$(openssl rand -base64 32)
    sed -i "s|^APP_KEY=.*|APP_KEY=base64:$app_key|" "$temp_env"
fi
sed -i '/^COOLIFY_BIND_IP=/d; /^AUTOUPDATE=/d' "$temp_env"
printf 'COOLIFY_BIND_IP=%s\nAUTOUPDATE=false\n' "$bind_ip" >> "$temp_env"
chown "$app_uid:$docker_gid" "$temp_env"
chmod 0640 "$temp_env"
mv -T -- "$temp_env" "$env_file"
trap - EXIT

key="$data_dir/ssh/keys/id.root@host.docker.internal"
if [[ ! -s $key ]]; then
    ssh-keygen -q -t ed25519 -N '' -C root@coolify -f "$key"
fi
if [[ ! -s $key.pub ]]; then
    ssh-keygen -y -f "$key" > "$key.pub"
fi
chown "$app_uid:root" "$key" "$key.pub"

root_dir=$(getent passwd root | cut -d: -f6)
[[ -d $root_dir ]] || fail 'Le répertoire du compte root est introuvable.'
install -d -m 0700 "$root_dir/.ssh"
authorized_keys="$root_dir/.ssh/authorized_keys"
touch "$authorized_keys"
chmod 0600 "$authorized_keys"
if ! grep -Fxq -f "$key.pub" "$authorized_keys"; then
    printf '\n%s\n' "$(<"$key.pub")" >> "$authorized_keys"
fi

printf 'État Coolify préparé. Panneau prévu sur http://%s:8000.\n' "$bind_ip"
