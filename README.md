<div align="center">

# 🌿 PlanteBar

**Le tableau de bord de mon serveur maison, dans la barre de menus du Mac.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black) ![Swift](https://img.shields.io/badge/Swift-SwiftUI-orange) ![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-blue)

<img src="docs/panneau.png" width="300" alt="Panneau de PlanteBar : santé du serveur, réseau, services et raccourcis">

</div>

« plante » est un vieux portable sous NixOS, toujours allumé. PlanteBar le surveille et le pilote par SSH, sans rien installer de plus sur le serveur.

*Les captures montrent des données fictives.*

## Fonctions

- **Santé** : température, charge, mémoire, disque et durée depuis le démarrage.
- **Réseau** : débit entrant et sortant, avec une courbe en direct.
- **Services** : état de chaque service systemd, redémarrage en un clic (avec confirmation).
- **Alertes** : l'icône de la barre de menus change si un service tombe, si le disque se remplit, si le processeur chauffe ou si le serveur ne répond plus.
- **Raccourcis** vers les sites hébergés.
- **Redémarrage du serveur**, avec suivi jusqu'à son retour.
- **Architecture** : un schéma interactif du serveur, décrit dans un simple fichier JSON.

## Architecture du serveur

### Vue d'ensemble

![Vue d'ensemble : les blocs du serveur rangés par zone](docs/architecture.png)

### Connexions

![Connexions : qui parle à qui, qui sauvegarde quoi](docs/connexions.png)

Survole un bloc pour n'allumer que ce qui lui est lié. Les liens se filtrent par type : accès, données, sauvegarde, code.

## Installation

Il faut un Mac Apple Silicon sous macOS 14 ou plus récent.

```bash
git clone https://github.com/Hugollbs/PlanteBar.git
cd PlanteBar/app
./build.sh
open build/PlanteBar.app
```

La [dernière release](https://github.com/Hugollbs/PlanteBar/releases/latest) contient aussi l'app déjà construite. Elle n'est pas notariée : après l'avoir copiée dans `/Applications`, lance une fois

```bash
xattr -dr com.apple.quarantine /Applications/PlanteBar.app
```

## L'adapter à ton serveur

L'app est faite pour *mon* serveur : les réglages sont dans le code, et les adresses publiées ici sont fictives. Pour t'en servir, modifie puis reconstruis (la version téléchargeable garde ces valeurs d'exemple).

| Quoi | Où |
|---|---|
| Alias SSH (`nixos`) et adresse Tailscale de secours | `app/Sources/PlanteBar/SSH.swift` |
| Liste des services surveillés | `app/Sources/PlanteBar/Plante.swift` |
| Raccourcis vers les sites | `app/Sources/PlanteBar/Vues.swift` |
| Schéma d'architecture | `architecture.json` |

Côté serveur :

- un Linux avec systemd, joignable en SSH **par clé** sous l'alias choisi (`~/.ssh/config`) ;
- pour les redémarrages, `sudo` sans mot de passe (`sudo -n`) ;
- pour mettre à jour le schéma sans reconstruire l'app : `~/serveur/plante-bar/architecture.json`.

Le bouton **Déployer** lance un script propre à ma configuration NixOS, qui n'est pas publié. Sans lui, il affiche « Script de déploiement introuvable ».

## Développement

```bash
cd app
swift test
```
