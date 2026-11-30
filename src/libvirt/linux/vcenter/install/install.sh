#!/bin/sh
set -eu

# Runs on the build host. vCenter has no installer: the ISO carries an OVA
# whose system disk configures the appliance on its first boot, reading its
# OVF properties from guestinfo or, failing that, from
# /var/install/settings.json. ESXi is the only thing that can fill guestinfo,
# so this script writes the settings file into the system disk, boots the disk
# set once and waits for the deployment to finish. The VM is left running for
# guest.sh.
#
# Env: ISO_PATHS (space-separated, first match wins), ISO_CHECKSUM
#      (sha256:<hex>), OUTPUT_DIR, SETTINGS (JSON), DATA_DISKS (GiB,
#      space-separated), CPUS, MEMORY, PRIVILEGED_PASSWORD

# First boot installs a few hundred RPMs and configures every service
timeout=10800

work="$OUTPUT_DIR/disks"
mkdir -p "$work"

# Stop the VM if anything fails; on success it keeps running for guest.sh
on_exit() {
  rc=$?
  if [ "$rc" -ne 0 ] && [ -f "$OUTPUT_DIR/qemu.pid" ]; then
    kill "$(cat "$OUTPUT_DIR/qemu.pid")" 2>/dev/null || true
  fi
}
trap on_exit EXIT

##################
# Locate the ISO #
##################
iso=""
for src in $ISO_PATHS; do
  [ -f "$src" ] && iso="$src" && break
done
[ -n "$iso" ] || { echo "vCenter ISO not found in: $ISO_PATHS" >&2; exit 1; }

echo "${ISO_CHECKSUM#sha256:}  $iso" | sha256sum -c -

####################
# Unpack the disks #
####################
# The OVA (a tar) is streamed out of the ISO by its extents rather than copied
# to disk first. Only the system disk (disk1) and the install media (disk2) are
# kept: the rest of the OVF's disks are blank, and its small swap disk (disk3)
# is replaced by the larger blank one of the tiny size, like the OVF does.
extents="$(xorriso -indev "$iso" -find /vcsa -name '*.ova' -exec report_lba -- 2>/dev/null \
  | sed -n 's/^File data lba: *[0-9]* *, *\([0-9]*\) *, *\([0-9]*\) *,.*/\1 \2/p')"
[ -n "$extents" ] || { echo "No OVA under /vcsa on $iso" >&2; exit 1; }

echo "$extents" | while read -r start blocks; do
  dd if="$iso" bs=2048 skip="$start" count="$blocks" status=none
done | tar -x -C "$work" --wildcards '*-disk1.vmdk' '*-disk2.vmdk'

# The system disk stays raw so debugfs can edit it and merge-disks.sh can append to it
qemu-img convert -O raw "$work"/*-disk1.vmdk "$work/system.raw"
qemu-img convert -O qcow2 "$work"/*-disk2.vmdk "$work/install.qcow2"
rm -f "$work"/*.vmdk

n=0
for size in $DATA_DISKS; do
  n=$((n + 1))
  qemu-img create -q -f qcow2 "$work/data$(printf '%02d' "$n").qcow2" "${size}G"
done

############################
# Write the first boot set #
############################
# The root filesystem is the only LV of the system disk's LVM partition and
# starts at the PV's first extent, so debugfs can edit it in place through an
# offset (no root, loop devices or libguestfs)
part_start="$(sfdisk -J "$work/system.raw" \
  | jq -r '.partitiontable.partitions[] | select(.type == "E6D6D379-F507-44C2-A23C-238F2A3DF928") | .start')"
pe_start="$(dd if="$work/system.raw" bs=512 skip="$part_start" count=2048 status=none \
  | LC_ALL=C grep -a -m 1 -o 'pe_start = [0-9]*' | sed 's/.* //')"
root_fs="$work/system.raw?offset=$(( (part_start + pe_start) * 512 ))"
debugfs -R 'cat /etc/photon-release' "$root_fs" 2>/dev/null | grep -q Photon \
  || { echo "No root filesystem at $root_fs" >&2; exit 1; }

# Readable by root only: it holds the root and SSO passwords until 99-cleanup.sh drops them
printf '%s\n' "$SETTINGS" > "$work/settings.json"

# First boot checks the PNID with dig, which ignores /etc/hosts: it must
# resolve over DNS to one of the appliance's own (non-loopback) addresses.
# Nothing serves that for a DHCP address, so the appliance's dnsmasq
# (127.0.0.1, its first resolver; the stock dnsmasq.conf is rewritten during
# first boot and reads no conf-dir) answers the PNID with eth0's current
# address. That also keeps it right for every copy of the image, whatever address DHCP
# hands out.
pnid="$(printf '%s' "$SETTINGS" | jq -r '."appliance.net.pnid"')"
printf '[Service]\nExecStart=\nExecStart=/usr/sbin/dnsmasq -k --interface-name=%s,eth0\n' "$pnid" > "$work/dnsmasq-pnid.conf"

cat > "$work/debugfs.cmd" <<EOF
mkdir /etc/systemd/system/dnsmasq.service.d
write $work/dnsmasq-pnid.conf /etc/systemd/system/dnsmasq.service.d/pnid.conf
set_inode_field /etc/systemd/system/dnsmasq.service.d uid 0
set_inode_field /etc/systemd/system/dnsmasq.service.d gid 0
set_inode_field /etc/systemd/system/dnsmasq.service.d mode 040755
set_inode_field /etc/systemd/system/dnsmasq.service.d/pnid.conf uid 0
set_inode_field /etc/systemd/system/dnsmasq.service.d/pnid.conf gid 0
set_inode_field /etc/systemd/system/dnsmasq.service.d/pnid.conf mode 0100644
mkdir /var/install
write $work/settings.json /var/install/settings.json
set_inode_field /var/install uid 0
set_inode_field /var/install gid 0
set_inode_field /var/install/settings.json uid 0
set_inode_field /var/install/settings.json gid 0
set_inode_field /var/install/settings.json mode 0100600
EOF
debugfs -w -f "$work/debugfs.cmd" "$root_fs" >/dev/null
rm -f "$work/settings.json" "$work/dnsmasq-pnid.conf" "$work/debugfs.cmd"
debugfs -R 'cat /etc/systemd/system/dnsmasq.service.d/pnid.conf' "$root_fs" 2>/dev/null | grep -q -- "--interface-name=$pnid,eth0" \
  || { echo "Failed to write the dnsmasq PNID drop-in" >&2; exit 1; }
debugfs -R 'cat /var/install/settings.json' "$root_fs" 2>/dev/null | jq -e 'has("appliance.net.pnid")' >/dev/null \
  || { echo "Failed to write /var/install/settings.json" >&2; exit 1; }

##############
# First boot #
##############
free_port() {
  python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}
ssh_port="$(free_port)"
vami_port="$(free_port)"
vnc_port="$(python3 -c '
import socket
for port in range(5900, 6000):
    try:
        socket.socket().bind(("0.0.0.0", port))
    except OSError:
        continue
    print(port)
    break
')"
printf 'SSH_PORT=%s\nVAMI_PORT=%s\n' "$ssh_port" "$vami_port" > "$OUTPUT_DIR/vm.env"

# First boot finds its disks by name: sda is the system disk, sdb the install
# media (cap-firstboot.sh mounts /dev/sdb), sdc swap, then each blank disk in
# turn gets the next volume group. PVSCSI controllers (a driver built into
# the appliance's kernel, as its initrd has no virtio modules) keep them in
# that order. The Linux driver only scans targets 0-15, so the 17th disk
# (vg_lvm_snapshot) goes on a second controller, which enumerates after the
# first; without it the disks miss the tiny layout's 579 GB and first boot
# fails its storage size check.
set -- \
  -drive if=none,id=d0,format=raw,file="$work/system.raw",discard=unmap \
  -device scsi-hd,bus=scsi0.0,scsi-id=0,drive=d0,bootindex=0 \
  -drive if=none,id=d1,format=qcow2,file="$work/install.qcow2",readonly=on \
  -device scsi-hd,bus=scsi0.0,scsi-id=1,drive=d1
id=2
for disk in "$work"/data*.qcow2; do
  set -- "$@" \
    -drive if=none,id=d$id,format=qcow2,file="$disk",discard=unmap,detect-zeroes=unmap \
    -device scsi-hd,bus=scsi$((id / 16)).0,scsi-id=$((id % 16)),drive=d$id
  id=$((id + 1))
done

# vmport=off: QEMU's partial VMware backdoor would have vmtoolsd probe for guestinfo.
# -uuid: vpxd copies the SMBIOS system UUID (/sys/class/dmi/id/product_uuid,
# absent unless QEMU is given one) on every boot and fails first boot without
# it; libvirt always sets one
qemu-system-x86_64 \
  -name vcenter-firstboot \
  -machine q35,accel=kvm,vmport=off -cpu host -smp "$CPUS" -m "$MEMORY" \
  -uuid "$(cat /proc/sys/kernel/random/uuid)" \
  -device pvscsi,id=scsi0 -device pvscsi,id=scsi1 \
  "$@" \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:$ssh_port-:22,hostfwd=tcp:127.0.0.1:$vami_port-:5480 \
  -device vmxnet3,netdev=net0 \
  -vnc "0.0.0.0:$((vnc_port - 5900))" \
  -daemonize -pidfile "$OUTPUT_DIR/qemu.pid"
echo "Console: vnc://0.0.0.0:$vnc_port"

# The appliance management API answers once first boot has set the root
# password, which it does early; its deployment state ends at CONFIGURED
echo "Waiting up to ${timeout}s for first boot to deploy vCenter..."
deadline=$(( $(date +%s) + timeout ))
last=""
while :; do
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "vCenter was not deployed within ${timeout}s" >&2
    exit 1
  fi
  kill -0 "$(cat "$OUTPUT_DIR/qemu.pid")" 2>/dev/null || { echo "QEMU exited" >&2; exit 1; }

  if status="$(curl -sfk -u "root:$PRIVILEGED_PASSWORD" "https://127.0.0.1:$vami_port/rest/vcenter/deployment")"; then
    state="$(printf '%s' "$status" | jq -r '(.value // .) | .state // empty')"
    message="$(printf '%s' "$status" | jq -r '(.value // .) | .progress.message.default_message // empty')"
    [ "$state: $message" = "$last" ] || { echo "$state: $message"; last="$state: $message"; }
    case "$state" in
      CONFIGURED) break ;;
      FAILED | QUESTION_RAISED)
        printf '%s\n' "$status" | jq . >&2
        echo "First boot stopped; see /var/log/firstboot/ on the appliance" >&2
        exit 1
        ;;
    esac
  fi
  sleep 30
done
