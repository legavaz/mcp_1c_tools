param(
    [string]$TargetPath = (Join-Path $env:USERPROFILE '.config\opencode\AGENTS.md'),
    [switch]$Force,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

function Write-Info([string]$Message) {
    if (-not $Quiet) { Write-Host $Message }
}

$source = Join-Path $PSScriptRoot 'global-AGENTS.md'
if (-not (Test-Path $source)) {
    throw "Не найден исходный файл: $source"
}

$sourceText = [IO.File]::ReadAllText($source, [Text.Encoding]::UTF8)

if (Test-Path $TargetPath) {
    $targetText = [IO.File]::ReadAllText($TargetPath, [Text.Encoding]::UTF8)
    if ($targetText -eq $sourceText) {
        Write-Info ("Уже актуально: " + $TargetPath)
        exit 0
    }
    if (-not $Force) {
        Write-Info ("Целевой файл отличается: " + $TargetPath)
        Write-Info "Он не перезаписан. Запустите с -Force, чтобы заменить его содержимое."
        exit 2
    }
}

$dir = Split-Path $TargetPath -Parent
if (-not (Test-Path $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}

[IO.File]::WriteAllText($TargetPath, $sourceText, (New-Object Text.UTF8Encoding($false)))

Write-Info ("Установлено: " + $TargetPath)
Write-Info "OpenCode подхватит изменения автоматически, перезапуск не нужен."
