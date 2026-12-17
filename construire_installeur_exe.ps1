[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$sourceDirectory = Join-Path $PSScriptRoot 'source'
$sourceCodePath = Join-Path $PSScriptRoot 'Installer_Wifi_Meilleur_Signal.cs'
$manifestPath = Join-Path $PSScriptRoot 'Installer_Wifi_Meilleur_Signal.manifest'
$iconPath = Join-Path $sourceDirectory 'icone_wifi.ico'
$targetPath = Join-Path $PSScriptRoot 'Installer_Wifi_Meilleur_Signal.exe'
$frameworkRoot = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64'
$cscPath = Get-ChildItem -Path $frameworkRoot -Filter csc.exe -Recurse |
    Sort-Object FullName -Descending |
    Select-Object -First 1 -ExpandProperty FullName
$files = @(
    'Installer_WiFi_Meilleur_Signal.cmd',
    'installer.ps1',
    'wifi_meilleur_signal.ps1',
    'configuration.json',
    'desinstaller.ps1',
    'Desinstaller_WiFi_Meilleur_Signal.cmd',
    'LISEZ_MOI.txt',
    'icone_wifi.ico'
)

if (-not $cscPath) {
    throw 'Le compilateur .NET Framework de Windows est introuvable.'
}
foreach ($path in @($sourceCodePath, $manifestPath, $iconPath)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Fichier de fabrication manquant : $path"
    }
}

$compilerArguments = @(
    '/nologo',
    '/target:winexe',
    '/platform:anycpu',
    '/optimize+',
    ('/out:' + $targetPath),
    ('/win32manifest:' + $manifestPath),
    ('/win32icon:' + $iconPath),
    '/reference:System.dll',
    '/reference:System.Core.dll',
    '/reference:System.Windows.Forms.dll'
)

foreach ($fileName in $files) {
    $filePath = Join-Path $sourceDirectory $fileName
    if (-not (Test-Path -LiteralPath $filePath)) {
        throw "Fichier à intégrer manquant : $fileName"
    }
    $compilerArguments += '/resource:{0},payload.{1}' -f $filePath, $fileName
}
$compilerArguments += $sourceCodePath

Remove-Item -LiteralPath $targetPath -Force -ErrorAction SilentlyContinue
& $cscPath @compilerArguments
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $targetPath)) {
    throw "La compilation de l’installeur a échoué (code $LASTEXITCODE)."
}

$item = Get-Item -LiteralPath $targetPath
Write-Host "Installeur créé : $($item.FullName)"
Write-Host "Taille : $($item.Length) octets"
Write-Host "SHA256 : $((Get-FileHash -LiteralPath $targetPath -Algorithm SHA256).Hash)"
