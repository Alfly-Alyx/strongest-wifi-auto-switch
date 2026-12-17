[CmdletBinding()]
param([switch]$Elevated)

$ErrorActionPreference = 'Stop'
$taskName = 'WiFi - Meilleur signal'
$installDirectory = [IO.Path]::GetFullPath((Join-Path $env:ProgramData 'WiFiMeilleurSignal'))
$programDataRoot = [IO.Path]::GetFullPath($env:ProgramData).TrimEnd('\') + '\'
$uninstallRegistryPath = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WiFiMeilleurSignal'

$isAdministrator = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdministrator) {
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -Elevated' -f $PSCommandPath
    $process = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    exit $process.ExitCode
}

if (-not $installDirectory.StartsWith($programDataRoot, [StringComparison]::OrdinalIgnoreCase) -or
    (Split-Path -Leaf $installDirectory) -ne 'WiFiMeilleurSignal') {
    throw "Le chemin d’installation attendu est incorrect."
}

$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($null -ne $task) {
    Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}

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

if (Test-Path -LiteralPath $installDirectory) {
    Remove-Item -LiteralPath $installDirectory -Recurse -Force
}

Write-Host ''
Write-Host 'Désinstallation terminée.' -ForegroundColor Green
