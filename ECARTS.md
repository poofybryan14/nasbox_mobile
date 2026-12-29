# Écarts API : état après le lot 2

## Bloquant
- **Cloudflare « Service Auth »** : sans cette politique, pas d'accès WAN (configuration, pas de code).

## Recommandé (sécurité) : ping signé
Sans lui, une machine étrangère à la même IP privée que le NAS peut recevoir le
jeton. Patch prêt dans `backend/` (`go vet` et `go test` passés hors du serveur réel).

Intégration, à adapter aux noms du serveur :
1. Copier `ping_signed.go` et son test à côté du code HTTP (adapter `package`).
2. Au démarrage : `key, err := loadPingKey("/config/ping.key")` puis arrêter si `err != nil`.
3. Remplacer le handler actuel de `GET /api/v1/ping` par `pingHandler(key)`, sans authentification.
4. Vérifier : `curl "http://IP:8080/api/v1/ping?nonce=$(openssl rand -hex 16)"` renvoie `app`, `key`, `sig`.

Rétrocompatible : sans `nonce`, réponse inchangée. L'app apprend la clé via le WAN
puis exige la signature sur le LAN. Sans patch, elle se comporte comme au lot 1.

Limites : ne protège pas contre un attaquant qui écoute ou relaie le trafic sur
ton LAN (seul HTTPS local le ferait). Avant le premier apprentissage de la clé,
le LAN n'est pas vérifié.

## Acceptable en l'état (aucun contournement ajouté)
| Limite | Comportement |
|---|---|
| Pas de pagination | Analyse des photos hors du fil d'interface, grilles et listes construites à l'écran |
| Images hors Photos sans miniature | Icône |
| Copie/déplacement sans progression | Barre indéterminée et annulation |
| Sessions d'envoi en mémoire | Reprise à zéro sur 404 |
| Création de note sans `id` | Liste rechargée |
| Pas de détection de conflit sur les notes | Relecture avant écriture (n'élimine pas toute course) |

## Vérifié avec app.html
- `tags` est une chaîne, `color` une valeur `#rrggbb`.
- `GET /notes/files` renvoie des chemins `disque/...`.
- Le corps des notes est envoyé avec des entités HTML.
- Dossier des notes : `.` désigne la racine, `''` désactive le miroir.

## À confirmer dans le code serveur
- Le cookie de session s'appelle `session` (invisible depuis le JavaScript).
