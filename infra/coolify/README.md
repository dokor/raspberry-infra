# Coolify sur le Raspberry web

Le bootstrap prépare une instance Coolify à partir des fichiers de la version 4.7.10. Il s'appuie sur le Docker du Raspberry et crée les ressources du panneau et sa clé SSH locale. Les données se trouvent sous `/data/coolify` et dans les volumes Docker `coolify-db` et `coolify-redis`.

## Installation

Depuis ton poste, ouvre le tunnel et la session SSH en même temps.

```bash
ssh -o ExitOnForwardFailure=yes -L 8000:127.0.0.1:8000 -L 6001:127.0.0.1:6001 -L 6002:127.0.0.1:6002 dokor@lelouet-web
```

Sur le Pi, depuis une copie de ce dépôt, vérifie les prérequis puis lance le bootstrap.

```bash
sudo bash infra/coolify/bootstrap.sh --check
sudo bash infra/coolify/bootstrap.sh
```

Ouvre [le panneau via le tunnel](http://127.0.0.1:8000) dès qu'il répond et crée le compte administrateur. Dans **Servers → localhost → Proxy**, sélectionne **Custom (None)**. Déclare les routes des applications dans ton Traefik existant.

Vérifie ensuite que `localhost` est joignable depuis Coolify par SSH. En cas d'échec, vérifie les règles SSH de l'hôte et le port utilisé par le serveur `localhost` dans Coolify.

## Arrêter le pilote

Cette commande arrête le panneau et ses deux services de données. Leurs volumes permettent de reprendre le pilote ensuite.

```bash
sudo docker compose --env-file /data/coolify/source/.env \
  -f /data/coolify/source/docker-compose.yml \
  -f /data/coolify/source/docker-compose.prod.yml \
  -f /data/coolify/source/docker-compose.custom.yml stop
```
