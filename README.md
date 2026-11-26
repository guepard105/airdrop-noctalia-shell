# AirDrop

Plugin [Noctalia Shell](https://noctalia.dev) v5 permettant de piloter **omdrop** (implémentation AirDrop/AWDL pour Linux) depuis la barre, avec une interface inspirée d’Apple.

`Licence : MIT` · `Plateforme : Linux / Wayland` · `Noctalia : v5.6+` · `Version : 1.1.0`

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
- **Tuile du centre de contrôle** : bascule activé/désactivé avec temps restant.
- **Service d’arrière-plan (daemon)** : seul exécutant des commandes `omdrop`. Il interroge `omdrop status` et publie l’état (actif, temps restant, envoi, résultat, erreur) aux autres composants via le canal d’état partagé Noctalia.
- **Scripts Bash** :
  - `scripts/airdrop-ctl.sh` : activation / désactivation.
  - `scripts/airdrop-send.sh` : sélection du fichier, `omdrop send`, journalisation dans `~/.cache/airdrop-widget.log` et notifications `notify-send`.
  - `scripts/airdrop-status.sh` : analyse de `omdrop status` et sortie JSON sur une ligne.

## Prérequis

- CachyOS / Arch Linux avec Hyprland (Wayland).
- Noctalia Shell v5.6 ou supérieur, avec `plugin_api` 53.
- **omdrop** (binaire attendu dans `~/.local/bin`), implémentation AirDrop/AWDL pour Linux.
- **zenity** (sélecteur de fichiers), **kdialog** ou **yad** comme alternative.
- **notify-send** (fourni par `libnotify`) pour les notifications.

Sous Arch / CachyOS, installer les dépendances système avec :

```bash
sudo pacman -S zenity libnotify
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
```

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
