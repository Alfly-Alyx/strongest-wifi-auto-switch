# Installer Wifi Meilleur Signal

Programme Windows qui connecte automatiquement le PC au réseau Wi-Fi enregistré dont le signal est le plus fort.

Windows choisit un réseau selon l'ordre de priorité des profils, pas selon la puissance du signal. Ce programme compare les réseaux enregistrés toutes les 10 secondes et bascule vers le plus fort.

## Installation

1. Télécharger `Installer_Wifi_Meilleur_Signal.exe` dans les [Releases](../../releases/latest).
2. Double-cliquer dessus et accepter la demande de droits administrateur.

L'exécutable n'est pas signé : Windows affiche « éditeur inconnu ».

L'installation concerne tout le PC :

- les fichiers vont dans `%ProgramData%\WiFiMeilleurSignal` ;
- une tâche planifiée « WiFi - Meilleur signal » démarre avec Windows, sous le compte Système ;
- `autoSwitch` (le basculement de Windows par ordre de priorité) est désactivé sur les profils Wi-Fi enregistrés.

Aucun mot de passe Wi-Fi n'est lu, et le programme n'envoie aucune donnée.

## Fonctionnement

- Les réseaux ajoutés après l'installation sont pris en compte automatiquement.
- Après une déconnexion manuelle, le programme attend que l'utilisateur choisisse lui-même un réseau.
- Il se met en pause quand le partage de connexion mobile est actif.

## Réglages

Fichier `%ProgramData%\WiFiMeilleurSignal\configuration.json`, lu au démarrage du programme :

| Réglage | Défaut | Rôle |
|---|---|---|
| `InterfaceName` | vide | Carte Wi-Fi à utiliser (vide : la première trouvée) |
| `ScanIntervalSeconds` | 10 | Délai entre deux mesures |
| `RequiredAdvantagePercent` | 1 | Écart de signal nécessaire pour basculer |
| `StableMeasurements` | 1 | Nombre de mesures consécutives avant de basculer |
| `ProfileRefreshSeconds` | 10 | Délai entre deux lectures des profils enregistrés |
| `CooldownSeconds` | 10 | Attente après un basculement |
| `ManualSelectionHoldSeconds` | 60 | Durée pendant laquelle un réseau choisi après une déconnexion manuelle est conservé |
| `PauseWhenHotspotIsOn` | true | Pause pendant le partage de connexion mobile |

Journal : `%ProgramData%\WiFiMeilleurSignal\Data\wifi_meilleur_signal.log`

## Limites connues

- Avec l'écart par défaut de 1 point, deux réseaux de puissance proche peuvent provoquer des changements répétés, avec une courte coupure à chaque fois. Augmenter `RequiredAdvantagePercent` et `StableMeasurements` les réduit.
- Le signal le plus fort n'est pas toujours le réseau le plus rapide. L'accès à Internet n'est pas vérifié.
- Si l'utilisateur passe directement d'un réseau à un autre, sans se déconnecter, le programme peut revenir au plus fort dès la mesure suivante.
- Si la connexion au réseau le plus fort échoue, le suivant n'est pas essayé.
- Les mesures viennent de `netsh`, qui lit la dernière liste de réseaux connue de Windows sans lancer de nouvelle recherche.
- Le programme reconnaît les textes de `netsh` en français et en anglais.

## Désinstallation

Paramètres > Applications > Installer Wifi Meilleur Signal. Les réseaux et leurs mots de passe sont conservés. `autoSwitch` reste désactivé, même s'il était activé avant l'installation.

## Compilation

```powershell
powershell -ExecutionPolicy Bypass -File .\construire_installeur_exe.ps1
```

Le script utilise le compilateur C# fourni avec le .NET Framework de Windows.

## Licence

[MIT](LICENSE)