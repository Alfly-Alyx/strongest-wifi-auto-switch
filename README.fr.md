# Strongest WiFi Auto Switch

[English](README.md)

Programme Windows qui connecte automatiquement le PC au réseau Wi-Fi enregistré dont le signal est le plus fort.

Anciens noms : « WiFi - Meilleur signal » et « Installer Wifi Meilleur Signal ». La tâche planifiée et le dossier d'installation gardent leur nom d'origine, pour que les mises à jour remplacent les anciennes versions.

Windows choisit un réseau selon l'ordre de priorité des profils, pas selon la puissance du signal. Ce programme compare régulièrement les réseaux enregistrés et bascule vers le plus fort.

## Installation

1. Télécharger `Strongest_WiFi_Auto_Switch_Setup.exe` dans les [Releases](../../releases/latest).
2. Double-cliquer dessus et accepter la demande de droits administrateur.

L'exécutable n'est pas signé : Windows affiche « éditeur inconnu ».

L'installation concerne tout le PC :

- les fichiers vont dans `%ProgramFiles%\WiFiMeilleurSignal`, modifiable seulement par un administrateur ;
- une tâche planifiée « WiFi - Meilleur signal » démarre avec Windows, sous le compte Système ;
- `autoSwitch` (le basculement de Windows par ordre de priorité) est désactivé sur les profils Wi-Fi enregistrés.

Aucun mot de passe Wi-Fi n'est lu, et le programme n'envoie aucune donnée.

## Fonctionnement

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

## Réglages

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

## Limites connues

- Le signal le plus fort n'est pas toujours le réseau le plus rapide. L'accès à Internet n'est pas vérifié.
- Chaque changement de réseau provoque une courte coupure.
- Le programme reconnaît les textes de `netsh` en français et en anglais.

## Désinstallation

Paramètres > Applications > Strongest WiFi Auto Switch. Les réseaux et leurs mots de passe sont conservés. `autoSwitch` reste désactivé, même s'il était activé avant l'installation.

## Compilation

```powershell
powershell -ExecutionPolicy Bypass -File .\construire_installeur_exe.ps1
```

Le script utilise le compilateur C# fourni avec le .NET Framework de Windows.

## Essais

`tests\tests_controleur.ps1` vérifie la logique de choix avec des réseaux simulés, sans toucher aux connexions du PC.

## Licence

[MIT](LICENSE)