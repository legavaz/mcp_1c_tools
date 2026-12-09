param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'mcp-1c.launch.json'),
    [ValidateSet('auto', 'thin', 'thick')][string]$Client = 'auto',
    [int]$Port = 0,
    [int]$TimeoutSec = 300,
    [switch]$Restart,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

function Write-Info([string]$Message) {
    if (-not $Quiet) { Write-Host $Message }
}

function Get-Health([int]$P) {
    try {
        return Invoke-RestMethod ("http://127.0.0.1:" + $P + "/health") -TimeoutSec 2
    } catch {
        return $null
    }
}

if (-not (Test-Path $ConfigPath)) {
    throw "Config not found: $ConfigPath"
}

# Config is always read as UTF-8: user names may contain Cyrillic.
$cfg = [IO.File]::ReadAllText($ConfigPath, [Text.Encoding]::UTF8) | ConvertFrom-Json

if (-not $Port) { $Port = if ($cfg.port) { [int]$cfg.port } else { 6003 } }

$base = [string]$cfg.base
$user = [string]$cfg.user
$pass = [string]$cfg.password
$epf  = [string]$cfg.epf
$mode = if ($cfg.mode) { [string]$cfg.mode } else { 'embedded' }
if (-not $base -or -not $epf) { throw "Config must define 'base' and 'epf'" }

# Client selection:
#   auto  -> 1cestart.exe (uses the client type configured in 1C settings)
#   thin  -> 1cv8c.exe
#   thick -> 1cv8.exe
switch ($Client) {
    'thin'  { $exe = Join-Path ([string]$cfg.platformBin) '1cv8c.exe' }
    'thick' { $exe = Join-Path ([string]$cfg.platformBin) '1cv8.exe' }
    default { $exe = [string]$cfg.launcher }
}
if (-not $exe -or -not (Test-Path $exe)) { throw "Client executable not found: $exe" }

if ($Restart) {
    Get-CimInstance Win32_Process -Filter "Name='1cv8.exe' OR Name='1cv8c.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like ('*' + $base + '*') } |
        ForEach-Object {
            Write-Info ("Stopping PID=" + $_.ProcessId)
            Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        }
    Start-Sleep -Seconds 3
}

$health = Get-Health $Port
if ($health) {
    Write-Info ("Already running: " + ($health | ConvertTo-Json -Compress))
    exit 0
}

$log = Join-Path $env:TEMP ('mcp-1c-' + $Port + '.log')
Remove-Item $log -ErrorAction SilentlyContinue

$argList = @(
    'ENTERPRISE'
    ('/F"' + $base + '"')
    ('/N"' + $user + '"')
    ('/P"' + $pass + '"')
    ('/Execute"' + $epf + '"')
    ('/C"startup;mode=' + $mode + ';port=' + $Port + '"')
    '/DisableStartupDialogs'
    ('/Out"' + $log + '"')
)
if ($cfg.extraArgs) { $argList += @($cfg.extraArgs) }

$cmdLine = '"' + $exe + '" ' + ($argList -join ' ')

# Win32_Process.Create detaches the session from the current shell/job.
$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
    CommandLine      = $cmdLine
    CurrentDirectory = $base
}
if ($r.ReturnValue -ne 0) { throw "Failed to start process (Win32_Process.Create rc=$($r.ReturnValue))" }

Write-Info ("Launched: " + $exe + " (pid " + $r.ProcessId + "), base: " + $base)

for ($i = 1; $i -le $TimeoutSec; $i++) {
    Start-Sleep -Seconds 1
    $health = Get-Health $Port
    if ($health) {
        Write-Info ("HEALTH: " + ($health | ConvertTo-Json -Compress))
        exit 0
    }
    # NOTE: 1cestart.exe exits after handing over to the client process,
    # so process liveness must NOT be used as a stop condition.
    if (($i % 15) -eq 0) {
        Write-Info ("Still waiting for port " + $Port + " (" + $i + " s)...")
    }
}

Write-Info "Server did not answer on port $Port within $TimeoutSec s."
if (Test-Path $log) {
    Write-Info '--- /Out ---'
    Get-Content $log -Encoding UTF8 | Select-Object -First 20 | ForEach-Object { Write-Info $_ }
}
exit 1
