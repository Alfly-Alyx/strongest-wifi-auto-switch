[CmdletBinding()]
param(
    [switch]$Once,
    [switch]$DryRun,
    [switch]$LoadOnly,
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
    RequiredAdvantagePercent = 8
    StableMeasurements       = 2
    ProfileRefreshSeconds    = 10
    CooldownSeconds          = 30
    FreshScanSeconds         = 30
    ConnectTimeoutSeconds    = 20
    FailedNetworkRetrySeconds = 300
    ManualSelectionHoldSeconds = 0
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
$settings.FreshScanSeconds = [math]::Max(10, [int]$settings.FreshScanSeconds)
$settings.ConnectTimeoutSeconds = [math]::Max(10, [int]$settings.ConnectTimeoutSeconds)
$settings.FailedNetworkRetrySeconds = [math]::Max(30, [int]$settings.FailedNetworkRetrySeconds)
# 0 : le réseau choisi à la main est conservé tant qu'il reste connecté.
$settings.ManualSelectionHoldSeconds = [math]::Max(0, [int]$settings.ManualSelectionHoldSeconds)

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

function Test-ConnectionWasManual {
    param([string]$Ssid)

    # Windows note dans son journal si la connexion a été demandée à la main.
    # Le contrôleur reconnaît ses propres demandes avant d'appeler cette fonction.
    try {
        $events = Get-WinEvent -FilterHashtable @{
            LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'
            Id      = 8001
        } -MaxEvents 10 -ErrorAction Stop

        foreach ($event in ($events | Sort-Object TimeCreated -Descending)) {
            [xml]$eventXml = $event.ToXml()
            $data = @{}
            foreach ($node in $eventXml.Event.EventData.Data) {
                $data[$node.Name] = $node.'#text'
            }
            if ($data['SSID'] -eq $Ssid) {
                return ([string]$data['ConnectionMode'] -match '(?i)manuel|manual')
            }
        }
    }
    catch {
    }
    return $false
}

function Get-WlanApi {
    # Appels à wlanapi.dll définis en mémoire : aucun fichier temporaire n'est compilé.
    if ($null -ne $script:wlanApi) {
        return $script:wlanApi
    }

    $assemblyName = New-Object System.Reflection.AssemblyName('WifiMeilleurSignalWlan')
    $assembly = [AppDomain]::CurrentDomain.DefineDynamicAssembly($assemblyName, [System.Reflection.Emit.AssemblyBuilderAccess]::Run)
    $type = $assembly.DefineDynamicModule('Wlan').DefineType('WlanApi', 'Public, Class')
    $pointer = [IntPtr]
    $signatures = [ordered]@{
        WlanOpenHandle     = @([uint32], $pointer, [uint32].MakeByRefType(), $pointer.MakeByRefType())
        WlanEnumInterfaces = @($pointer, $pointer, $pointer.MakeByRefType())
        WlanScan           = @($pointer, [guid].MakeByRefType(), $pointer, $pointer, $pointer)
        WlanCloseHandle    = @($pointer, $pointer)
    }
    $library = Join-Path $env:SystemRoot 'System32\wlanapi.dll'
    foreach ($name in $signatures.Keys) {
        $method = $type.DefinePInvokeMethod($name, $library, 'Public, Static, PinvokeImpl', 'Standard', [uint32], [Type[]]$signatures[$name], 'Winapi', 'Unicode')
        $method.SetImplementationFlags('PreserveSig')
    }
    $method = $type.DefinePInvokeMethod('WlanFreeMemory', $library, 'Public, Static, PinvokeImpl', 'Standard', [void], [Type[]]@($pointer), 'Winapi', 'Unicode')
    $method.SetImplementationFlags('PreserveSig')
    $script:wlanApi = $type.CreateType()
    $script:wlanApi
}

function Invoke-WifiScan {
    # Demande à Windows une nouvelle recherche, puis attend son résultat
    # (Windows prévoit 4 secondes au maximum).
    $handle = [IntPtr]::Zero
    $list = [IntPtr]::Zero
    $api = $null
    try {
        $api = Get-WlanApi
        $version = [uint32]0
        $code = $api::WlanOpenHandle(2, [IntPtr]::Zero, [ref]$version, [ref]$handle)
        if ($code -ne 0) { throw "WlanOpenHandle : code $code" }
        $code = $api::WlanEnumInterfaces($handle, [IntPtr]::Zero, [ref]$list)
        if ($code -ne 0) { throw "WlanEnumInterfaces : code $code" }

        $started = $false
        $count = [Runtime.InteropServices.Marshal]::ReadInt32($list)
        for ($index = 0; $index -lt $count; $index++) {
            # En-tête de 8 octets, puis 532 octets par interface (GUID en premier).
            $bytes = New-Object byte[] 16
            [Runtime.InteropServices.Marshal]::Copy([IntPtr]($list.ToInt64() + 8 + 532 * $index), $bytes, 0, 16)
            $guid = New-Object Guid(, $bytes)
            $code = $api::WlanScan($handle, [ref]$guid, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
            if ($code -eq 0) { $started = $true }
        }
        if (-not $started) { throw "WlanScan : code $code" }
        Start-Sleep -Seconds 4
        return $true
    }
    catch {
        Write-ControllerLog "Nouvelle recherche Wi-Fi impossible, dernière liste de Windows utilisée : $($_.Exception.Message)"
        return $false
    }
    finally {
        if ($null -ne $api) {
            if ($list -ne [IntPtr]::Zero) { $api::WlanFreeMemory($list) }
            if ($handle -ne [IntPtr]::Zero) { $null = $api::WlanCloseHandle($handle, [IntPtr]::Zero) }
        }
    }
}

function Get-Now {
    Get-Date
}

function New-ControllerState {
    [pscustomobject]@{
        InterfaceName     = $null
        Profiles          = @()
        ProfilesReadAt    = [datetime]::MinValue
        ScannedAt         = [datetime]::MinValue
        PendingSsid       = $null
        PendingCount      = 0
        CooldownUntil     = [datetime]::MinValue
        Target            = $null
        TargetDeadline    = [datetime]::MinValue
        FailedUntil       = @{}
        LastSsid          = $null
        FirstPass         = $true
        RequestedSsid     = $null
        RequestedAt       = [datetime]::MinValue
        ManualSsid        = $null
        ManualUntil       = [datetime]::MaxValue
        ManualPauseActive = Test-Path -LiteralPath $manualPausePath
    }
}

function Reset-Pending {
    param($State)
    $State.PendingSsid = $null
    $State.PendingCount = 0
}

function Start-Switch {
    param($State, $Candidate)

    Reset-Pending $State
    if (Connect-WifiProfile -InterfaceName $State.InterfaceName -ProfileName $Candidate.ProfileName -Ssid $Candidate.Ssid) {
        $now = Get-Now
        $State.CooldownUntil = $now.AddSeconds([int]$settings.CooldownSeconds)
        if (-not $DryRun) {
            $State.Target = $Candidate.Ssid
            $State.RequestedSsid = $Candidate.Ssid
            $State.RequestedAt = $now
            $State.TargetDeadline = $now.AddSeconds([int]$settings.ConnectTimeoutSeconds)
        }
    }
    else {
        $State.FailedUntil[$Candidate.Ssid] = (Get-Now).AddSeconds([int]$settings.FailedNetworkRetrySeconds)
    }
}

function Set-ManualSelection {
    param($State, [string]$Ssid)

    $State.ManualSsid = $Ssid
    $State.ManualUntil = [datetime]::MaxValue
    if ([int]$settings.ManualSelectionHoldSeconds -gt 0) {
        $State.ManualUntil = (Get-Now).AddSeconds([int]$settings.ManualSelectionHoldSeconds)
    }
    $State.ProfilesReadAt = [datetime]::MinValue
    Write-ControllerLog "Connexion manuelle détectée : '$Ssid' est laissée active." -Always
}

function Invoke-ControllerPass {
    param($State)

    if ([bool]$settings.PauseWhenHotspotIsOn -and (Test-MobileHotspotIsOn)) {
        Reset-Pending $State
        $State.Target = $null
        $State.FirstPass = $true
        Write-ControllerLog 'En pause : le partage de connexion mobile est actif.'
        return
    }

    if (-not $State.InterfaceName) {
        $State.InterfaceName = Get-WifiInterfaceName
        Write-ControllerLog "Interface surveillée : '$($State.InterfaceName)'." -Always
    }

    $current = Get-CurrentWifiConnection -InterfaceName $State.InterfaceName
    $currentSsid = $null
    if ($null -ne $current) {
        $currentSsid = $current.Ssid
    }
    if ($State.FirstPass) {
        # La connexion déjà en place n'est pas un nouveau choix de l'utilisateur.
        $State.LastSsid = $currentSsid
        $State.FirstPass = $false
    }
    $previousSsid = $State.LastSsid
    $State.LastSsid = $currentSsid
    $now = Get-Now

    # 1. Résultat du basculement demandé au passage précédent.
    $ownSwitch = $null -ne $currentSsid -and $currentSsid -eq $State.RequestedSsid -and
        ($now - $State.RequestedAt).TotalSeconds -lt 90
    if ($null -ne $State.Target) {
        if ($currentSsid -eq $State.Target) {
            Write-ControllerLog "Connecté à '$currentSsid'." -Always
            $State.FailedUntil.Remove($State.Target)
            $State.Target = $null
            $ownSwitch = $true
        }
        elseif ($null -ne $currentSsid -and $currentSsid -ne $previousSsid -and (Test-ConnectionWasManual -Ssid $currentSsid)) {
            # L'utilisateur a choisi un autre réseau entre-temps.
            $State.Target = $null
        }
        elseif ($now -lt $State.TargetDeadline) {
            Write-ControllerLog "Connexion à '$($State.Target)' en cours."
            return
        }
        else {
            Write-ControllerLog "ÉCHEC de la connexion à '$($State.Target)' : réseau ignoré pendant $($settings.FailedNetworkRetrySeconds) secondes." -Always
            $State.FailedUntil[$State.Target] = $now.AddSeconds([int]$settings.FailedNetworkRetrySeconds)
            $State.Target = $null
            $State.CooldownUntil = [datetime]::MinValue
            $ownSwitch = $true
        }
    }

    # 2. Choix de l'utilisateur.
    if (-not $ownSwitch -and $null -ne $previousSsid -and $null -eq $currentSsid -and (Test-RecentDisconnectWasManual)) {
        $State.ManualPauseActive = $true
        Set-Content -LiteralPath $manualPausePath -Value ((Get-Date).ToString('o')) -Encoding ASCII
        Write-ControllerLog 'Déconnexion manuelle détectée : reconnexion automatique suspendue.' -Always
    }
    if ($State.ManualPauseActive -and $null -ne $currentSsid) {
        $State.ManualPauseActive = $false
        Remove-Item -LiteralPath $manualPausePath -Force -ErrorAction SilentlyContinue
        Set-ManualSelection $State $currentSsid
    }
    elseif (-not $ownSwitch -and $null -ne $currentSsid -and $currentSsid -ne $previousSsid -and
            $currentSsid -ne $State.ManualSsid -and (Test-ConnectionWasManual -Ssid $currentSsid)) {
        Set-ManualSelection $State $currentSsid
    }
    if ($null -ne $State.ManualSsid -and ($State.ManualSsid -ne $currentSsid -or $now -ge $State.ManualUntil)) {
        Write-ControllerLog "Fin du choix manuel de '$($State.ManualSsid)' : sélection automatique reprise." -Always
        $State.ManualSsid = $null
    }

    if ($State.ManualPauseActive) {
        Reset-Pending $State
        Write-ControllerLog "En pause après une déconnexion manuelle ; attente d'une connexion choisie par l'utilisateur."
        return
    }
    if ($null -ne $State.ManualSsid) {
        Reset-Pending $State
        Write-ControllerLog "Connexion manuelle laissée active : '$currentSsid'."
        return
    }
    if ($null -ne $currentSsid -and $now -lt $State.CooldownUntil) {
        Write-ControllerLog 'Temporisation après un basculement récent.'
        return
    }

    # 3. Mesure. Une nouvelle recherche est faite sans connexion, pour confirmer
    # un basculement, et sinon toutes les FreshScanSeconds secondes.
    if ($null -ne $currentSsid -and $null -eq $State.PendingSsid -and
        ($now - $State.ScannedAt).TotalSeconds -lt [int]$settings.FreshScanSeconds) {
        return
    }
    $null = Invoke-WifiScan
    $State.ScannedAt = $now

    if (($now - $State.ProfilesReadAt).TotalSeconds -ge [int]$settings.ProfileRefreshSeconds) {
        $State.Profiles = @(Get-SavedWifiProfiles -InterfaceName $State.InterfaceName)
        $State.ProfilesReadAt = $now
        Write-ControllerLog "$($State.Profiles.Count) profil(s) Wi-Fi enregistré(s) pris en compte."
    }

    $visibleNetworks = Get-VisibleWifiNetworks -InterfaceName $State.InterfaceName
    $candidates = @(foreach ($profile in $State.Profiles) {
        if ($visibleNetworks.ContainsKey($profile.Ssid)) {
            [pscustomobject]@{
                ProfileName = $profile.ProfileName
                Ssid        = $profile.Ssid
                Signal      = [int]$visibleNetworks[$profile.Ssid]
            }
        }
    })
    if ($candidates.Count -eq 0) {
        Reset-Pending $State
        Write-ControllerLog "Aucun réseau enregistré n'est actuellement visible."
        return
    }

    $usable = @($candidates | Where-Object {
        -not $State.FailedUntil.ContainsKey($_.Ssid) -or $State.FailedUntil[$_.Ssid] -le $now
    })
    if ($usable.Count -eq 0) {
        if ($null -ne $currentSsid) {
            Reset-Pending $State
            return
        }
        # Tous ont échoué et le PC est sans Wi-Fi : on recommence avec le plus fort.
        $State.FailedUntil.Clear()
        $usable = $candidates
    }
    $best = $usable | Sort-Object Signal -Descending | Select-Object -First 1

    # 4. Décision.
    if ($null -eq $currentSsid) {
        Start-Switch $State $best
        return
    }
    if ($currentSsid -eq $best.Ssid) {
        Reset-Pending $State
        Write-ControllerLog "Réseau conservé : '$currentSsid' à $($best.Signal)%."
        return
    }

    $currentSignal = 0
    if ($visibleNetworks.ContainsKey($currentSsid)) {
        $currentSignal = [int]$visibleNetworks[$currentSsid]
    }
    elseif ($null -ne $current.Signal) {
        $currentSignal = [int]$current.Signal
    }
    $advantage = $best.Signal - $currentSignal
    if ($advantage -lt [int]$settings.RequiredAdvantagePercent) {
        Reset-Pending $State
        Write-ControllerLog "Réseau conservé : '$currentSsid' $currentSignal%; meilleur concurrent '$($best.Ssid)' $($best.Signal)% (écart $advantage)."
        return
    }

    if ($State.PendingSsid -eq $best.Ssid) {
        $State.PendingCount++
    }
    else {
        $State.PendingSsid = $best.Ssid
        $State.PendingCount = 1
    }
    Write-ControllerLog "Meilleur signal détecté : '$($best.Ssid)' $($best.Signal)% contre '$currentSsid' $currentSignal% ($($State.PendingCount)/$($settings.StableMeasurements))."
    if ($State.PendingCount -ge [int]$settings.StableMeasurements) {
        Start-Switch $State $best
    }
}

$wlanApi = $null
if ($LoadOnly) {
    return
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
    $state = New-ControllerState
    Write-ControllerLog "Contrôleur démarré. Seuil=$($settings.RequiredAdvantagePercent) points; confirmations=$($settings.StableMeasurements)." -Always

    do {
        try {
            if ((Test-Path -LiteralPath $stopPath) -or (Test-Path -LiteralPath $globalStopPath)) {
                Write-ControllerLog 'Arrêt demandé.' -Always
                break
            }
            Invoke-ControllerPass $state
        }
        catch {
            Write-ControllerLog "ERREUR récupérable : $($_.Exception.Message)" -Always
            $state.InterfaceName = $null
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
