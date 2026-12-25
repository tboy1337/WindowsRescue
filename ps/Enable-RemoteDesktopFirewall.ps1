try { Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }
