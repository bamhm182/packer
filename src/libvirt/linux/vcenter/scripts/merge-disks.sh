#!/bin/sh
set -eu

# Runs on the build host. First boot gives each of vCenter's volume groups a
# disk of its own, but a VM image has only one root disk. LVM
# finds its PVs by their labels, not by device, so each data disk's contents
# are copied into a new partition at the end of the system disk; the install
# media is only read during first boot and is dropped.
#
# Env: OUTPUT_DIR, IMAGE

work="$OUTPUT_DIR/disks"
pid="$(cat "$OUTPUT_DIR/qemu.pid")"

# 99-cleanup.sh started the power off; stopping vCenter's services takes a while
timeout=1200
deadline=$(( $(date +%s) + timeout ))
while kill -0 "$pid" 2>/dev/null; do
  if [ "$(date +%s)" -ge "$deadline" ]; then
    kill "$pid" 2>/dev/null || true
    echo "The appliance did not power off within ${timeout}s" >&2
    exit 1
  fi
  sleep 10
done

raw="$work/system.raw"
size="$(stat -c %s "$raw")"
for disk in "$work"/data*.qcow2; do
  size=$(( size + $(qemu-img info --output=json "$disk" | jq '."virtual-size"') ))
done

# Grow the disk (1 MiB spare for the backup GPT) and move the backup GPT to its new end
truncate -s $(( size + 1048576 )) "$raw"
sfdisk -q --relocate gpt-bak-std "$raw"

for disk in "$work"/data*.qcow2; do
  bytes="$(qemu-img info --output=json "$disk" | jq '."virtual-size"')"
  echo "size=$(( bytes / 512 )), type=E6D6D379-F507-44C2-A23C-238F2A3DF928" | sfdisk -q --append "$raw"
  start="$(sfdisk -J "$raw" | jq '.partitiontable.partitions[-1].start')"
  qemu-img convert -n -f qcow2 "$disk" --target-image-opts \
    "driver=raw,offset=$(( start * 512 )),size=$bytes,file.driver=file,file.filename=$raw"
  rm -f "$disk"
done

qemu-img convert -f raw -O qcow2 "$raw" "$IMAGE"
rm -rf "$work" "$OUTPUT_DIR/qemu.pid" "$OUTPUT_DIR/vm.env"
