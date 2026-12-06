& winget.exe upgrade --all --accept-package-agreements --accept-source-agreements --disable-interactivity *>&1 | Tee-Object -FilePath $env:WINGET_LOG | Out-Host; exit $LASTEXITCODE
