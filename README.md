# Strongest WiFi Auto Switch

[English](#english) · [Français](#français)

## English

A Windows program that automatically connects the PC to the saved Wi-Fi network with the strongest signal.

Former names: "WiFi - Meilleur signal" and "Installer Wifi Meilleur Signal". The scheduled task and the installation folder keep their original names so that updates replace older versions.

Windows picks a network by profile priority, not by signal strength. This program regularly compares the saved networks and switches to the strongest one.

The installer, its messages and the log are in French.

### Installation

1. Download `Strongest_WiFi_Auto_Switch_Setup.exe` from the [Releases](../../releases/latest).
2. Double-click it and accept the administrator prompt.

The executable is not signed, so Windows shows "Unknown publisher".

The installation applies to the whole PC:

- files go to `%ProgramFiles%\WiFiMeilleurSignal`, which only an administrator can modify;
- a scheduled task named "WiFi - Meilleur signal" starts with Windows, under the System account;
- `autoSwitch` (Windows' own switching by priority order) is turned off on the saved Wi-Fi profiles.

No Wi-Fi password is read, and the program sends no data.

### How it works

- Networks added after the installation are included automatically.
- It switches when a network is at least 8 signal points stronger, confirmed by 2 measurements.
- It asks Windows for a new Wi-Fi scan every 30 seconds, and before each switch.
- If the connection fails, it tries the next network and ignores the one that refused for 5 minutes.
- A network you choose manually is kept for as long as it stays connected.
- After a manual disconnection, the program waits until you choose a network yourself.
- After a restart, if Windows reconnected by itself, automatic selection resumes.
- An open network (no password) is chosen only if no saved protected network is usable.
- If it stops because of an error, Windows restarts it within 5 minutes.
- It pauses while the mobile hotspot is on.

### Settings

File `%ProgramFiles%\WiFiMeilleurSignal\configuration.json`, read when the program starts. Updates keep this file from version 1.3 onwards.

| Setting | Default | Purpose |
|---|---|---|
| `InterfaceName` | empty | Wi-Fi adapter to use (empty: the first one found) |
| `ScanIntervalSeconds` | 10 | Time between two connection checks |
| `RequiredAdvantagePercent` | 8 | Signal difference required to switch |
| `StableMeasurements` | 2 | Number of consecutive measurements before switching |
| `ProfileRefreshSeconds` | 10 | Time between two reads of the saved profiles |
| `CooldownSeconds` | 30 | Wait after a switch |
| `FreshScanSeconds` | 30 | Time between two Wi-Fi scans while the connection is stable |
| `ConnectTimeoutSeconds` | 20 | Time before a connection attempt is considered failed |
| `FailedNetworkRetrySeconds` | 300 | How long a network that refused the connection is ignored |
| `ManualSelectionHoldSeconds` | 0 | How long a manually chosen network is kept (0: as long as it stays connected) |
| `PauseWhenHotspotIsOn` | true | Pause while the mobile hotspot is on |
| `AllowOpenNetworks` | false | Allows leaving a protected network for a stronger open one |

An invalid setting is replaced by its default value, and the log reports it.

Log: `%ProgramFiles%\WiFiMeilleurSignal\Data\wifi_meilleur_signal.log`. If this file cannot be written, the program keeps running and reports it in the Windows "Application" event log.

### Known limitations

- The strongest signal is not always the fastest network. Internet access is not checked.
- Each network change causes a short interruption.
- The program understands `netsh` output in French and English only.

### Uninstalling

Settings > Apps > Strongest WiFi Auto Switch. Networks and their passwords are kept. `autoSwitch` stays off, even if it was on before the installation.

### Building

```powershell
powershell -ExecutionPolicy Bypass -File .\construire_installeur_exe.ps1
```

The script uses the C# compiler included with the Windows .NET Framework.

### Tests

`tests\tests_controleur.ps1` checks the selection logic with simulated networks, without touching the PC's connections.

### License

[MIT](LICENSE)

---

## Français

Programme Windows qui connecte automatiquement le PC au réseau Wi-Fi enregistré dont le signal est le plus fort.

Anciens noms : « WiFi - Meilleur signal » et « Installer Wifi Meilleur Signal ». La tâche planifiée et le dossier d'installation gardent leur nom d'origine, pour que les mises à jour remplacent les anciennes versions.

Windows choisit un réseau selon l'ordre de priorité des profils, pas selon la puissance du signal. Ce programme compare régulièrement les réseaux enregistrés et bascule vers le plus fort.

### Installation

1. Télécharger `Strongest_WiFi_Auto_Switch_Setup.exe` dans les [Releases](../../releases/latest).
2. Double-cliquer dessus et accepter la demande de droits administrateur.

L'exécutable n'est pas signé : Windows affiche « éditeur inconnu ».

L'installation concerne tout le PC :

- les fichiers vont dans `%ProgramFiles%\WiFiMeilleurSignal`, modifiable seulement par un administrateur ;
- une tâche planifiée « WiFi - Meilleur signal » démarre avec Windows, sous le compte Système ;
- `autoSwitch` (le basculement de Windows par ordre de priorité) est désactivé sur les profils Wi-Fi enregistrés.

Aucun mot de passe Wi-Fi n'est lu, et le programme n'envoie aucune donnée.

### Fonctionnement

- Les réseaux ajoutés après l'installation sont pris en compte automatiquement.
- Il bascule quand un réseau a au moins 8 points de signal de plus, confirmés par 2 mesures.
- Il demande à Windows une nouvelle recherche Wi-Fi toutes les 30 secondes, et avant chaque bascule.
- Si la connexion échoue, il essaie le réseau suivant et ignore pendant 5 minutes celui qui a refusé.
- Un réseau choisi à la main est conservé tant qu'il reste connecté.
- Après une déconnexion manuelle, le programme attend que l'utilisateur choisisse lui-même un réseau.
- Après un redémarrage, si Windows s'est reconnecté tout seul, le choix automatique reprend.
- Un réseau ouvert (sans mot de passe) n'est choisi que si aucun réseau protégé enregistré n'est utilisable.
- S'il s'arrête à cause d'une erreur, Windows le relance dans les 5 minutes.
- Il se met en pause quand le partage de connexion mobile est actif.

### Réglages

Fichier `%ProgramFiles%\WiFiMeilleurSignal\configuration.json`, lu au démarrage du programme. Une mise à jour conserve ce fichier à partir de la version 1.3.

| Réglage | Défaut | Rôle |
|---|---|---|
| `InterfaceName` | vide | Carte Wi-Fi à utiliser (vide : la première trouvée) |
| `ScanIntervalSeconds` | 10 | Délai entre deux contrôles de la connexion |
| `RequiredAdvantagePercent` | 8 | Écart de signal nécessaire pour basculer |
| `StableMeasurements` | 2 | Nombre de mesures consécutives avant de basculer |
| `ProfileRefreshSeconds` | 10 | Délai entre deux lectures des profils enregistrés |
| `CooldownSeconds` | 30 | Attente après un basculement |
| `FreshScanSeconds` | 30 | Délai entre deux recherches Wi-Fi quand la connexion est stable |
| `ConnectTimeoutSeconds` | 20 | Délai avant de considérer qu'une connexion a échoué |
| `FailedNetworkRetrySeconds` | 300 | Durée pendant laquelle un réseau qui a refusé la connexion est ignoré |
| `ManualSelectionHoldSeconds` | 0 | Durée de conservation d'un réseau choisi à la main (0 : tant qu'il reste connecté) |
| `PauseWhenHotspotIsOn` | true | Pause pendant le partage de connexion mobile |
| `AllowOpenNetworks` | false | Autorise à quitter un réseau protégé pour un réseau ouvert plus fort |

Un réglage invalide est remplacé par sa valeur par défaut, et le journal le signale.

Journal : `%ProgramFiles%\WiFiMeilleurSignal\Data\wifi_meilleur_signal.log`. Si ce fichier ne peut pas être écrit, le programme continue et le signale dans le journal « Application » de Windows.

### Limites connues

- Le signal le plus fort n'est pas toujours le réseau le plus rapide. L'accès à Internet n'est pas vérifié.
- Chaque changement de réseau provoque une courte coupure.
- Le programme reconnaît les textes de `netsh` en français et en anglais.

### Désinstallation

Paramètres > Applications > Strongest WiFi Auto Switch. Les réseaux et leurs mots de passe sont conservés. `autoSwitch` reste désactivé, même s'il était activé avant l'installation.

### Compilation

```powershell
powershell -ExecutionPolicy Bypass -File .\construire_installeur_exe.ps1
```

Le script utilise le compilateur C# fourni avec le .NET Framework de Windows.

### Essais

`tests\tests_controleur.ps1` vérifie la logique de choix avec des réseaux simulés, sans toucher aux connexions du PC.

### Licence

[MIT](LICENSE)
