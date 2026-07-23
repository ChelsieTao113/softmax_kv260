$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Vivado = Get-Command vivado -ErrorAction SilentlyContinue

if (-not $Vivado) {
    throw 'Vivado is not installed or its settings script has not been loaded.'
}

Push-Location $ProjectRoot
try {
    & $Vivado.Source -mode batch -source scripts\package_ip_kv260.tcl -notrace
    if ($LASTEXITCODE -ne 0) { throw 'KV260 IP packaging failed.' }
} finally {
    Pop-Location
}
