Get-NetAdapter | Select-Object Name, InterfaceDescription, Status, LinkSpeed, MacAddress | Format-Table -AutoSize
Write-Host "--- IPv4 ---"
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -like '192.168.8.*' } | Select-Object InterfaceAlias, IPAddress, PrefixLength | Format-Table -AutoSize
