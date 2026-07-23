$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Icarus = Get-Command iverilog -ErrorAction SilentlyContinue
$Vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $Icarus -or -not $Vvp) {
    throw 'Icarus Verilog is not installed or is not on PATH.'
}

Push-Location $ProjectRoot
try {
    & $Icarus.Source -g2012 -Wall -I tb -s tb_softmax_bf16 `
        -o work\tb_softmax_bf16.vvp `
        rtl\unsigned_divider.sv `
        rtl\softmax_exp_approx.sv `
        rtl\softmax_bf16.sv `
        tb\tb_softmax_bf16.sv
    if ($LASTEXITCODE -ne 0) { throw 'RTL compilation failed.' }
    & $Vvp.Source work\tb_softmax_bf16.vvp
    if ($LASTEXITCODE -ne 0) { throw 'RTL simulation failed.' }
} finally {
    Pop-Location
}
