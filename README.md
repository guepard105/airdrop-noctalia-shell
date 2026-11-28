# AirDrop

Plugin [Noctalia Shell](https://noctalia.dev) v5 permettant de piloter **omdrop** (implémentation AirDrop/AWDL pour Linux) depuis la barre, avec une interface inspirée d’Apple.

`Licence : MIT` · `Plateforme : Linux / Wayland` · `Noctalia : v5.6+` · `Version : 1.3.0`

## Aperçu et fonctionnalités

- **Widget de barre** avec icône « radar » : bleue (`#0a84ff`) lorsque AirDrop est actif, couleur du thème sinon.
  - Temps restant affiché à côté de l’icône (option).
  - Clic gauche : ouverture du popover ; clic droit : bascule activé/désactivé.
  - Infobulle d’état.
- **Popover style Apple** :
  - Gros carré arrondi bleu (`#0a84ff`) à l’état actif, gris (`#3a3a3c`) à l’état inactif.
  - Titre « AirDrop activé » / « AirDrop désactivé » et sous-titre « Visible pendant m:ss ».
  - Bascule « Visible par les appareils proches ».
  - Bouton « Envoyer un fichier » avec sélecteur `zenity`, `kdialog` ou `yad`.
  - Message de résultat : « Envoyé ✓ » ou « Échec ».
- **Menu contextuel « Envoyer par AirDrop »** : clic droit sur un ou plusieurs fichiers dans Dolphin ou Nautilus → envoi immédiat. Aucune fenêtre à ouvrir au préalable : le plugin ouvre une fenêtre de découverte le temps de l’envoi, puis la referme.
- **Ouverture automatique des fichiers reçus** : dès qu’un fichier arrive, il est ouvert avec l’application par défaut (et une notification rappelle son nom). Les raccourcis `.url` / `.webloc` ne sont jamais ouverts seuls (risque de phishing) : ils sont seulement annoncés.
- **Bascule réseau automatique** : Wi-Fi prioritaire dès qu’AirDrop est actif ou qu’un envoi démarre ; retour à l’Ethernet dès qu’AirDrop est désactivé (ou à l’expiration de la fenêtre). Le Wi-Fi n’est jamais coupé (AWDL en a besoin), seule la métrique de route IPv4 change, sans coupure réseau.
- **Réception visible par l’iPhone** : le plugin ouvre la règle `ufw` sur `awdl0` et lance le répondeur mDNS AWDL (`awdl-mdns-respond.py`) pour que l’iPhone puisse résoudre `cachyos-omen-awdl.local` et afficher la machine.
- **Tuile du centre de contrôle** : bascule activé/désactivé avec temps restant.
- **Service d’arrière-plan (daemon)** : seul exécutant des commandes `omdrop`. Il interroge `omdrop status` et publie l’état (actif, temps restant, envoi, résultat, erreur) aux autres composants via le canal d’état partagé Noctalia.
- **Scripts** :
  - `scripts/airdrop-ctl.sh` : activation / désactivation (ordre réseau → `omdrop` → répondeur mDNS → surveillance des réceptions).
  - `scripts/airdrop-send.sh` : sélection du fichier, ouverture d’une fenêtre si besoin, `omdrop send`, journalisation dans `~/.cache/airdrop-widget.log` et notifications `notify-send`.
  - `scripts/airdrop-menu-send.sh` : entrée du menu contextuel (Dolphin / Nautilus), passe par le daemon.
  - `scripts/airdrop-open-watch.sh` : suit le journal du récepteur et ouvre les fichiers reçus.
  - `scripts/airdrop-status.sh` : analyse de `omdrop status` et sortie JSON sur une ligne.
  - `scripts/airdrop-network.sh` : bascule Wi-Fi / Ethernet par métrique de route.

## Prérequis

- CachyOS / Arch Linux avec Hyprland (Wayland) ou tout autre environnement Wayland.
- Noctalia Shell v5.6 ou supérieur, avec `plugin_api` 53.
- **omdrop** (binaire attendu dans `~/.local/bin`), implémentation AirDrop/AWDL pour Linux.
- **zenity** (sélecteur de fichiers), **kdialog** ou **yad** comme alternative.
- **notify-send** (fourni par `libnotify`) pour les notifications.
- Un gestionnaire de fichiers pris en charge pour le menu contextuel : **Dolphin** (KIO) ou **Nautilus**.

Sous Arch / CachyOS, installer les dépendances système avec :

```bash
sudo pacman -S zenity libnotify
```

Pour la réception, la règle de pare-feu doit autoriser `awdl0` (une seule fois) :

```bash
sudo ufw allow in on awdl0 comment "AirDrop AWDL"
```

Pour que la radio AWDL, le répondeur mDNS et le pare-feu puissent être pilotés sans demande de mot de passe (indispensable pour la bascule automatique), installer la règle polkit fournie :

```bash
sudo install -m 644 packaging/49-airdrop.rules /etc/polkit-1/rules.d/
```

## Installation

Depuis le répertoire du dépôt :

```bash
./install.sh
noctalia msg plugins enable gilles/airdrop
```

`install.sh` copie le plugin dans `${XDG_DATA_HOME:-~/.local/share}/noctalia/plugins/airdrop` et vérifie les dépendances. La commande `noctalia msg` active ensuite le plugin identifié `gilles/airdrop`.

## Utilisation

### Widget de barre

Ajouter le widget « AirDrop » via le sélecteur de widgets de la barre.

- Clic gauche : ouverture du popover.
- Clic droit : bascule activé / désactivé.
- L’infobulle indique l’état courant ; le temps restant peut être affiché à côté de l’icône.

### Popover

Le popover affiche l’état d’activation, le temps de visibilité restant, la bascule « Visible par les appareils proches » et le bouton « Envoyer un fichier ». Ce bouton ouvre un sélecteur (`zenity`, `kdialog` ou `yad`) puis lance l’envoi via `omdrop send`. Le résultat s’affiche dans le popover (« Envoyé ✓ » ou « Échec »).

### Menu contextuel « Envoyer par AirDrop »

L’API plugin de Noctalia ne reçoit pas les fichiers venus d’un gestionnaire de fichiers externe (elle ne gère que le glisser-déposer interne). L’envoi se fait donc par le menu contextuel :

1. sélectionner un ou plusieurs fichiers dans Dolphin ou Nautilus ;
2. clic droit → **Envoyer par AirDrop** (Nautilus : *Scripts → Envoyer par AirDrop*) ;
3. le plugin ouvre une fenêtre de découverte si nécessaire, bascule en Wi-Fi et lance l’envoi ; la fenêtre est refermée ensuite si elle n’était pas déjà ouverte.

`install.sh` installe les deux entrées :

- Dolphin : `~/.local/share/kio/servicemenus/gilles-airdrop.desktop` ;
- Nautilus : `~/.local/share/nautilus/scripts/Envoyer par AirDrop`.

### Ouverture des fichiers reçus

Pendant une fenêtre de réception, `airdrop-open-watch.sh` suit le journal de `airdrop-receiver.service`. Chaque fichier stocké est ouvert avec l’application par défaut et annoncé par une notification. Les raccourcis `.url` / `.webloc` ne sont volontairement pas ouverts automatiquement.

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

La bascule utilise `nmcli device reapply` : elle ne coupe ni le Wi-Fi (nécessaire à AWDL) ni la connexion active. Le retour à l’Ethernet se fait aussi à l’expiration de la fenêtre de réception.

### Réception (iPhone)

Pour que l’iPhone voie la machine, deux conditions doivent être réunies :

1. le pare-feu autorise `awdl0` (`sudo ufw allow in on awdl0`) ;
2. le répondeur mDNS AWDL tourne (`/usr/lib/omdrop/awdl-mdns-respond.py`), lancé et arrêté automatiquement par `airdrop-ctl.sh`.

Sans le répondeur, l’iPhone reçoit bien l’annonce `_airdrop._tcp` mais ne peut pas résoudre `cachyos-omen-awdl.local` : l’appareil n’apparaît pas. Une identité auto-signée peut aussi placer la machine dans « Autres appareils » plutôt que dans la rangée des contacts.

### Centre de contrôle

Ajouter la tuile AirDrop dans le centre de contrôle pour disposer d’une bascule activé / désactivé avec temps restant.

### IPC / ligne de commande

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

L’événement `drop` accepte une liste de chemins séparés par des retours à la ligne ; c’est ce qu’utilise le menu contextuel.

## Réglages

Les réglages se trouvent dans **Paramètres → Plugins → AirDrop** :

| Réglage | Description |
|---|---|
| Appareil cible (`target`) | Appareil optionnel passé à `omdrop send`. |
| Intervalle de rafraîchissement | De 2 à 60 secondes. |
| Icône (`glyph`) | Glyphe utilisé pour l’icône du widget. |
| Afficher le temps restant | Option d’affichage du temps restant dans le widget. |

## Architecture

Le **service d’arrière-plan** (`service.luau`) est le seul composant à exécuter des commandes `omdrop`. Il interroge `omdrop status`, détermine l’état (actif, temps restant, envoi, résultat, erreur) et le publie via le canal d’état partagé Noctalia.

Les composants d’interface — widget de barre (`widget.luau`), panneau (`panel.luau`) et raccourci / tuile du centre de contrôle (`shortcut.luau`) — lisent cet état et envoient leurs actions au daemon. Les scripts Bash (`scripts/*.sh`) fournissent les opérations concrètes : bascule, sélection et envoi de fichier, et analyse de `omdrop status` en JSON.

## Dépannage

- **Le plugin n’apparaît pas** : vérifier la configuration avec :

  ```bash
  noctalia config validate
  ```

- **L’état ne se met pas à jour** : inspecter la sortie brute d’omdrop :

  ```bash
  ~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-status.sh --raw
  ```

- **Logs** :
  - Noctalia : `~/.cache/noctalia/noctalia.log`
  - Scripts AirDrop (réseau, envois, ouvertures) : `~/.cache/airdrop-widget.log`
  - Répondeur mDNS : `~/.cache/airdrop-responder.log`

- **L’entrée « Envoyer par AirDrop » n’apparaît pas** : vérifier que le fichier est installé et rafraîchir le cache KIO :

  ```bash
  ls ~/.local/share/kio/servicemenus/gilles-airdrop.desktop
  kbuildsycoca6 --noincremental
  ```

- **Un fichier reçu ne s’ouvre pas** : lancer la vérification et consulter le journal :

  ```bash
  ~/.local/share/noctalia/plugins/airdrop/scripts/airdrop-open-watch.sh --replay
  tail -20 ~/.cache/airdrop-widget.log
  ```

## Structure du projet

```text
.
├── plugin.toml
├── service.luau
├── widget.luau
├── panel.luau
├── shortcut.luau
├── scripts/
│   ├── airdrop-ctl.sh
│   ├── airdrop-menu-send.sh
│   ├── airdrop-network.sh
│   ├── airdrop-open-watch.sh
│   ├── airdrop-send.sh
│   └── airdrop-status.sh
├── translations/
│   ├── en.json
│   └── fr.json
├── packaging/
│   └── 49-airdrop.rules
├── install.sh
└── README.md
```

## Licence

MIT.
