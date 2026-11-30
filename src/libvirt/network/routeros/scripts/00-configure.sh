#!/bin/sh
set -eu

# Runs on the build host; configures CHR through its REST API (rest.sh)

: "${QEMU_MONITOR:?}" "${HOSTNAME:?}" "${PRIVILEGED_PASSWORD:?}" "${BOOT_SCRIPT_FILE:?}" "${FIRSTBOOT_SCRIPT_FILE:?}"
ROS_PASSWORD=""
. "${REST_SH:?}"

# First boot grows the disk and reboots once
echo "Waiting for the REST API on $ROS_URL"
i=0
until ros GET /system/resource >/dev/null 2>&1; do
  i=$((i + 1))
  [ $i -lt 150 ] || { echo "no REST API after 300s" >&2; exit 1; }
  sleep 2
done
# The API answers before every menu is ready: a write this early can fail
# with 400
sleep 10
ros GET /system/resource | jq -c '{version, "board-name", "total-hdd-space"}'

############
# Identity #
############
ros POST /system/identity/set "$(jq -nc --arg n "$HOSTNAME" '{name: $n}')"

######################################################################
# WAN: CHR's own DHCP client on ether1, tagged as the image's        #
######################################################################
id=$(ros_id /ip/dhcp-client interface ether1)
if [ -n "$id" ]; then
  ros PATCH "/ip/dhcp-client/$id" '{"comment": "WAN"}' >/dev/null
else
  ros PUT /ip/dhcp-client '{"interface": "ether1", "comment": "WAN"}' >/dev/null
fi

##########################################################################
# Boot scripts. RouterOS binds each interface to its NIC's MAC, so every #
# new VM (new MACs) and every recreated NIC would otherwise show up as   #
# new interfaces (ether4, ether5, ...) next to the missing old ones, with #
# the WAN DHCP client left on a missing ether1.                          #
# boot names the NICs ether1, ether2, ... in PCI order (WAN first)       #
# and puts the WAN DHCP client back on ether1 on every boot.             #
# firstboot makes each new VM its own SSH host key, once.                #
##########################################################################
for name in boot firstboot; do
  case $name in
    boot) file=$BOOT_SCRIPT_FILE ;;
    *) file=$FIRSTBOOT_SCRIPT_FILE ;;
  esac
  ros PUT /system/script "$(jq -nc --arg n "$name" --rawfile s "$file" \
    '{name: $n, source: $s, policy: "read,write,policy,test,sensitive", comment: "from the Packer template"}')" >/dev/null
  ros PUT /system/scheduler "$(jq -nc --arg n "$name" \
    '{name: $n, "start-time": "startup", interval: "0s", "on-event": ("/system script run " + $n), policy: "read,write,policy,test,sensitive"}')" >/dev/null
done

# Try boot now: it must leave this VM's interfaces as they are
ros POST /system/script/run '{"number": "boot"}' >/dev/null
ros GET /interface/ethernet | jq -c '.[] | {name, "default-name"}'

############
# Services #
############
# Telnet and FTP send the password in the clear; SSH, WebFig/REST (HTTP),
# Winbox and the API stay
for svc in telnet ftp; do
  id=$(ros_id /ip/service name "$svc")
  [ -z "$id" ] || ros PATCH "/ip/service/$id" '{"disabled": "true"}' >/dev/null
done

##########################################
# admin's password (last: REST needs it) #
##########################################
ros POST /user/set "$(jq -nc --arg p "$PRIVILEGED_PASSWORD" '{numbers: "admin", password: $p}')" >/dev/null
ROS_PASSWORD=$PRIVILEGED_PASSWORD
ros GET /system/identity
