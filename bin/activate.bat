@echo off
rem This file must be used from cmd.exe: "bin\activate.bat"
rem You cannot run this file from PowerShell -- use bin\Activate.ps1 instead.
rem
rem Activates the micromamba env that .\scripts\install.bat set up under
rem .\.runtime\.

set "_REPO_ROOT=%~dp0.."
set "VIRTUAL_ENV=%_REPO_ROOT%\.runtime\micromamba\envs\3dteethland"
set "MAMBA_ROOT_PREFIX=%_REPO_ROOT%\.runtime\micromamba"
set "_RUNTIME_DIR=%_REPO_ROOT%\.runtime"
set "_REPO_ROOT="

if not exist "%VIRTUAL_ENV%\python.exe" (
    echo env not found at %VIRTUAL_ENV% -- run .\scripts\install.bat first 1>&2
    set "VIRTUAL_ENV="
    set "_RUNTIME_DIR="
    exit /b 1
)

if defined _OLD_VIRTUAL_PROMPT set "PROMPT=%_OLD_VIRTUAL_PROMPT%"
if defined _OLD_VIRTUAL_PATH set "PATH=%_OLD_VIRTUAL_PATH%"

set "_OLD_VIRTUAL_PROMPT=%PROMPT%"
set "PROMPT=(3dteethland) %PROMPT%"

set "_OLD_VIRTUAL_PATH=%PATH%"
rem %_RUNTIME_DIR% carries the standalone micromamba.exe install.ps1
rem downloaded, separate from the env's own Scripts\. %~dp0 (this bin\
rem folder) goes on PATH too, so "deactivate" (bin\deactivate.bat) is a
rem plain command once activated, matching bin\activate / Activate.ps1.
set "PATH=%VIRTUAL_ENV%\Library\bin;%VIRTUAL_ENV%\Scripts;%VIRTUAL_ENV%;%_RUNTIME_DIR%;%~dp0;%PATH%"
set "_RUNTIME_DIR="

set "VIRTUAL_ENV_PROMPT=(3dteethland) "
