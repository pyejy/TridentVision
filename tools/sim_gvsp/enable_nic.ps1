$ErrorActionPreference='Continue'
Enable-NetAdapter -Name "以太网 3" -Confirm:$false
Start-Sleep -Seconds 2
Get-NetAdapter -Name "以太网 3" | Select-Object Name, Status, LinkSpeed
