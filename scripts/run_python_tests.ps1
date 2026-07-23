$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$BundledPython = Join-Path $env:USERPROFILE '.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe'
$PythonCommand = Get-Command python -ErrorAction SilentlyContinue

if ($PythonCommand) {
    $Python = $PythonCommand.Source
} elseif (Test-Path -LiteralPath $BundledPython) {
    $Python = $BundledPython
} else {
    throw 'Python 3 with NumPy is required.'
}

& $Python "$ProjectRoot\model\softmax_reference.py" `
    --random-rows 1000 `
    --emit-vectors "$ProjectRoot\tb\vectors" `
    --report "$ProjectRoot\outputs\numerical_regression.csv"
