@echo off
rem Undoes bin\activate.bat: restores PROMPT and PATH, clears the env vars
rem it set. On PATH only while activated (see activate.bat), same as venv's
rem own Scripts\deactivate.bat.

if defined _OLD_VIRTUAL_PROMPT set "PROMPT=%_OLD_VIRTUAL_PROMPT%"
set "_OLD_VIRTUAL_PROMPT="

if defined _OLD_VIRTUAL_PATH set "PATH=%_OLD_VIRTUAL_PATH%"
set "_OLD_VIRTUAL_PATH="

set "VIRTUAL_ENV="
set "MAMBA_ROOT_PREFIX="
set "VIRTUAL_ENV_PROMPT="
