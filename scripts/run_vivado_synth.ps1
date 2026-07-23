$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Vivado = Get-Command vivado -ErrorAction SilentlyContinue

if (-not $Vivado) {
    throw 'Vivado is not installed or its settings script has not been loaded.'
}

Push-Location $ProjectRoot
try {
    & $Vivado.Source -mode batch -source scripts\vivado_synth.tcl -notrace
    if ($LASTEXITCODE -ne 0) { throw 'Vivado synthesis failed.' }
} finally {
    Pop-Location
}
