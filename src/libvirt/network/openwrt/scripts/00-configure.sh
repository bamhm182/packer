#!/bin/sh
set -eu

: "${HOSTNAME:?}" "${PRIVILEGED_PASSWORD:?}"

#################
# root password #
#################
# Logged in with none so far; dropbear refuses password logins from here on
# for any other password
printf '%s\n%s\n' "${PRIVILEGED_PASSWORD}" "${PRIVILEGED_PASSWORD}" | passwd root

##############
# Packages   #
##############
# qemu-ga: lets the host find the VM's address.
# luci-ssl: LuCI over HTTPS
# (uhttpd makes a self-signed certificate on its first start).
apk update
apk add qemu-ga luci-ssl
/etc/init.d/qemu-ga enable

############
# Hostname #
############
uci set system.@system[0].hostname="${HOSTNAME}"
uci commit system

############################################
# WAN on eth0 (the only NIC), no LAN       #
############################################
# The image's default LAN (br-lan on eth0) goes, with its DHCP server and
# firewall zone. LANs can be added on eth1..eth3.
uci -q delete network.lan || true
for s in $(uci -q -X show network | sed -n "s/^network\.\([^.=]*\)\.name='br-lan'$/\1/p"); do
  uci delete "network.${s}"
done
uci set network.wan=interface
uci set network.wan.device=eth0
uci set network.wan.proto=dhcp
uci set network.wan6=interface
uci set network.wan6.device=eth0
uci set network.wan6.proto=dhcpv6
uci commit network

uci -q delete dhcp.lan || true
uci commit dhcp

for s in $(uci -q -X show firewall | sed -n "s/^firewall\.\([^.=]*\)\.name='lan'$/\1/p"); do
  uci delete "firewall.${s}"
done
# Its forwarding to WAN, and the stock rules that forward to it from WAN
# (Allow-IPSec-ESP, Allow-ISAKMP), which fw4 would otherwise skip with a warning
for s in $(uci -q -X show firewall | sed -n "s/^firewall\.\([^.=]*\)\.\(src\|dest\)='lan'$/\1/p" | sort -u); do
  uci delete "firewall.${s}"
done

# SSH and the web UI answer on WAN.
uci set firewall.ssh_wan=rule
uci set firewall.ssh_wan.name='SSH on WAN'
uci set firewall.ssh_wan.src=wan
uci set firewall.ssh_wan.proto=tcp
uci set firewall.ssh_wan.dest_port=22
uci set firewall.ssh_wan.target=ACCEPT
uci set firewall.webui_wan=rule
uci set firewall.webui_wan.name='Web UI on WAN'
uci set firewall.webui_wan.src=wan
uci set firewall.webui_wan.proto=tcp
uci set firewall.webui_wan.dest_port='80 443'
uci set firewall.webui_wan.target=ACCEPT
uci commit firewall

#################
# SSH and LuCI  #
#################
# dropbear on every interface, root with a password
uci -q delete dropbear.@dropbear[0].Interface || true
uci set dropbear.@dropbear[0].PasswordAuth=on
uci set dropbear.@dropbear[0].RootPasswordAuth=on
uci commit dropbear

# uhttpd refuses requests from public addresses to a private one (WAN on
# Clear is private address space), and HTTP goes to HTTPS
uci set uhttpd.main.rfc1918_filter=0
uci set uhttpd.main.redirect_https=1
uci commit uhttpd

# eth0 moves from LAN to WAN; the provisioner expects the disconnect
reboot
