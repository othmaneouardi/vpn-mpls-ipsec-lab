# A lancer sur SRV-1, PowerShell en administrateur : adresse WAN et routes vers le reseau MPLS
# Usage : .\wan-srv-1.ps1 -MacWan '00-0C-29-XX-XX-XX'   (voir : Get-NetAdapter)
param([Parameter(Mandatory)][string]$MacWan)

$ip = "10.0.1.2"; $gw = "10.0.1.1"
$n = Get-NetAdapter | Where-Object MacAddress -eq $MacWan
if (-not $n) { Write-Host "Carte WAN introuvable"; Get-NetAdapter; exit 1 }
$a = $n.Name
Write-Host "Carte WAN : $a"
Get-NetRoute -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object NextHop -like "10.0.0.*" | ForEach-Object {
  Write-Host "Ancienne route supprimee : $($_.DestinationPrefix) via $($_.NextHop)"
  Remove-NetRoute -InputObject $_ -Confirm:$false -ErrorAction SilentlyContinue }
netsh routing ip delete persistentroute dest=192.168.30.0 mask=255.255.255.0 name="$a" nhop=10.0.0.2 | Out-Null
Get-NetIPAddress -InterfaceAlias $a -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
New-NetIPAddress -InterfaceAlias $a -IPAddress $ip -PrefixLength 30 | Out-Null
netsh routing ip add persistentroute dest=192.168.30.0 mask=255.255.255.0 name="$a" nhop=$gw metric=1 view=both | Out-Null
if (-not (Get-NetRoute -DestinationPrefix "192.168.30.0/24" -ErrorAction SilentlyContinue | Where-Object NextHop -eq $gw)) { New-NetRoute -DestinationPrefix "192.168.30.0/24" -InterfaceAlias $a -NextHop $gw | Out-Null }
netsh routing ip add persistentroute dest=10.0.2.0 mask=255.255.255.252 name="$a" nhop=$gw metric=1 view=both | Out-Null
if (-not (Get-NetRoute -DestinationPrefix "10.0.2.0/30" -ErrorAction SilentlyContinue | Where-Object NextHop -eq $gw)) { New-NetRoute -DestinationPrefix "10.0.2.0/30" -InterfaceAlias $a -NextHop $gw | Out-Null }
Enable-NetFirewallRule -Name "FPS-ICMP4-ERQ-In*" -ErrorAction SilentlyContinue
Get-NetIPAddress -AddressFamily IPv4 | Format-Table InterfaceAlias, IPAddress, PrefixLength
Get-NetRoute -AddressFamily IPv4 | Where-Object NextHop -ne "0.0.0.0" | Format-Table DestinationPrefix, NextHop, InterfaceAlias
