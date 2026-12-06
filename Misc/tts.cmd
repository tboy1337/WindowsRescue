@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "NODEFAULTCURRENTDIRECTORYINEXEPATH=1"
cd /d "%SystemRoot%\System32" || exit /b 1
if not defined TTS_MESSAGE (
    rem Only the fixed ASCII usage message goes to stderr, never the supplied text.
    rem LINT:IGNORE W011
    echo Set TTS_MESSAGE to the text to speak. 1>&2
    exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; if ([string]::IsNullOrWhiteSpace($env:TTS_MESSAGE)) { throw 'Set TTS_MESSAGE to the text to speak.' }; Add-Type -AssemblyName System.Speech; $voice = New-Object System.Speech.Synthesis.SpeechSynthesizer; try { $voice.Speak($env:TTS_MESSAGE) } finally { if ($voice -is [IDisposable]) { $voice.Dispose() } }"
exit /b %ERRORLEVEL%
