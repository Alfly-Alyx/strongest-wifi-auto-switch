# Essais de la logique de choix, avec des réseaux et une horloge simulés.
# Aucune connexion réelle n'est modifiée.
param([string]$DataDirectory = (Join-Path ([IO.Path]::GetTempPath()) ('WifiTests_' + [guid]::NewGuid().ToString('N'))))

. (Join-Path $PSScriptRoot '..\source\wifi_meilleur_signal.ps1') -LoadOnly -DataDirectory $DataDirectory

$world = @{ Now = [datetime]'2026-01-01'; Current = $null; Signals = @{}; Refuse = @(); Connects = @(); Manual = $false; ManualDisconnect = $false; Scans = 0 }
function Get-Now { $world.Now }
function Test-MobileHotspotIsOn { $false }
function Get-WifiInterfaceName { 'Wi-Fi' }
function Invoke-WifiScan { $world.Scans++; $true }
function Get-SavedWifiProfiles { param($InterfaceName) 'A', 'B', 'C' | ForEach-Object { [pscustomobject]@{ ProfileName = $_; Ssid = $_ } } }
function Get-VisibleWifiNetworks { param($InterfaceName) $world.Signals.Clone() }
function Get-CurrentWifiConnection { param($InterfaceName) if ($world.Current) { [pscustomobject]@{ Ssid = $world.Current; Signal = $world.Signals[$world.Current] } } }
function Connect-WifiProfile {
    param($InterfaceName, $ProfileName, $Ssid)
    $world.Connects += $Ssid
    # netsh accepte la demande ; la connexion peut échouer ensuite.
    if ($Ssid -in $world.Refuse) { $world.Current = $null } else { $world.Current = $Ssid }
    $world.Manual = $true   # Windows note aussi les demandes du contrôleur comme manuelles.
    $true
}
function Test-ConnectionWasManual { param($Ssid) $world.Manual }
function Test-RecentDisconnectWasManual { $world.ManualDisconnect }

function Start-Scenario {
    param($Current, $Signals, $Refuse = @())
    $world.Current = $Current; $world.Signals = $Signals; $world.Refuse = $Refuse
    $world.Connects = @(); $world.Manual = $false; $world.ManualDisconnect = $false; $world.Scans = 0
    Remove-Item -LiteralPath $manualPausePath -Force -ErrorAction SilentlyContinue
    $script:state = New-ControllerState
}
function Step { param([int]$Count = 1) for ($i = 0; $i -lt $Count; $i++) { Invoke-ControllerPass $state; $world.Now = $world.Now.AddSeconds(10) } }
$failures = 0
function Check { param($Name, $Condition) if ($Condition) { "OK     $Name" } else { "ECHEC  $Name"; $script:failures++ } }

Start-Scenario 'A' @{ A = 50; B = 80 }
Step 12
Check 'bascule vers un réseau nettement plus fort' ($world.Current -eq 'B' -and $world.Connects.Count -eq 1)

Start-Scenario 'A' @{ A = 70; B = 73 }
for ($n = 0; $n -lt 60; $n++) { $world.Signals = @{ A = 70 + ($n % 2) * 4; B = 73 - ($n % 2) * 4 }; Step }
Check 'deux réseaux proches : aucune bascule' ($world.Connects.Count -eq 0)

Start-Scenario 'A' @{ A = 60; B = 90 }
Step 1
$world.Signals = @{ A = 60; B = 61 }
Step 10
Check 'un pic isolé ne suffit pas' ($world.Connects.Count -eq 0)

Start-Scenario 'A' @{ A = 80; B = 50 }
Step 3
$world.Current = 'B'; $world.Manual = $true
Step 100
Check 'réseau choisi à la main conservé' ($world.Current -eq 'B' -and $world.Connects.Count -eq 0)
$world.Current = $null; $world.Manual = $false
Step 3
Check 'sélection automatique reprise après perte du réseau choisi' ($world.Current -eq 'A')

Start-Scenario 'A' @{ A = 80; B = 50 }
Step 2
$world.Current = 'B'; $world.Manual = $false
Step 12
Check 'connexion faite par Windows : pas prise pour un choix manuel' ($world.Current -eq 'A')

Start-Scenario $null @{ A = 90; B = 60; C = 40 } @('A')
Step 6
Check 'réseau le plus fort refusé : passe au suivant' ($world.Current -eq 'B' -and ($world.Connects -join ',') -eq 'A,B')
Step 20
Check 'réseau refusé pas réessayé avant 5 minutes' (($world.Connects -join ',') -eq 'A,B')

Start-Scenario $null @{ A = 90; B = 60; C = 40 } @('A', 'B', 'C')
Step 40
Check 'tous refusés : les essais continuent' (($world.Connects[0..3] -join ',') -eq 'A,B,C,A')
$world.Refuse = @()
Step 10
Check 'connexion dès qu''un réseau accepte' ($null -ne $world.Current)

Start-Scenario 'A' @{ A = 80; B = 50 }
Step 2
$world.Current = $null; $world.ManualDisconnect = $true
Step 100
Check 'déconnexion manuelle : aucune reconnexion' ($world.Connects.Count -eq 0)

Start-Scenario 'B' @{ A = 80; B = 50 }
$world.Manual = $true
Step 12
Check 'redémarrage : connexion existante pas prise pour un choix manuel' ($world.Current -eq 'A')

Start-Scenario 'A' @{ A = 80; B = 50 }
Step 30
Check 'recherche toutes les 30 s quand tout est stable' ($world.Scans -eq 10)

Remove-Item -LiteralPath $DataDirectory -Recurse -Force -ErrorAction SilentlyContinue
if ($failures -gt 0) { "$failures échec(s)"; exit 1 }
'Tous les essais sont réussis.'