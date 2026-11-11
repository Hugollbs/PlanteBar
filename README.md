# plante-bar

Pilotage du serveur « plante » depuis le Mac.

- `serveur/backup-git` : à copier dans `~/bin/` sur plante. Archive `~/git` (vérifiée, jamais écrasée) dans `~/backups`.
- `mac/sauvegarde-plante` : lance la sauvegarde sur plante puis copie l'archive dans `~/Backups/git`.
- `app/` : application de barre de menus (état des services, bouton « Sauvegarder maintenant »). `./build.sh` compile `build/PlanteBar.app`.
