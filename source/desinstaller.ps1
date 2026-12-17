[CmdletBinding()]
param([switch]$Elevated)

$ErrorActionPreference = 'Stop'
# Seuls les modules de Windows sont chargés, pas ceux d'un dossier utilisateur.
$env:PSModulePath = Join-Path $PSHOME 'Modules'
$taskName = 'WiFi - Meilleur signal'
$programFiles = [Environment]::GetFolderPath('ProgramFiles')
$installDirectory = Join-Path $programFiles 'WiFiMeilleurSignal'
$legacyDirectory = Join-Path $env:ProgramData 'WiFiMeilleurSignal'
$uninstallRegistryPath = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WiFiMeilleurSignal'

$isAdministrator = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdministrator) {
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -Elevated' -f $PSCommandPath
    $process = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    exit $process.ExitCode
}

# Retire le dossier des versions 1.2 et antérieures : un utilisateur sans droits
# administrateur pouvait y créer des fichiers.
function Remove-LegacyDirectory {
    param([string]$Path)
    try {
        if (Test-Path -LiteralPath $Path) {
            # Directory.Delete ne suit pas les liens vers d'autres dossiers.
            [IO.Directory]::Delete($Path, $true)
        }
    }
    catch {
        Write-Warning "Ancien dossier non supprimé : $Path ($($_.Exception.Message))"
    }
}

function Stop-Controller {
    Get-CimInstance -ClassName Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object { $_.CommandLine -like '*\WiFiMeilleurSignal\wifi_meilleur_signal.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($null -ne $task) {
    Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}
Stop-Controller
Start-Sleep -Seconds 1

$oldLauncher = Join-Path ([Environment]::GetFolderPath('CommonStartup')) 'WiFi - Meilleur signal.vbs'
Remove-Item -LiteralPath $oldLauncher -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $uninstallRegistryPath -Recurse -Force -ErrorAction SilentlyContinue

# Rétablit le comportement Wi-Fi standard de Windows sans supprimer les réseaux
# ni les mots de passe enregistrés.
$interfacesOutput = @(& "$env:SystemRoot\System32\netsh.exe" wlan show interfaces 2>&1)
$interfaceNames = foreach ($line in $interfacesOutput) {
    if ($line -match '^\s*(Nom|Name)\s*:\s*(?<InterfaceName>.+?)\s*$') {
        $Matches.InterfaceName.Trim()
    }
}
foreach ($interfaceName in @($interfaceNames | Sort-Object -Unique)) {
    & "$env:SystemRoot\System32\netsh.exe" wlan set autoconfig enabled=yes "interface=$interfaceName" | Out-Null
    $profilesOutput = @(& "$env:SystemRoot\System32\netsh.exe" wlan show profiles "interface=$interfaceName" 2>&1)
    $profileNames = foreach ($line in $profilesOutput) {
        if ($line -match '^\s+[^:]+:\s*(?<ProfileName>.+?)\s*$') {
            $profileName = $Matches.ProfileName.Trim()
            if ($profileName -and $profileName -notmatch '^<.*>$') {
                $profileName
            }
        }
    }
    foreach ($profileName in @($profileNames | Sort-Object -Unique)) {
        & "$env:SystemRoot\System32\netsh.exe" wlan set profileparameter "name=$profileName" "interface=$interfaceName" autoSwitch=no | Out-Null
    }
}
& "$env:SystemRoot\System32\netsh.exe" wlan set createalluserprofile enabled=yes | Out-Null

Set-Location -LiteralPath $env:SystemRoot
Remove-LegacyDirectory -Path $legacyDirectory
if (Test-Path -LiteralPath $installDirectory) {
    Remove-Item -LiteralPath $installDirectory -Recurse -Force
}

Write-Host ''
Write-Host 'Désinstallation terminée.' -ForegroundColor Green
