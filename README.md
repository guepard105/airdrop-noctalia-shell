# AirDrop

Plugin [Noctalia Shell](https://noctalia.dev) v5 permettant de piloter **omdrop** (implémentation AirDrop/AWDL pour Linux) depuis la barre, avec une interface inspirée d’Apple.

`Licence : MIT` · `Plateforme : Linux / Wayland` · `Noctalia : v5.6+` · `Version : 1.2.0`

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
- **Pastille de dépôt (glisser-déposer)** : quand AirDrop est actif, une petite pastille « Déposer un fichier ici » apparaît sous l’icône de barre. Glisser un ou plusieurs fichiers depuis Dolphin/Nautilus dessus lance l’envoi immédiatement (le popover s’ouvre au clic).
- **Bascule réseau automatique** : Wi-Fi prioritaire dès qu’AirDrop est actif ou qu’un envoi démarre ; retour à l’Ethernet dès qu’AirDrop est désactivé (ou à l’expiration de la fenêtre). Le Wi-Fi n’est jamais coupé (AWDL en a besoin), seule la métrique de route IPv4 change, sans coupure réseau.
- **Réception visible par l’iPhone** : le plugin ouvre la règle `ufw` sur `awdl0` et lance le répondeur mDNS AWDL (`awdl-mdns-respond.py`) pour que l’iPhone puisse résoudre `cachyos-omen-awdl.local` et afficher la machine.
- **Tuile du centre de contrôle** : bascule activé/désactivé avec temps restant.
- **Service d’arrière-plan (daemon)** : seul exécutant des commandes `omdrop`. Il interroge `omdrop status` et publie l’état (actif, temps restant, envoi, résultat, erreur) aux autres composants via le canal d’état partagé Noctalia.
- **Scripts** :
  - `scripts/airdrop-ctl.sh` : activation / désactivation (ordre réseau → `omdrop` → répondeur mDNS → pastille).
  - `scripts/airdrop-send.sh` : sélection du fichier, `omdrop send`, journalisation dans `~/.cache/airdrop-widget.log` et notifications `notify-send`.
  - `scripts/airdrop-status.sh` : analyse de `omdrop status` et sortie JSON sur une ligne.
  - `scripts/airdrop-network.sh` : bascule Wi-Fi / Ethernet par métrique de route.
  - `scripts/airdrop-droppad.py` : pastille layer-shell qui accepte les fichiers déposés.

## Prérequis

- CachyOS / Arch Linux avec Hyprland (Wayland) ou un compositeur supportant `wlr-layer-shell`.
- Noctalia Shell v5.6 ou supérieur, avec `plugin_api` 53.
- **omdrop** (binaire attendu dans `~/.local/bin`), implémentation AirDrop/AWDL pour Linux.
- **zenity** (sélecteur de fichiers), **kdialog** ou **yad** comme alternative.
- **notify-send** (fourni par `libnotify`) pour les notifications.
- **gtk-layer-shell** et **python-gobject** pour la pastille de dépôt.

Sous Arch / CachyOS, installer les dépendances système avec :

```bash
sudo pacman -S zenity libnotify gtk-layer-shell python-gobject
```

Pour la réception, la règle de pare-feu doit autoriser `awdl0` (une seule fois) :

```bash
sudo ufw allow in on awdl0 comment "AirDrop AWDL"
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

### Pastille de dépôt (glisser-déposer)

L’API plugin de Noctalia ne reçoit pas les fichiers venus d’un gestionnaire de fichiers externe (elle ne gère que le glisser-déposer interne). Le plugin fournit donc une **pastille layer-shell** ancrée sous l’icône AirDrop, visible tant qu’AirDrop est actif :

- glisser un ou plusieurs fichiers dessus : ils sont envoyés aussitôt (vers l’appareil cible configuré, sinon `omdrop send` propose le choix de l’appareil) ;
- la pastille se met en surbrillance pendant le survol ;
- un clic ouvre le popover.

Position par défaut : 44 px du haut, 12 px de la droite. Réglable par variable d’environnement lue par `airdrop-ctl.sh` :

```bash
AIRDROP_PAD_TOP=52 AIRDROP_PAD_RIGHT=16 ./install.sh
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

L’événement `drop` accepte une liste de chemins séparés par des retours à la ligne ; c’est ce qu’utilise la pastille de dépôt.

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
  - Scripts AirDrop : `~/.cache/airdrop-widget.log`
  - Répondeur mDNS / pastille : `~/.cache/airdrop-responder.log`

- **La pastille n’apparaît pas** : vérifier `gtk-layer-shell` et que le compositeur supporte `wlr-layer-shell` :

  ```bash
  python3 -c "import gi; gi.require_version('GtkLayerShell','0.1'); from gi.repository import GtkLayerShell"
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
│   ├── airdrop-network.sh
│   ├── airdrop-droppad.py
│   ├── airdrop-send.sh
│   └── airdrop-status.sh
├── translations/
│   ├── en.json
│   └── fr.json
├── install.sh
└── README.md
```

## Licence

MIT.
