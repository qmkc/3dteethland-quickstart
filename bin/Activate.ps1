<#
.Synopsis
Activate the micromamba env that .\scripts\install.bat set up under
.\.runtime\, for the current PowerShell session.

.Description
Pushes the env's python.exe (and its Scripts\ dir) to the front of
$Env:PATH and sets the prompt to show you're in it. Mirrors venv's own
Activate.ps1 (see .venv\Scripts\Activate.ps1) -- deactivate the same way,
by running `deactivate`.
#>

function global:deactivate ([switch]$NonDestructive) {
    if (Test-Path -Path Function:_OLD_VIRTUAL_PROMPT) {
        Copy-Item -Path Function:_OLD_VIRTUAL_PROMPT -Destination Function:prompt
        Remove-Item -Path Function:_OLD_VIRTUAL_PROMPT
    }

    if (Test-Path -Path Env:_OLD_VIRTUAL_PATH) {
        Copy-Item -Path Env:_OLD_VIRTUAL_PATH -Destination Env:PATH
        Remove-Item -Path Env:_OLD_VIRTUAL_PATH
    }

    if (Test-Path -Path Env:VIRTUAL_ENV) {
        Remove-Item -Path Env:VIRTUAL_ENV
    }
    if (Test-Path -Path Env:VIRTUAL_ENV_PROMPT) {
        Remove-Item -Path Env:VIRTUAL_ENV_PROMPT
    }

    if (-not $NonDestructive) {
        Remove-Item -Path function:deactivate
    }
}

# Deactivate any currently active env first, but keep the function around.
deactivate -NonDestructive

$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Definition)
$RuntimeDir = Join-Path $ProjectRoot ".runtime"
$EnvDir = Join-Path $RuntimeDir "micromamba\envs\3dteethland"

if (-not (Test-Path (Join-Path $EnvDir "python.exe"))) {
    Write-Error "env not found at $EnvDir -- run .\scripts\install.bat first"
    Remove-Item -Path function:deactivate
    exit 1
}

$env:VIRTUAL_ENV = $EnvDir

if (-not $Env:VIRTUAL_ENV_DISABLE_PROMPT) {
    function global:_OLD_VIRTUAL_PROMPT { "" }
    Copy-Item -Path function:prompt -Destination function:_OLD_VIRTUAL_PROMPT

    function global:prompt {
        Write-Host -NoNewline -ForegroundColor Green "(3dteethland) "
        _OLD_VIRTUAL_PROMPT
    }
    $env:VIRTUAL_ENV_PROMPT = "3dteethland"
}

Copy-Item -Path Env:PATH -Destination Env:_OLD_VIRTUAL_PATH
# $RuntimeDir carries the standalone micromamba.exe install.ps1 downloaded
# (install.ps1's $MicromambaExe), separate from the env's own directory.
$Env:PATH = "$EnvDir\Scripts$([System.IO.Path]::PathSeparator)$EnvDir$([System.IO.Path]::PathSeparator)$RuntimeDir$([System.IO.Path]::PathSeparator)$Env:PATH"
