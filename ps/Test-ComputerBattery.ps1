if (Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue) { exit 2 } else { exit 0 }
