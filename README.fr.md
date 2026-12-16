# AirDrop pour Noctalia Shell

> 🇬🇧 **English:** [read this README in English](README.md)

[![Licence](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
[![Plateforme](https://img.shields.io/badge/plateforme-Linux%20%2F%20Wayland-lightgrey.svg)](#prérequis)
[![Noctalia](https://img.shields.io/badge/Noctalia-v5.6%2B-8A2BE2.svg)](https://noctalia.dev)
[![Version](https://img.shields.io/badge/version-1.5.0-success.svg)](plugin.toml)

Plugin [Noctalia Shell](https://noctalia.dev) v5 qui pilote **omdrop** — l'implémentation libre d'AirDrop/AWDL pour Linux — directement depuis la barre, avec une interface inspirée d'Apple.

Envoyer et recevoir des fichiers avec un iPhone, un iPad ou un Mac, sans quitter le bureau : bascule réseau automatique, envoi par clic droit, ouverture automatique des fichiers reçus et réception visible par les appareils Apple.

<p align="center">
  <img src="docs/apercu.png" alt="Panneau AirDrop de Noctalia" width="300">
</p>

## Sommaire

- [Fonctionnalités](#fonctionnalités)
- [Prérequis](#prérequis)
- [Installation](#installation)
- [Utilisation](#utilisation)
- [Réglages](#réglages)
- [AirDrop « Contacts uniquement »](#airdrop--contacts-uniquement-)
- [Ligne de commande et IPC](#ligne-de-commande-et-ipc)
- [Architecture](#architecture)
- [Dépannage](#dépannage)
- [Sécurité](#sécurité)
- [Désinstallation](#désinstallation)
- [Crédits](#crédits)
- [Licence](#licence)

## Fonctionnalités

- **Widget de barre** avec icône « radar » : bleue (`#0a84ff`) lorsque AirDrop est actif, couleur du thème sinon.
  - Temps restant affiché à côté de l'icône (option).
  - Clic gauche : ouverture du panneau ; clic droit : bascule activé/désactivé.
  - Infobulle d'état.
- **Panneau style Apple** :
  - Gros carré arrondi bleu à l'état actif, gris à l'état inactif.
  - Titre « AirDrop activé » / « AirDrop désactivé » et sous-titre « Visible pendant m:ss ».
  - Bascule « Visible par les appareils proches ».
  - Bouton « Envoyer un fichier » avec sélecteur `zenity`, `kdialog` ou `yad`.
  - Message de résultat : « Envoyé ✓ » ou « Échec ».
- **Menu contextuel « Envoyer par AirDrop »** : clic droit sur un ou plusieurs fichiers dans **Dolphin** ou **Nautilus** → envoi immédiat. Le plugin ouvre une fenêtre de découverte si AirDrop est inactif, attend qu'un appareil soit réellement entendu, envoie, puis referme la fenêtre et repasse en Ethernet.
- **Ouverture automatique des fichiers reçus** : chaque fichier reçu est ouvert avec l'application par défaut, avec une notification rappelant son nom. Les **liens web** reçus (`.url` / `.webloc`) s'ouvrent aussitôt dans le navigateur (réglage `open_links`, actif par défaut ; le décocher pour recevoir une notification avec un bouton **Ouvrir**). L'ouverture passe toujours par `scripts/airdrop-open-link.sh`, qui n'accepte que les URL `http(s)` (jamais `file://`, `javascript:` ou un schéma d'application). Les fichiers exécutables ne sont jamais ouverts seuls (contenu fourni par l'expéditeur = risque de phishing), ils sont seulement annoncés. Les fichiers arrivent dans le dossier configuré par le réglage `download_dir`, qui vaut par défaut le dossier de téléchargement du système (`xdg-user-dir DOWNLOAD`, donc `~/Téléchargements` sur un système francophone).
- **Bascule réseau automatique** : Wi-Fi prioritaire dès qu'AirDrop est actif ou qu'un envoi démarre ; retour à l'Ethernet dès qu'AirDrop est désactivé ou à l'expiration de la fenêtre. Le Wi-Fi n'est jamais coupé (AWDL en a besoin), seule la métrique de route IPv4 change, sans coupure réseau.
- **Réception visible par les appareils Apple** : le plugin lance le répondeur mDNS AWDL (`awdl-mdns-respond.py`) fourni par omdrop, sans lequel un iPhone voit le service `_airdrop._tcp` mais ne peut pas résoudre le nom de la machine.
- **Tuile du centre de contrôle** : bascule activé/désactivé avec temps restant.
- **Service d'arrière-plan** : seul composant à exécuter `omdrop`, il publie l'état (actif, temps restant, envoi, résultat, erreur) aux autres composants via le canal d'état partagé Noctalia.

## Prérequis

- Linux avec **Wayland** (testé sous CachyOS / Arch + Hyprland).
- [Noctalia Shell](https://noctalia.dev) **v5.6** ou supérieur (`plugin_api` 53 ; testé jusqu'à 5.8).
- **[omdrop](https://github.com/netmojo-systems/omdrop-plugin)** **v0.22** ou supérieur, installé et fonctionnel :
  - cartes Broadcom Apple Silicon : [omdrop-awdl](https://github.com/netmojo-systems/omdrop-awdl) ;
  - autres cartes Wi-Fi : [omdrop-owl / Owly](https://github.com/t4t5/owly) ;
  - binaire `omdrop` attendu dans le `PATH` (généralement `~/.local/bin`).
  - optionnel mais recommandé : **omdrop-core** (`omdrop install-core`), le récepteur Rust. Le récepteur Python d'omdrop est en fin de vie.
- **python3 3.11+** (omdrop lit sa config avec `tomllib`).
- **NetworkManager** (`nmcli`) pour la bascule automatique Wi-Fi/Ethernet.
- **zenity** (ou `kdialog` / `yad`) pour le sélecteur de fichiers.
- **notify-send** (paquet `libnotify`) pour les notifications.
- **Dolphin** et/ou **Nautilus** pour l'entrée de menu contextuel (facultatif).
- `ufw` si tu l'utilises comme pare-feu (voir plus bas).

Sous Arch / CachyOS :

```bash
sudo pacman -S zenity libnotify networkmanager
```

## Installation

```bash
git clone https://github.com/guepard105/airdrop-noctalia-shell.git
cd airdrop-noctalia-shell
./install.sh --polkit
```

`install.sh` :

1. copie le plugin dans `${XDG_DATA_HOME:-~/.local/share}/noctalia/plugins/airdrop` ;
2. installe l'entrée **Envoyer par AirDrop** dans Dolphin (`kio/servicemenus`) et Nautilus (`nautilus/scripts`) ;
3. enregistre `airdrop-noctalia-link.desktop` comme handler des liens `.url` / `.webloc`, pour qu'un double-clic sur un lien reçu ouvre le navigateur (le handler d'omdrop appelle `omarchy-launch-browser`, absent hors Omarchy) ;
4. vérifie les dépendances ;
5. avec `--polkit`, installe le helper root `airdrop-mdns-ctl` et la règle polkit qui évitent les demandes de mot de passe pour le répondeur mDNS ;
6. active le plugin dans Noctalia.

Sans `--polkit`, l'installation reste possible : polkit redemandera simplement le mot de passe à chaque expiration de son cache (toutes les ~5 minutes), ce qui peut interrompre une fenêtre de réception.

### Pare-feu

La réception utilise l'interface `awdl0`. Si `ufw` est actif, autorise-la une seule fois :

```bash
sudo ufw allow in on awdl0 comment "AirDrop AWDL"
```

Sans cette règle, les requêtes mDNS (port 5353) et le récepteur (port 8771) sont bloqués : la machine n'apparaît pas.

### Activation

```bash
noctalia msg plugins enable gilles/airdrop
```

Puis, dans Noctalia :

1. ajoute le widget **AirDrop** via le sélecteur de widgets de la barre ;
2. (facultatif) ajoute la tuile **AirDrop** au centre de contrôle.

## Utilisation

### Widget de barre

- Clic gauche : ouverture du panneau.
- Clic droit : bascule activé / désactivé.
- L'infobulle indique l'état courant ; le temps restant peut être affiché à côté de l'icône.

### Panneau

Le panneau affiche l'état d'activation, le temps de visibilité restant, la bascule « Visible par les appareils proches » et le bouton « Envoyer un fichier ». Ce bouton ouvre un sélecteur (`zenity`, `kdialog` ou `yad`) puis lance l'envoi via `omdrop send`. Le résultat s'affiche dans le panneau (« Envoyé ✓ » ou « Échec »).

### Envoi par clic droit

1. sélectionne un ou plusieurs fichiers dans Dolphin ou Nautilus ;
2. clic droit → **Envoyer par AirDrop** (Nautilus : *Scripts → Envoyer par AirDrop*) ;
3. si AirDrop est inactif, une fenêtre de découverte s'ouvre le temps de l'envoi, puis se referme.

L'appareil destinataire doit avoir sa feuille AirDrop ouverte pour être découvert (côté iPhone : Centre de contrôle → AirDrop).

### Réception et ouverture automatique

Pendant une fenêtre de réception, `airdrop-open-watch.sh` suit le journal de `airdrop-receiver.service`. Chaque fichier stocké est ouvert avec l'application par défaut et annoncé par une notification.

Pour vérifier sans attendre un envoi réel :

```bash
~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-open-watch.sh --replay
```

### Bascule réseau

| État AirDrop | Route par défaut |
|---|---|
| Inactif | Ethernet (métrique 100) |
| Actif / réception | Wi-Fi (métrique 100) |
| Envoi en cours | Wi-Fi (métrique 100) |

La bascule utilise `nmcli device reapply` : elle ne coupe ni le Wi-Fi (nécessaire à AWDL) ni la connexion active, et ne perd pas le bail DHCP. Le retour à l'Ethernet se fait aussi à l'expiration de la fenêtre de réception.

Les noms de connexions NetworkManager ne sont pas codés en dur : le script détecte les connexions Wi-Fi et Ethernet existantes.

## Réglages

Les réglages se trouvent dans **Paramètres → Plugins → AirDrop** :

| Réglage | Description |
|---|---|
| Appareil cible (`target`) | Appareil optionnel passé à `omdrop send`. |
| Intervalle de rafraîchissement | De 2 à 60 secondes. |
| Icône (`glyph`) | Glyphe utilisé pour l'icône du widget. |
| Dossier de réception (`download_dir`) | Dossier où sont enregistrés les fichiers reçus. Vide = dossier de téléchargement du système (`xdg-user-dir DOWNLOAD`, puis `~/Downloads`). Le changement ne s'applique qu'aux nouveaux fichiers. |
| Bascule réseau automatique (`auto_network`) | Activée par défaut. Fait passer la route par défaut sur le Wi-Fi pendant qu'AirDrop est actif ou qu'un envoi est en cours, puis revient à l'Ethernet. À désactiver si vous gérez votre routage vous-même. |
| Ouvrir les liens reçus (`open_links`) | Activé par défaut. Un lien web reçu (`.url` / `.webloc`) s'ouvre dans le navigateur dès son arrivée. Le décocher pour recevoir une notification avec un bouton **Ouvrir**. Seuls les liens `http(s)` sont jamais ouverts. |
| Afficher le temps restant | Option d'affichage du temps restant dans le widget. |

## AirDrop « Contacts uniquement »

Par défaut, la machine utilise une identité **auto-signée** (`~/.omdrop/keys/certificate.self-signed.pem`). Elle permet de recevoir de n'importe qui, ou uniquement des expéditeurs autorisés, et d'envoyer vers des appareils réglés sur **Tout le monde**.

En revanche, un iPhone réglé sur **Contacts uniquement** ne verra pas la machine : Apple n'affiche et n'accepte que les appareils présentant une identité AirDrop **signée par Apple**, dont l'Apple ID figure dans les contacts. Ce n'est pas une limite du plugin mais celle du protocole ; il n'existe aucun moyen de « déclarer » une machine Linux comme contact sans une telle identité.

Deux options :

- **le plus simple** : laisser l'iPhone sur « Tout le monde pendant 10 minutes » le temps de l'échange ;
- **identité Apple** : extraire d'un Mac connecté à ton compte Apple le certificat AirDrop, sa clé privée et l'enregistrement de validation (`~/.omdrop/keys/certificate.pem`, `key.pem`, `validation_record.cms`), puis les importer. omdrop sait les utiliser (fichiers ou 1Password) mais ne les obtient pas à ta place ; l'extraction est invasive (SIP désactivé, Frida sur `sharingd`) et réservée à un Mac que tu contrôles.

Dans l'autre sens, tu peux restreindre **qui peut t'envoyer** des fichiers :

```bash
omdrop senders add ton-apple-id@icloud.com   # Apple ID de l'iPhone
omdrop visibility contacts
```

Seuls les appareils de cette liste voient la machine et peuvent y déposer des fichiers ; tout le reste est refusé avant lecture des données.

## Ligne de commande et IPC

Le daemon est pilotable via Noctalia :

```text
noctalia msg plugin gilles/airdrop:daemon all refresh
noctalia msg plugin gilles/airdrop:daemon all toggle
noctalia msg plugin gilles/airdrop:daemon all on
noctalia msg plugin gilles/airdrop:daemon all off
noctalia msg plugin gilles/airdrop:daemon all send
noctalia msg plugin gilles/airdrop:daemon all drop "/chemin/fichier1
/chemin/fichier2"
```

L'événement `drop` accepte une liste de chemins séparés par des retours à la ligne ; c'est ce qu'utilise le menu contextuel.

## Architecture

Le **service d'arrière-plan** (`service.luau`) est le seul composant à exécuter des commandes `omdrop`. Il interroge `omdrop status`, détermine l'état (actif, temps restant, envoi, résultat, erreur) et le publie via le canal d'état partagé Noctalia.

Les composants d'interface — widget de barre (`widget.luau`), panneau (`panel.luau`) et tuile du centre de contrôle (`shortcut.luau`) — lisent cet état et envoient leurs actions au daemon.

Les scripts Bash fournissent les opérations concrètes :

| Script | Rôle |
|---|---|
| `scripts/airdrop-ctl.sh` | Activation / désactivation sous verrou : réseau → `omdrop` → répondeur mDNS → surveillance des réceptions, avec écriture de `ctl.state`. |
| `scripts/airdrop-send.sh` | Sélection, fenêtre de découverte si besoin, `omdrop send`, journal et notifications, avec écriture de `send.state`. |
| `scripts/airdrop-menu-send.sh` | Entrée du menu contextuel, passe par le daemon. |
| `scripts/airdrop-open-watch.sh` | Suit le journal du récepteur et ouvre les fichiers reçus ; un lien reçu est ouvert (ou proposé, si `open_links` est décoché). |
| `scripts/airdrop-open-link.sh` | Ouvre le lien web d'un fichier `.url` / `.webloc` : `http(s)` uniquement, `xdg-open` avec repli `gio`. Aussi enregistré comme handler système des deux types. |
| `scripts/airdrop-status.sh` | Passe-plat de `omdrop status --json`. |
| `scripts/airdrop-network.sh` | Bascule Wi-Fi / Ethernet par métrique de route, vérifiée sur la route par défaut réelle (`reset` remet les métriques automatiques). |
| `scripts/airdrop-dir.sh` | Résout et applique le dossier de réception (`xdg-user-dir DOWNLOAD` par défaut). |

```text
.
├── plugin.toml
├── service.luau          # daemon : état partagé, IPC, omdrop
├── widget.luau           # icône de barre
├── panel.luau            # panneau style Apple
├── shortcut.luau         # tuile du centre de contrôle
├── scripts/              # opérations concrètes (bash)
├── translations/         # fr / en
├── docs/
│   └── apercu.png        # capture du panneau
├── packaging/
│   ├── 49-airdrop.rules  # règle polkit (uniquement /usr/lib/omdrop/*)
│   └── airdrop-mdns-ctl  # helper root étroit pour le répondeur mDNS
├── install.sh
├── uninstall.sh
├── LICENSE
├── README.md             # version anglaise
└── README.fr.md          # ce fichier
```

## Dépannage

- **Le plugin n'apparaît pas** : vérifier la configuration Noctalia.

  ```bash
  noctalia config validate
  noctalia msg plugins list | grep airdrop
  ```

- **L'état ne se met pas à jour** : inspecter la sortie brute d'omdrop.

  ```bash
  ~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-status.sh --raw
  ```

- **L'entrée « Envoyer par AirDrop » n'apparaît pas** : vérifier le fichier et rafraîchir le cache KIO.

  ```bash
  ls ~/.local/share/kio/servicemenus/airdrop-noctalia.desktop
  kbuildsycoca6 --noincremental
  ```

- **Un fichier reçu ne s'ouvre pas** :

  ```bash
  ~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-open-watch.sh --replay
  tail -20 ~/.cache/airdrop-widget.log
  ```

- **L'appareil Apple ne voit pas la machine** : vérifier la règle `ufw`, le répondeur mDNS et le mode de visibilité.

  ```bash
  sudo ufw status | grep awdl0
  pgrep -af awdl-mdns-respond.py
  omdrop status --json
  ```

- **Demandes de mot de passe** : la règle polkit n'est pas installée.

  ```bash
  sudo install -m 644 packaging/49-airdrop.rules /etc/polkit-1/rules.d/
  ```

- **Logs** :
  - Noctalia : `~/.cache/noctalia/noctalia.log`
  - Scripts AirDrop (réseau, envois, ouvertures) : `~/.cache/airdrop-widget.log`
  - Répondeur mDNS : `~/.cache/airdrop-responder.log`

## Sécurité

- **Règle polkit** (`packaging/49-airdrop.rules`) : elle autorise les membres du groupe `wheel` à lancer sans mot de passe uniquement les exécutables root-owned sous `/usr/lib/omdrop/` via `pkexec` (en pratique le helper dédié `airdrop-mdns-ctl`), plus les actions D-Bus d'omdrop existantes. Les anciennes versions autorisaient aussi `python3`, `setsid`, `pkill` et `ufw`, ce qui équivalait à une escalade root triviale ; ces entrées ont été retirées. Elle est installée seulement avec `./install.sh --polkit` (ou manuellement) et peut être retirée avec `./uninstall.sh --polkit`.
- **Identité auto-signée** : les clés privées AirDrop restent dans `~/.omdrop/keys` (mode 600). Ne les partage jamais dans un rapport de bug.
- **Ouverture automatique** : les fichiers ordinaires sont ouverts, et les liens `.url` / `.webloc` s'ouvrent dans le navigateur à leur arrivée (`open_links`, actif par défaut). Le décocher pour recevoir plutôt une notification avec un bouton **Ouvrir**. Dans les deux cas, seules les URL `http(s)` sont ouvertes, et après lecture des 64 premiers Kio du fichier — tout le reste est refusé avec une notification.
- **Réseau** : la bascule ne modifie que la métrique de route IPv4 des connexions NetworkManager ; aucune connexion n'est coupée.

## Désinstallation

```bash
./uninstall.sh           # retire le plugin et les menus
./uninstall.sh --polkit  # retire aussi la règle polkit
```

## Crédits

- [omdrop](https://github.com/netmojo-systems/omdrop-plugin) — implémentation AirDrop/AWDL pour Linux, et ses backends [omdrop-awdl](https://github.com/netmojo-systems/omdrop-awdl) / [omdrop-owl](https://github.com/t4t5/owly).
- [Noctalia Shell](https://noctalia.dev) — barre et API de plugins.
- L'interface reprend les codes visuels d'AirDrop d'Apple à des fins d'ergonomie ; ce projet n'est ni affilié ni approuvé par Apple.

## Licence

[MIT](LICENSE) © 2026 guepard105
