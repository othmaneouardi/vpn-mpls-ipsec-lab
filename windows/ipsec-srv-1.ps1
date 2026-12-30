# A lancer sur SRV-1, dans PowerShell en administrateur
# Usage : .\ipsec-srv-1.ps1 -Cle '<cle partagee>'   (la meme cle sur SRV-1 et SRV-2)
param([Parameter(Mandatory)][string]$Cle)

$regle = "Tunnel Banque"

# Nettoyage : permet de relancer le script sans doublons
Remove-NetIPsecRule -DisplayName $regle -ErrorAction SilentlyContinue
Remove-NetIPsecMainModeRule -DisplayName $regle -ErrorAction SilentlyContinue
Remove-NetIPsecPhase1AuthSet -DisplayName $regle -ErrorAction SilentlyContinue
Remove-NetIPsecMainModeCryptoSet -DisplayName $regle -ErrorAction SilentlyContinue
Remove-NetIPsecQuickModeCryptoSet -DisplayName $regle -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "IPsec Banque*" -ErrorAction SilentlyContinue

# Pare-feu : IKE (UDP 500 et 4500) et ESP (protocole 50) depuis l'autre site
New-NetFirewallRule -DisplayName "IPsec Banque IKE" -Direction Inbound -Protocol UDP -LocalPort 500,4500 -RemoteAddress 10.0.2.2 -Action Allow | Out-Null
New-NetFirewallRule -DisplayName "IPsec Banque ESP" -Direction Inbound -Protocol 50 -RemoteAddress 10.0.2.2 -Action Allow | Out-Null

# Phase 1 (IKE) : cle partagee, AES-256, SHA-256, groupe DH 14
$psk  = New-NetIPsecAuthProposal -Machine -PreSharedKey $cle
$auth = New-NetIPsecPhase1AuthSet -DisplayName $regle -Proposal $psk
$p1   = New-NetIPsecMainModeCryptoProposal -Encryption AES256 -Hash SHA256 -KeyExchange DH14
$mm   = New-NetIPsecMainModeCryptoSet -DisplayName $regle -Proposal $p1
New-NetIPsecMainModeRule -DisplayName $regle -LocalAddress 10.0.1.2 -RemoteAddress 10.0.2.2 -MainModeCryptoSet $mm.Name -Phase1AuthSet $auth.Name | Out-Null

# Phase 2 (IPsec) : ESP, AES-256, SHA-256
$p2 = New-NetIPsecQuickModeCryptoProposal -Encapsulation ESP -Encryption AES256 -ESPHash SHA256
$qm = New-NetIPsecQuickModeCryptoSet -DisplayName $regle -Proposal $p2

# Le tunnel : quel trafic chiffrer, et entre quelles extremites
New-NetIPsecRule -DisplayName $regle -Mode Tunnel `
  -LocalTunnelEndpoint 10.0.1.2 -RemoteTunnelEndpoint 10.0.2.2 `
  -LocalAddress 192.168.10.0/24,192.168.20.0/24 -RemoteAddress 192.168.30.0/24 `
  -InboundSecurity Require -OutboundSecurity Require `
  -KeyModule IKEv1 -Phase1AuthSet $auth.Name -QuickModeCryptoSet $qm.Name | Out-Null

Get-NetIPsecRule -DisplayName $regle | Format-List DisplayName, Enabled, Mode, PrimaryStatus
