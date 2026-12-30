#!/bin/bash
# Usage :  sudo bash routeur.sh PE1 <carte_WAN1>  <carte_CORE1>
#          sudo bash routeur.sh P   <carte_CORE1> <carte_CORE2>
#          sudo bash routeur.sh PE2 <carte_WAN2>  <carte_CORE2>
set -e
[ "$(id -u)" = 0 ] || { echo "Lance le script avec sudo."; exit 1; }
ROLE=$1; A=$2; B=$3
case "$ROLE" in
  PE1) NA=wan1;  NB=core1 ;;
  P)   NA=core1; NB=core2 ;;
  PE2) NA=wan2;  NB=core2 ;;
  *)   echo "Usage : sudo bash routeur.sh PE1|P|PE2 carte1 carte2"; exit 1 ;;
esac
[ -n "$B" ] && [ "$A" != "$B" ] || { echo "Donne deux cartes différentes."; exit 1; }
for i in "$A" "$B"; do
  [ -e "/sys/class/net/$i" ] || { echo "Carte introuvable : $i (voir : ip -br link)"; exit 1; }
done
MACA=$(cat /sys/class/net/$A/address); MACB=$(cat /sys/class/net/$B/address)

# 1. Nom de la machine et identifiant unique (sinon deux clones reçoivent la même IP en DHCP)
hostnamectl set-hostname "$ROLE"
sed -i '/^127\.0\.1\.1/d' /etc/hosts; echo "127.0.1.1 $ROLE" >> /etc/hosts
rm -f /etc/machine-id /var/lib/dbus/machine-id; systemd-machine-id-setup >/dev/null

# 2. Noyau : modules MPLS et VRF, routage IP, table de labels
printf 'mpls_router\nmpls_iptunnel\nvrf\n' > /etc/modules-load.d/maquette.conf
cat > /etc/sysctl.d/90-maquette.conf <<S
net.ipv4.ip_forward = 1
net.ipv4.conf.all.rp_filter = 0
net.ipv4.conf.default.rp_filter = 0
S

# 3. Au démarrage : renommer les cartes, créer la VRF, activer MPLS côté cœur
{
cat <<S
#!/bin/bash
modprobe -a mpls_router mpls_iptunnel vrf
sysctl -qw net.mpls.platform_labels=100000
sysctl -qw net.mpls.ip_ttl_propagate=0
renommer() {
  for d in /sys/class/net/*; do
    n=\${d##*/}
    if [ -e "\$d/device" ] && [ "\$(cat \$d/address)" = "\$1" ] && [ "\$n" != "\$2" ]; then
      ip link set "\$n" down; ip link set "\$n" name "\$2"
    fi
  done
}
renommer $MACA $NA
renommer $MACB $NB
S
if [ "$ROLE" != P ]; then cat <<S
ip link show BANQUE >/dev/null 2>&1 || ip link add BANQUE type vrf table 10
ip link set BANQUE up
ip link set $NA master BANQUE
S
fi
for c in $NA $NB; do
  echo "sysctl -qw net.ipv4.conf.$c.rp_filter=0"
  case $c in core*) echo "sysctl -qw net.mpls.conf.$c.input=1" ;; esac
  echo "ip link set $c up"
done
} > /usr/local/sbin/maquette-reseau
chmod +x /usr/local/sbin/maquette-reseau
cat > /etc/systemd/system/maquette-reseau.service <<S
[Unit]
Description=Cartes, VRF et MPLS de la maquette
After=systemd-modules-load.service systemd-sysctl.service
Before=frr.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/maquette-reseau
[Install]
WantedBy=multi-user.target
S

# NetworkManager ne doit pas toucher aux cartes de la maquette
if [ -d /etc/NetworkManager/conf.d ]; then
  printf '[keyfile]\nunmanaged-devices=mac:%s;mac:%s;interface-name:BANQUE;interface-name:CLIENT_B;interface-name:lanb\n' "$MACA" "$MACB" > /etc/NetworkManager/conf.d/99-maquette.conf
fi

# 4. FRRouting : démons et configuration
sed -i 's/^ospfd=no/ospfd=yes/; s/^ldpd=no/ldpd=yes/; s/^bgpd=no/bgpd=yes/' /etc/frr/daemons
# délais plus longs : utile quand le PC est chargé au démarrage des VMs
grep -q '^watchfrr_options' /etc/frr/daemons || echo 'watchfrr_options="-T 90 -t 60"' >> /etc/frr/daemons
cp "$(dirname "$0")/$ROLE.conf" /etc/frr/frr.conf
chown frr:frr /etc/frr/frr.conf; chmod 640 /etc/frr/frr.conf

systemctl daemon-reload
systemctl enable maquette-reseau.service frr.service >/dev/null 2>&1
echo "$ROLE est prêt ($A devient $NA, $B devient $NB). Redémarre : sudo reboot"
