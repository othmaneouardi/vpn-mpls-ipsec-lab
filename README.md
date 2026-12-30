# VPN/MPLS + IPsec : interconnexion sécurisée de deux sites

Maquette d'un réseau d'opérateur **MPLS L3VPN** (OSPF, LDP, MP-BGP, VRF) qui relie le siège et l'agence d'une banque fictive, avec un **tunnel IPsec** de bout en bout par-dessus.

> **In short:** an MPLS L3VPN lab built with FRRouting on Ubuntu and Windows Server 2019. Packet captures on the provider router show that MPLS isolates customer traffic but does not encrypt it, and that adding an IPsec tunnel fixes this.

## La question

Un VPN/MPLS suffit-il à protéger les données d'une banque ? **Non.** Il isole le client, mais l'opérateur peut lire le trafic. La capture sur le routeur `P` le montre :

```text
# Sans IPsec : adresses privées et protocole visibles
MPLS (label 16) (label 80) IP 192.168.10.1 > 192.168.30.1: ICMP echo request

# Avec IPsec : seules les extrémités du tunnel sont visibles
MPLS (label 16) (label 80) IP 10.0.1.2 > 10.0.2.2: ESP(spi=0x1f2cc942,seq=0x14)
```

![Contenu du paquet sans et avec IPsec](docs/images/packet-with-without-ipsec.png)

## Topologie

```mermaid
flowchart TB
  L1["LAN1 · LAN2<br/>192.168.10.0/24<br/>192.168.20.0/24"] --- S1["SRV-1 (CE)<br/>Siège"]
  S1 -- "10.0.1.0/30" --- PE1
  subgraph OP["Opérateur MPLS · AS 65000"]
    PE1["PE1<br/>1.1.1.1"] -- "172.16.1.0/30" --- P["P<br/>2.2.2.2"]
    P -- "172.16.2.0/30" --- PE2["PE2<br/>3.3.3.3"]
  end
  PE2 -- "10.0.2.0/30" --- S2["SRV-2 (CE)<br/>Agence"]
  S2 --- L3["LAN3<br/>192.168.30.0/24"]
```

| Élément | Choix |
|---|---|
| Routeurs opérateur | Ubuntu 24.04, FRRouting 8.4.4, 512 Mo de RAM chacun |
| Cœur | OSPF zone 0, LDP |
| VPN client | VRF `BANQUE`, MP-BGP, RD/RT `65000:10` |
| Routeurs client (CE) | Windows Server 2019 (RRAS), routes statiques |
| IPsec | Mode tunnel, IKEv1, ESP, AES-256, SHA-256, DH 14 |
| Virtualisation | VMware Workstation Pro 17 (LAN Segments) |

### Trajet d'un paquet

![Labels MPLS de SRV-1 à SRV-2](docs/images/label-path.png)

## Résultats

| Critère | Sans IPsec | Avec IPsec |
|---|---|---|
| Paquets reçus | 60 / 60 | 30 / 30 |
| Temps moyen | 2 ms | 2 ms (30 ms pour le premier) |
| Vu par l'opérateur | `192.168.10.1 > 192.168.30.1`, ICMP | `10.0.1.2 > 10.0.2.2`, ESP |
| Taille du paquet IP | 60 octets | 124 octets |

Preuves dans [`results/`](results) : état de PE1 et PE2 (OSPF, LDP, BGP, VRF) et captures `tcpdump` sur P. Associations de sécurité vues sur SRV-1 : [capture d'écran](docs/images/ipsec-sa.jpg).

## Reproduire la maquette

**1. Réseau VMware.** Créer les LAN Segments `WAN1`, `CORE1`, `CORE2`, `WAN2`, puis trois VM Ubuntu avec une carte NAT et deux cartes sur ces segments. `go.sh` reconnaît chaque routeur par ses adresses MAC :

| VM | Carte 1 | Carte 2 |
|---|---|---|
| PE1 | `00:50:56:00:01:01` (WAN1) | `00:50:56:00:01:02` (CORE1) |
| P | `00:50:56:00:02:01` (CORE1) | `00:50:56:00:02:02` (CORE2) |
| PE2 | `00:50:56:00:03:01` (WAN2) | `00:50:56:00:03:02` (CORE2) |

**2. Routeurs.** Sur chaque VM Ubuntu, dans `routers/` :

```bash
sudo bash go.sh && sudo reboot
```

**3. Serveurs Windows.** PowerShell en administrateur, sur SRV-1 (même chose sur SRV-2 avec les scripts `srv-2`) :

```powershell
.\wan-srv-1.ps1 -MacWan '00-0C-29-XX-XX-XX'
Set-NetFirewallProfile -All -Enabled True   # sans le pare-feu, la règle IPsec n'est pas appliquée
.\ipsec-srv-1.ps1 -Cle '<clé partagée>'
```

**4. Vérifier.**

```bash
sudo vtysh -c 'show mpls ldp neighbor' -c 'show ip route vrf BANQUE'   # PE1, PE2
sudo tcpdump -n -i core1 mpls                                          # P
```

## Ce que nous avons appris

La règle IPsec était « active », mais le trafic passait toujours en clair : le pare-feu Windows était désactivé, donc la règle n'était pas appliquée. Seule la capture sur `P` l'a révélé. Une configuration « OK » ne prouve rien tant que le trafic n'est pas vérifié.

## Limites

- Tests faits entre les deux serveurs ; les postes clients n'ont pas été testés.
- Un seul routeur `P` (pas de redondance) et pas de QoS.
- IKEv1 avec clé partagée : acceptable en laboratoire. En production, utiliser IKEv2 et des certificats.

## Auteurs

Mini-projet du module Technologies WAN, EST de Fès, filière Gestion des Réseaux et Sécurité, 2026-2027.

Othmane Ouardi, Ismail Ouachan, Reda Zorgane.
