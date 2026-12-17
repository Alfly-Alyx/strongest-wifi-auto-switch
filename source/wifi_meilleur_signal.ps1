[CmdletBinding()]
param(
    [switch]$Once,
    [switch]$DryRun,
    [string]$ConfigPath = '',
    [string]$DataDirectory = (Join-Path $env:LOCALAPPDATA 'WiFiMeilleurSignal')
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $PSScriptRoot 'configuration.json'
}

$defaults = [ordered]@{
    InterfaceName             = ''
    ScanIntervalSeconds       = 10
    RequiredAdvantagePercent = 1
    StableMeasurements       = 1
    ProfileRefreshSeconds    = 10
    CooldownSeconds          = 10
    ManualSelectionHoldSeconds = 60
    PauseWhenHotspotIsOn     = $true
}

if (Test-Path -LiteralPath $ConfigPath) {
    $savedConfig = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($property in @($defaults.Keys)) {
        if ($null -ne $savedConfig.PSObject.Properties[$property]) {
            $defaults[$property] = $savedConfig.$property
        }
    }
}

$settings = [pscustomobject]$defaults
$settings.ScanIntervalSeconds = [math]::Max(5, [int]$settings.ScanIntervalSeconds)
$settings.RequiredAdvantagePercent = [math]::Max(1, [math]::Min(50, [int]$settings.RequiredAdvantagePercent))
$settings.StableMeasurements = [math]::Max(1, [math]::Min(10, [int]$settings.StableMeasurements))
$settings.ProfileRefreshSeconds = [math]::Max(5, [int]$settings.ProfileRefreshSeconds)
$settings.CooldownSeconds = [math]::Max(5, [int]$settings.CooldownSeconds)
$settings.ManualSelectionHoldSeconds = [math]::Max(10, [int]$settings.ManualSelectionHoldSeconds)

if (-not (Test-Path -LiteralPath $DataDirectory)) {
    New-Item -Path $DataDirectory -ItemType Directory -Force | Out-Null
}
$logPath = Join-Path $DataDirectory 'wifi_meilleur_signal.log'
$stopPath = Join-Path $DataDirectory 'arreter.txt'
$globalStopPath = Join-Path $PSScriptRoot 'arreter_tous.txt'
$pidPath = Join-Path $DataDirectory 'wifi_meilleur_signal.pid'
$manualPausePath = Join-Path $DataDirectory 'pause_apres_deconnexion_manuelle.txt'
$lastLoggedMessage = ''

function Write-ControllerLog {
    param([string]$Message, [switch]$Always)

    if (-not $Always -and $Message -eq $script:lastLoggedMessage) {
        return
    }

    if ((Test-Path -LiteralPath $script:logPath) -and (Get-Item -LiteralPath $script:logPath).Length -gt 2MB) {
        Move-Item -LiteralPath $script:logPath -Destination ($script:logPath + '.ancien') -Force
    }

    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $script:logPath -Value $line -Encoding UTF8
    $script:lastLoggedMessage = $Message
    if ($Once) {
        Write-Output $line
    }
}

function Invoke-Netsh {
    param([string[]]$Arguments)

    $output = @(& "$env:SystemRoot\System32\netsh.exe" @Arguments 2>&1)
    [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Lines    = $output
        Text     = ($output -join "`n")
    }
}

function Test-MobileHotspotIsOn {
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime -ErrorAction SilentlyContinue
        $null = [Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime]
        $null = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager, Windows.Networking.NetworkOperators, ContentType = WindowsRuntime]

        $connectionProfiles = New-Object System.Collections.Generic.List[object]
        $internetProfile = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
        if ($null -ne $internetProfile) {
            $connectionProfiles.Add($internetProfile)
        }
        foreach ($profile in [Windows.Networking.Connectivity.NetworkInformation]::GetConnectionProfiles()) {
            $connectionProfiles.Add($profile)
        }

        foreach ($profile in $connectionProfiles) {
            try {
                $manager = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager]::CreateFromConnectionProfile($profile)
                if ($manager.TetheringOperationalState.ToString() -eq 'On') {
                    return $true
                }
            }
            catch {
            }
        }
    }
    catch {
    }

    try {
        $activeDirectAdapter = Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Status -eq 'Up' -and
                ($_.InterfaceDescription -like '*Wi-Fi Direct Virtual Adapter*' -or
                 $_.InterfaceDescription -like '*Carte virtuelle Wi-Fi Direct*')
            } |
            Select-Object -First 1
        return $null -ne $activeDirectAdapter
    }
    catch {
        return $false
    }
}

function Get-WifiInterfaceName {
    if (-not [string]::IsNullOrWhiteSpace([string]$settings.InterfaceName)) {
        return [string]$settings.InterfaceName
    }

    $result = Invoke-Netsh -Arguments @('wlan', 'show', 'interfaces')
    if ($result.ExitCode -ne 0) {
        throw 'Impossible de lire les interfaces Wi-Fi.'
    }

    foreach ($line in $result.Lines) {
        if ($line -match '^\s*(Nom|Name)\s*:\s*(?<Interface>.+?)\s*$') {
            return $Matches.Interface.Trim()
        }
    }
    throw 'Aucune interface Wi-Fi détectée.'
}

function Get-SavedWifiProfiles {
    param([string]$InterfaceName)

    $result = Invoke-Netsh -Arguments @('wlan', 'show', 'profiles', "interface=$InterfaceName")
    if ($result.ExitCode -ne 0) {
        throw 'Impossible de lire les profils Wi-Fi enregistrés.'
    }

    $profiles = foreach ($line in $result.Lines) {
        if ($line -match '^\s+[^:]+:\s*(?<ProfileName>.+?)\s*$') {
            $profileName = $Matches.ProfileName.Trim()
            if ($profileName -and $profileName -notmatch '^<.*>$') {
                [pscustomobject]@{ ProfileName = $profileName; Ssid = $profileName }
            }
        }
    }
    $resolvedProfiles = foreach ($profile in @($profiles | Sort-Object ProfileName -Unique)) {
        $ssid = $profile.ProfileName
        $details = Invoke-Netsh -Arguments @('wlan', 'show', 'profile', "name=$($profile.ProfileName)", "interface=$InterfaceName")
        if ($details.ExitCode -eq 0 -and $details.Text -match '(?im)^\s*(Nom du SSID|SSID name)\s*:\s*"(?<Ssid>.*)"\s*$') {
            $ssid = $Matches.Ssid
        }
        [pscustomobject]@{ ProfileName = $profile.ProfileName; Ssid = $ssid }
    }
    @($resolvedProfiles)
}

function Get-VisibleWifiNetworks {
    param([string]$InterfaceName)

    $result = Invoke-Netsh -Arguments @('wlan', 'show', 'networks', 'mode=bssid', "interface=$InterfaceName")
    if ($result.ExitCode -ne 0) {
        throw 'Impossible de mesurer les réseaux Wi-Fi visibles.'
    }

    $signals = @{}
    $currentSsid = $null
    foreach ($line in $result.Lines) {
        if ($line -match '^\s*SSID\s+\d+\s*:\s*(?<Ssid>.*)$') {
            $currentSsid = $Matches.Ssid.Trim()
            continue
        }
        if ($currentSsid -and $line -match '^\s*(Signal)\s*:\s*(?<Signal>\d+)%') {
            $signal = [int]$Matches.Signal
            if (-not $signals.ContainsKey($currentSsid) -or $signal -gt $signals[$currentSsid]) {
                $signals[$currentSsid] = $signal
            }
        }
    }
    $signals
}

function Get-CurrentWifiConnection {
    param([string]$InterfaceName)

    $result = Invoke-Netsh -Arguments @('wlan', 'show', 'interfaces', "interface=$InterfaceName")
    if ($result.ExitCode -ne 0) {
        return $null
    }

    $ssid = $null
    $signal = $null
    foreach ($line in $result.Lines) {
        if ($line -match '^\s*SSID\s*:\s*(?<Ssid>.+?)\s*$') {
            $ssid = $Matches.Ssid.Trim()
        }
        elseif ($line -match '^\s*Signal\s*:\s*(?<Signal>\d+)%') {
            $signal = [int]$Matches.Signal
        }
    }
    if (-not $ssid) {
        return $null
    }
    [pscustomobject]@{ Ssid = $ssid; Signal = $signal }
}

function Connect-WifiProfile {
    param(
        [string]$InterfaceName,
        [string]$ProfileName,
        [string]$Ssid
    )

    if ($DryRun) {
        Write-ControllerLog "SIMULATION : connexion à '$Ssid' via le profil '$ProfileName'." -Always
        return $true
    }

    $result = Invoke-Netsh -Arguments @('wlan', 'connect', "name=$ProfileName", "ssid=$Ssid", "interface=$InterfaceName")
    if ($result.ExitCode -eq 0) {
        Write-ControllerLog "Basculement demandé vers '$Ssid' (profil '$ProfileName')." -Always
        return $true
    }
    Write-ControllerLog "ÉCHEC du basculement vers '$Ssid' : $($result.Text -replace '\s+', ' ')" -Always
    $false
}

function Test-RecentDisconnectWasManual {
    param([int]$MaximumAgeSeconds = 30)

    try {
        $events = Get-WinEvent -FilterHashtable @{
            LogName   = 'Microsoft-Windows-WLAN-AutoConfig/Operational'
            Id        = 8003
            StartTime = (Get-Date).AddSeconds(-$MaximumAgeSeconds)
        } -ErrorAction Stop

        foreach ($event in ($events | Sort-Object TimeCreated -Descending)) {
            [xml]$eventXml = $event.ToXml()
            $reasonNode = $eventXml.Event.EventData.Data |
                Where-Object { $_.Name -eq 'ReasonCode' } |
                Select-Object -First 1
            if ($null -ne $reasonNode -and [int]$reasonNode.'#text' -in @(2, 3)) {
                return $true
            }
        }
    }
    catch {
    }
    return $false
}

$mutex = $null
$ownsMutex = $false
if (-not $Once) {
    $mutex = New-Object System.Threading.Mutex($false, 'Global\WiFiMeilleurSignal')
    try {
        $ownsMutex = $mutex.WaitOne(0, $false)
    }
    catch [System.Threading.AbandonedMutexException] {
        $ownsMutex = $true
    }
    if (-not $ownsMutex) {
        exit 0
    }
}

try {
    Set-Content -LiteralPath $pidPath -Value $PID -Encoding ASCII
    $interfaceName = $null
    $savedProfiles = @()
    $profilesReadAt = [datetime]::MinValue
    $pendingSsid = $null
    $pendingCount = 0
    $cooldownUntil = [datetime]::MinValue
    $controllerSwitchUntil = [datetime]::MinValue
    $manualHoldUntil = [datetime]::MinValue
    $manualPauseActive = Test-Path -LiteralPath $manualPausePath
    $wasConnectedLastScan = $false

    Write-ControllerLog "Contrôleur démarré. Seuil=$($settings.RequiredAdvantagePercent) points; confirmations=$($settings.StableMeasurements)." -Always

    do {
        try {
            if ((Test-Path -LiteralPath $stopPath) -or (Test-Path -LiteralPath $globalStopPath)) {
                Write-ControllerLog 'Arrêt demandé.' -Always
                break
            }

            if ([bool]$settings.PauseWhenHotspotIsOn -and (Test-MobileHotspotIsOn)) {
                $pendingSsid = $null
                $pendingCount = 0
                $wasConnectedLastScan = $false
                Write-ControllerLog 'En pause : le partage de connexion mobile est actif.'
            }
            else {
                if (-not $interfaceName) {
                    $interfaceName = Get-WifiInterfaceName
                    Write-ControllerLog "Interface surveillée : '$interfaceName'." -Always
                }

                if (((Get-Date) - $profilesReadAt).TotalSeconds -ge [int]$settings.ProfileRefreshSeconds) {
                    $savedProfiles = @(Get-SavedWifiProfiles -InterfaceName $interfaceName)
                    $profilesReadAt = Get-Date
                    Write-ControllerLog "$($savedProfiles.Count) profil(s) Wi-Fi enregistré(s) pris en compte."
                }

                $visibleNetworks = Get-VisibleWifiNetworks -InterfaceName $interfaceName
                $candidates = foreach ($profile in $savedProfiles) {
                    if ($visibleNetworks.ContainsKey($profile.Ssid)) {
                        [pscustomobject]@{
                            ProfileName = $profile.ProfileName
                            Ssid        = $profile.Ssid
                            Signal      = [int]$visibleNetworks[$profile.Ssid]
                        }
                    }
                }
                $best = $candidates | Sort-Object Signal -Descending | Select-Object -First 1
                $current = Get-CurrentWifiConnection -InterfaceName $interfaceName
                $now = Get-Date

                if ($wasConnectedLastScan -and $null -eq $current -and $now -ge $controllerSwitchUntil -and (Test-RecentDisconnectWasManual)) {
                    $manualPauseActive = $true
                    Set-Content -LiteralPath $manualPausePath -Value ((Get-Date).ToString('o')) -Encoding ASCII
                    Write-ControllerLog 'Déconnexion manuelle détectée : reconnexion automatique suspendue.' -Always
                }
                if ($manualPauseActive -and $null -ne $current) {
                    $manualPauseActive = $false
                    Remove-Item -LiteralPath $manualPausePath -Force -ErrorAction SilentlyContinue
                    $manualHoldUntil = $now.AddSeconds([int]$settings.ManualSelectionHoldSeconds)
                    $profilesReadAt = [datetime]::MinValue
                    Write-ControllerLog "Connexion manuelle détectée : '$($current.Ssid)' est laissée active." -Always
                }
                $wasConnectedLastScan = $null -ne $current

                if ($manualPauseActive) {
                    $pendingSsid = $null
                    $pendingCount = 0
                    Write-ControllerLog "En pause après une déconnexion manuelle ; attente d’une connexion choisie par l’utilisateur."
                }
                elseif ($null -eq $best) {
                    $pendingSsid = $null
                    $pendingCount = 0
                    Write-ControllerLog "Aucun réseau enregistré n’est actuellement visible."
                }
                elseif ($now -lt $manualHoldUntil) {
                    $pendingSsid = $null
                    $pendingCount = 0
                    Write-ControllerLog "Connexion manuelle laissée active : '$($current.Ssid)'."
                }
                elseif ($now -lt $cooldownUntil) {
                    Write-ControllerLog "Temporisation après un basculement récent."
                }
                elseif ($null -eq $current) {
                    if (Connect-WifiProfile -InterfaceName $interfaceName -ProfileName $best.ProfileName -Ssid $best.Ssid) {
                        $cooldownUntil = (Get-Date).AddSeconds([int]$settings.CooldownSeconds)
                        $controllerSwitchUntil = (Get-Date).AddSeconds(30)
                    }
                }
                elseif ($current.Ssid -eq $best.Ssid) {
                    $pendingSsid = $null
                    $pendingCount = 0
                    Write-ControllerLog "Réseau conservé : '$($current.Ssid)' à $($best.Signal)%."
                }
                else {
                    $currentSignal = $current.Signal
                    if ($visibleNetworks.ContainsKey($current.Ssid)) {
                        $currentSignal = [int]$visibleNetworks[$current.Ssid]
                    }
                    if ($null -eq $currentSignal) {
                        $currentSignal = 0
                    }

                    $advantage = $best.Signal - [int]$currentSignal
                    if ($advantage -ge [int]$settings.RequiredAdvantagePercent) {
                        if ($pendingSsid -eq $best.Ssid) {
                            $pendingCount++
                        }
                        else {
                            $pendingSsid = $best.Ssid
                            $pendingCount = 1
                        }
                        Write-ControllerLog "Meilleur signal détecté : '$($best.Ssid)' $($best.Signal)% contre '$($current.Ssid)' $currentSignal% ($pendingCount/$($settings.StableMeasurements))."
                        if ($pendingCount -ge [int]$settings.StableMeasurements) {
                            if (Connect-WifiProfile -InterfaceName $interfaceName -ProfileName $best.ProfileName -Ssid $best.Ssid) {
                                $cooldownUntil = (Get-Date).AddSeconds([int]$settings.CooldownSeconds)
                                $controllerSwitchUntil = (Get-Date).AddSeconds(30)
                            }
                            $pendingSsid = $null
                            $pendingCount = 0
                        }
                    }
                    else {
                        $pendingSsid = $null
                        $pendingCount = 0
                        Write-ControllerLog "Réseau conservé : '$($current.Ssid)' $currentSignal%; meilleur concurrent '$($best.Ssid)' $($best.Signal)% (écart $advantage)."
                    }
                }
            }
        }
        catch {
            Write-ControllerLog "ERREUR récupérable : $($_.Exception.Message)" -Always
            $interfaceName = $null
        }

        if (-not $Once) {
            Start-Sleep -Seconds ([int]$settings.ScanIntervalSeconds)
        }
    } while (-not $Once)
}
finally {
    Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
    if ($ownsMutex -and $null -ne $mutex) {
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }
}
