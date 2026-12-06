try { if (Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop) { exit 2 }; exit 0 } catch { Write-Output ('Battery detection failed: ' + $_.Exception.Message); exit 1 }
