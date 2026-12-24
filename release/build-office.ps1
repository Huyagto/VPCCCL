$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
& (Join-Path $root '.venv/Scripts/python.exe') (Join-Path $PSScriptRoot 'build_office.py')
if ($LASTEXITCODE -ne 0) { throw 'VPCC Office build or executable verification failed.' }
