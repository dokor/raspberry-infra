# Coolify sur le Raspberry web

Le bootstrap prépare une instance Coolify à partir des fichiers de la version 4.7.10. Il s'appuie sur le Docker du Raspberry et crée les ressources du panneau et sa clé SSH locale. Les données se trouvent sous `/data/coolify` et dans les volumes Docker `coolify-db` et `coolify-redis`.

## Installation

Sur le Pi, depuis une copie de ce dépôt, renseigne l’adresse IPv4 locale que tu utilises depuis ton poste. Le panneau et les ports temps réel écouteront sur cette adresse.

```bash
pi_ip=192.168.1.42
sudo bash infra/coolify/bootstrap.sh --check "$pi_ip" &&
  sudo bash infra/coolify/bootstrap.sh "$pi_ip"
```

Depuis ton navigateur, ouvre `http://IP_DU_PI:8000` dès que le panneau répond, puis crée le compte administrateur. Dans **Servers → localhost → Proxy**, sélectionne **Custom (None)**. Déclare les routes des applications dans ton Traefik existant.

Si tu as déjà lancé le bootstrap sur `127.0.0.1`, relance les mêmes commandes avec l’IP locale pour mettre à jour l’adresse d’écoute de Coolify.

Vérifie ensuite que `localhost` est joignable depuis Coolify par SSH. En cas d'échec, vérifie les règles SSH de l'hôte et le port utilisé par le serveur `localhost` dans Coolify.

## Arrêter le pilote

Cette commande arrête le panneau et ses deux services de données. Leurs volumes permettent de reprendre le pilote ensuite.

```bash
sudo docker compose --env-file /data/coolify/source/.env \
  -f /data/coolify/source/docker-compose.yml \
  -f /data/coolify/source/docker-compose.prod.yml \
  -f /data/coolify/source/docker-compose.custom.yml stop
```
