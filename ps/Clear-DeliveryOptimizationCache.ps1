try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; exit 0 } catch { Write-Output $_.Exception.Message; exit 1 }
