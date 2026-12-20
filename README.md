# Strongest WiFi Auto Switch

[Français](README.fr.md)

A Windows program that automatically connects the PC to the saved Wi-Fi network with the strongest signal.

Former names: "WiFi - Meilleur signal" and "Installer Wifi Meilleur Signal". The scheduled task and the installation folder keep their original names so that updates replace older versions.

Windows picks a network by profile priority, not by signal strength. This program regularly compares the saved networks and switches to the strongest one.

The installer, its messages and the log are in French.

## Installation

1. Download `Strongest_WiFi_Auto_Switch_Setup.exe` from the [Releases](../../releases/latest).
2. Double-click it and accept the administrator prompt.

The executable is not signed, so Windows shows "Unknown publisher".

The installation applies to the whole PC:

- files go to `%ProgramFiles%\WiFiMeilleurSignal`, which only an administrator can modify;
- a scheduled task named "WiFi - Meilleur signal" starts with Windows, under the System account;
- `autoSwitch` (Windows' own switching by priority order) is turned off on the saved Wi-Fi profiles.

No Wi-Fi password is read, and the program sends no data.

## How it works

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

## Settings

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

## Known limitations

- The strongest signal is not always the fastest network. Internet access is not checked.
- Each network change causes a short interruption.
- The program understands `netsh` output in French and English only.

## Uninstalling

Settings > Apps > Strongest WiFi Auto Switch. Networks and their passwords are kept. `autoSwitch` stays off, even if it was on before the installation.

## Building

```powershell
powershell -ExecutionPolicy Bypass -File .\construire_installeur_exe.ps1
```

The script uses the C# compiler included with the Windows .NET Framework.

## Tests

`tests\tests_controleur.ps1` checks the selection logic with simulated networks, without touching the PC's connections.

## License

[MIT](LICENSE)
