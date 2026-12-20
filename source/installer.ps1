[CmdletBinding()]
param([switch]$Elevated)

$ErrorActionPreference = 'Stop'
# Seuls les modules de Windows sont chargés, pas ceux d'un dossier utilisateur.
$env:PSModulePath = Join-Path $PSHOME 'Modules'
$taskName = 'WiFi - Meilleur signal'
# Program Files : seul un administrateur peut y créer ou modifier des fichiers.
$installDirectory = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'WiFiMeilleurSignal'
$legacyDirectory = Join-Path $env:ProgramData 'WiFiMeilleurSignal'
$dataDirectory = Join-Path $installDirectory 'Data'
$oldLauncher = Join-Path ([Environment]::GetFolderPath('CommonStartup')) 'WiFi - Meilleur signal.vbs'
$uninstallRegistryPath = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WiFiMeilleurSignal'

$isAdministrator = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdministrator) {
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -Elevated' -f $PSCommandPath
    $process = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -eq 0) {
        Write-Host ''
        Write-Host 'Installation terminée pour tout le PC.' -ForegroundColor Green
        Write-Host 'Le contrôleur système est actif dès le démarrage de Windows.'
        Write-Host 'Les réseaux enregistrés ultérieurement seront également pris en compte.'
    }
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

if (-not (Test-Path -LiteralPath $installDirectory)) {
    New-Item -Path $installDirectory -ItemType Directory -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $dataDirectory)) {
    New-Item -Path $dataDirectory -ItemType Directory -Force | Out-Null
}

Remove-Item -LiteralPath $oldLauncher -Force -ErrorAction SilentlyContinue

$existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($null -ne $existingTask) {
    Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}
Stop-Controller
Start-Sleep -Seconds 1
Remove-LegacyDirectory -Path $legacyDirectory

foreach ($fileName in @('wifi_meilleur_signal.ps1', 'configuration.json', 'desinstaller.ps1', 'Desinstaller_WiFi_Meilleur_Signal.cmd', 'LISEZ_MOI.txt', 'icone_wifi.ico')) {
    $sourcePath = Join-Path $PSScriptRoot $fileName
    if (-not (Test-Path -LiteralPath $sourcePath)) {
        throw "Fichier d’installation manquant : $fileName"
    }
    $destinationPath = Join-Path $installDirectory $fileName
    if ($fileName -eq 'configuration.json' -and (Test-Path -LiteralPath $destinationPath)) {
        continue # Les réglages déjà choisis sont conservés.
    }
    Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
    Unblock-File -LiteralPath $destinationPath -ErrorAction SilentlyContinue
}

# Le choix est fondé sur le signal. Le basculement natif par priorité est donc
# désactivé pour éviter que Windows ne lutte contre le contrôleur.
$profilesOutput = @(& "$env:SystemRoot\System32\netsh.exe" wlan show profiles 2>&1)
$profileNames = foreach ($line in $profilesOutput) {
    if ($line -match '^\s+[^:]+:\s*(?<ProfileName>.+?)\s*$') {
        $profileName = $Matches.ProfileName.Trim()
        if ($profileName -and $profileName -notmatch '^<.*>$') {
            $profileName
        }
    }
}
foreach ($profileName in @($profileNames | Sort-Object -Unique)) {
    & "$env:SystemRoot\System32\netsh.exe" wlan set profileparameter "name=$profileName" autoSwitch=no | Out-Null
}

# Les futurs profils créés par les utilisateurs peuvent être enregistrés pour
# toute la machine et deviennent alors visibles par le contrôleur système.
& "$env:SystemRoot\System32\netsh.exe" wlan set createalluserprofile enabled=yes | Out-Null

$controllerPath = Join-Path $installDirectory 'wifi_meilleur_signal.ps1'
$arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "{0}" -DataDirectory "{1}"' -f $controllerPath, $dataDirectory
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arguments
# Second déclencheur : relance le contrôleur s'il s'est arrêté. Sans effet s'il tourne déjà.
$trigger = @(
    (New-ScheduledTaskTrigger -AtStartup),
    (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5))
)
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -Hidden -MultipleInstances IgnoreNew -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero)

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Choisit le réseau Wi-Fi enregistré ayant le signal le plus fort. Prend aussi en compte les profils ajoutés ultérieurement.' -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Start-Sleep -Seconds 2

$uninstallCommand = '"' + (Join-Path $installDirectory 'Desinstaller_WiFi_Meilleur_Signal.cmd') + '"'
$quietUninstallCommand = '"{0}" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "{1}"' -f "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe", (Join-Path $installDirectory 'desinstaller.ps1')
New-Item -Path $uninstallRegistryPath -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name DisplayName -Value 'Strongest WiFi Auto Switch' -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name DisplayVersion -Value '1.3.2' -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name Publisher -Value 'Alfly-Alyx' -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name InstallLocation -Value $installDirectory -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name DisplayIcon -Value (Join-Path $installDirectory 'icone_wifi.ico') -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name UninstallString -Value $uninstallCommand -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name QuietUninstallString -Value $quietUninstallCommand -PropertyType String -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name NoModify -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $uninstallRegistryPath -Name NoRepair -Value 1 -PropertyType DWord -Force | Out-Null

$task = Get-ScheduledTask -TaskName $taskName
if ($task.State -notin @('Running', 'Ready')) {
    throw "La tâche système a été créée mais son état est inattendu : $($task.State)"
}

Write-Host ''
Write-Host 'Installation système terminée.' -ForegroundColor Green
Write-Host "Programme : $installDirectory"
Write-Host "Tâche système : $taskName"
Write-Host "État : $($task.State)"
Write-Host 'Le contrôleur fonctionne même sans ouverture de session.'
Write-Host 'La liste des réseaux enregistrés est relue toutes les 10 secondes.'
Write-Host 'Le désinstalleur est enregistré dans les applications installées de Windows.'
