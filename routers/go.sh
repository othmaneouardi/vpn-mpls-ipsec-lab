#!/bin/bash
# Installe FRRouting puis configure PE1, P ou PE2 selon les adresses MAC des cartes.
# Usage : sudo bash go.sh
[ "$(id -u)" = 0 ] || { echo "Lance : sudo bash $0"; exit 1; }
D=$(cd "$(dirname "$0")" && pwd)
carte() { for d in /sys/class/net/*; do [ -e "$d/device" ] && [ "$(cat $d/address)" = "$1" ] && basename "$d"; done; }
for x in "PE1 01" "P 02" "PE2 03"; do
  set -- $x; A=$(carte 00:50:56:00:$2:01); B=$(carte 00:50:56:00:$2:02)
  [ -n "$A" ] && [ -n "$B" ] && { R=$1; break; }
done
[ -n "$R" ] || { echo "Cartes de la maquette introuvables :"; ip -br link; exit 1; }
echo "== Machine reconnue : $R ($A, $B)"
if ! command -v vtysh >/dev/null || ! command -v tcpdump >/dev/null; then
  echo "== Installation de FRRouting"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update && apt-get -o DPkg::Lock::Timeout=300 install -y frr frr-pythontools tcpdump traceroute || { echo "ECHEC installation : verifie Internet"; exit 1; }
fi
modprobe -a mpls_router mpls_iptunnel vrf || { echo "ECHEC modules MPLS"; exit 1; }
[ -n "$SUDO_USER" ] && usermod -aG frrvty "$SUDO_USER"
systemctl set-default multi-user.target >/dev/null 2>&1    # sans bureau : moins de RAM
mkdir -p /opt/maquette; cp "$D"/*.sh "$D"/*.conf /opt/maquette/
bash /opt/maquette/routeur.sh "$R" "$A" "$B" && echo "== TERMINE : $R"
