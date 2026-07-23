$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$BundledPython = Join-Path $env:USERPROFILE '.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
$PythonCommand = Get-Command python -ErrorAction SilentlyContinue

& "$PSScriptRoot\run_python_tests.ps1"

if ($PythonCommand) {
    $Python = $PythonCommand.Source
} elseif (Test-Path -LiteralPath $BundledPython) {
    $Python = $BundledPython
} else {
    throw 'Python 3 is required.'
}

& $Python "$PSScriptRoot\run_slang_check.py"
if ($LASTEXITCODE -eq 2) {
    Write-Warning 'pyslang is optional and not installed; SystemVerilog front-end check skipped.'
} elseif ($LASTEXITCODE -ne 0) {
    throw 'SystemVerilog front-end check failed.'
}

if ((Get-Command iverilog -ErrorAction SilentlyContinue) -and
    (Get-Command vvp -ErrorAction SilentlyContinue)) {
    & "$PSScriptRoot\run_iverilog.ps1"
} else {
    Write-Warning 'Icarus Verilog is not on PATH; RTL simulation skipped.'
}

Write-Host 'PASS: available pre-board checks completed.'
