if ((Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain) { exit 2 } else { exit 0 }
