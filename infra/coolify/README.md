# Coolify sur le Raspberry web

`docker-compose.yml` définit Coolify, PostgreSQL et Redis. Le panneau écoute sur l’adresse locale choisie, aux ports 8000, 6001 et 6002. Les données persistent sous `/data/coolify` et dans les volumes `coolify-db` et `coolify-redis`.

## Préparation initiale

Sur le Pi, depuis une copie du dépôt, renseigne l’IPv4 locale que tu utilises depuis ton poste.

```bash
sudo bash infra/coolify/prepare.sh 192.168.1.42
```

La préparation crée les secrets dans `/data/coolify/source/.env` et enregistre la clé SSH que Coolify utilise pour administrer l’hôte. Le groupe du socket Docker peut lire ce fichier pour exécuter Compose. Les répertoires de données et de clés restent accessibles à Coolify via son utilisateur de conteneur.

Si le premier bootstrap a déjà tourné, la préparation reprend ses secrets, sa clé et ses volumes.

## Déploiement

Lance le workflow manuel **Coolify** sur `main` depuis GitHub, ou lance Compose depuis le Pi avec la même commande que le workflow.

```bash
bash infra/coolify/deploy.sh
```

Lorsque le contrôle de santé réussit, ouvre `http://IP_DU_PI:8000` et crée le compte administrateur. Dans **Servers → localhost → Proxy**, sélectionne **Custom (None)** et valide la connexion SSH du serveur `localhost`. Traefik gère les routes des applications.

La version du panneau est déclarée dans `docker-compose.yml`. Applique les mises à jour en faisant évoluer cette version dans Git. Le test de PR démarre la stack sur un runner ARM64 hébergé par GitHub.

## Arrêter le panneau

```bash
docker compose --env-file /data/coolify/source/.env -f infra/coolify/docker-compose.yml stop
```
