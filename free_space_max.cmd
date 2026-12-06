@echo off
call "%~dp0free_space_cleanup.cmd" max
exit /b %ERRORLEVEL%
