$ErrorActionPreference='Stop'
$ip = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -eq '192.168.8.99' } | Select-Object -First 1
if (-not $ip) { Write-Host "NO_IP_192.168.8.99"; exit 0 }
Write-Host ("ALIAS=" + $ip.InterfaceAlias + " IFINDEX=" + $ip.InterfaceIndex)
$npf = & "C:\Program Files\Wireshark\dumpcap.exe" -D 2>$null
Write-Host "--- dumpcap -D ---"
$npf
