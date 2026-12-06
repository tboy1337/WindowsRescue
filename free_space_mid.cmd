@echo off
rem Preserve literal exclamation marks in the sibling script path.
rem LINT:IGNORE P003
setlocal EnableExtensions DisableDelayedExpansion
if not "%~2"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%2]==[] exit /b 2
if /i "%~1"=="/dryrun" goto :preview
if /i "%~1"=="-DryRun" goto :preview
if /i "%~1"=="-WhatIf" goto :preview
if not "%~1"=="" exit /b 2
rem Bracket form rejects a quoted-empty argument that the tilde modifier strips.
rem LINT:IGNORE SEC014
if not [%1]==[] exit /b 2
rem Tail transfer preserves the child status without CALL reparsing the path.
rem LINT:IGNORE W057
"%~dp0free_space_cleanup.cmd" mid

:preview
rem Tail transfer preserves the child status without CALL reparsing the path.
rem LINT:IGNORE W001,W057
"%~dp0free_space_cleanup.cmd" mid /dryrun
