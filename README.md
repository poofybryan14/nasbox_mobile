# Nasbox mobile (Android, Flutter) : lots 1 et 2

État : `flutter test` passe et l'application démarre sur un Galaxy (SM-S721B).
Les fonctions restent à vérifier une par une (liste plus bas).

## Construire

Flutter 3.27 ou plus récent, Android compileSdk 35 ou plus.

```sh
cd nasbox_mobile
flutter create --platforms=android --org be.nasbox --project-name nasbox_mobile .
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter run
```

`flutter create` ajoute les fichiers Gradle et les ressources sans écraser
ceux fournis (manifeste, Kotlin, Dart, test).

Si tu pars du projet du lot 1 avec tes propres corrections, compare avant
d'écraser. Le build `release` utilise la signature de debug tant que tu n'as
pas configuré la tienne.

## Inclus
- Lot 1 : fichiers, recherche, corbeille, partage Android, envois, aperçus, vidéo
- Galerie Photos, dossiers surveillés, indexation, métadonnées
- Notes et dossier miroir (`move` / `delete` / `keep`)
- Partages publics, administration (session cookie isolée)

## Limites connues
- Une note mise en forme est en lecture seule, sauf conversion en texte simple
  (confirmée). Titre, étiquettes et épinglage se modifient sans toucher au corps.
- Pas de balayage d'une photo à l'autre dans la visionneuse.
- La couleur d'une note est affichée et conservée, mais pas modifiable.
- La reprise d'un envoi ne survit pas à la fermeture de l'application.
- Le thème reprend les couleurs de `app.html` ; l'explorateur reste en liste (pas de grille).

## À tester sur le téléphone
1. Pastille LAN/WAN, mode forcé (cadenas), coupure du Wi-Fi en cours de navigation.
2. Avec le patch Go : menu de la pastille en LAN, « NAS vérifié ».
3. Photos : défilement rapide, vignettes vidéo, indexation, ajout puis retrait d'un dossier.
4. Original de plus de 8 Mo en données mobiles : bouton de chargement.
5. Note contenant `a < b & c`, relue dans le web. Note en gras : épingler, vérifier
   dans le web que la mise en forme est intacte.
6. Dossier des notes : essayer `keep`, puis `move`, sur des notes d'essai.
   Ne tester `delete` qu'avec une sauvegarde.
7. Partage : le lien commence par l'adresse publique, et s'ouvre hors du Wi-Fi.
8. Admin : connexion, jeton créé puis révoqué, réglage des miniatures.
9. Corbeille et maintenance : sur des données d'essai uniquement.
