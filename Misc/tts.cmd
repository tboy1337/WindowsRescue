@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
set "TTS_MESSAGE="
rem Bracket form treats a quoted empty argument as present so the payload can reject it.
rem LINT:IGNORE SEC014
if not [%1]==[] set "TTS_MESSAGE=%*"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -Command "$ErrorActionPreference = 'Stop'; $message = $env:TTS_MESSAGE; if (-not [string]::IsNullOrEmpty($message) -and $message.Length -ge 2 -and $message.StartsWith([string][char]34) -and $message.EndsWith([string][char]34)) { $message = $message.Substring(1, $message.Length - 2) }; if ([string]::IsNullOrWhiteSpace($message)) { $message = Read-Host 'Text to speak' }; if ([string]::IsNullOrWhiteSpace($message)) { throw 'Pass the text to speak, or type it when prompted.' }; Add-Type -AssemblyName System.Speech; $voice = New-Object System.Speech.Synthesis.SpeechSynthesizer; try { $voice.Speak($message) } finally { if ($voice -is [IDisposable]) { $voice.Dispose() } }"
exit /b %ERRORLEVEL%
