#!/bin/sh
set -eu

# Runs on the build host, on the finished image, before post-process.sh.
# The combined image's root partition is about 100 MB. Grow it, and its ext4,
# into the rest of the disk. This has to happen offline: OpenWrt mounts the
# root as /dev/root, and the kernel aborts an online resize of its ext4 partway
# (EXT4-fs: error -22 during file system resize). sfdisk and resize2fs work on
# raw copies of the image and of the partition, so no root or loop devices are
# needed. (resize2fs on "image?offset=" would truncate the image to the
# filesystem's size, cutting off the end of the disk.)
#
# Env: IMAGE (the build's qcow2)

: "${IMAGE:?}"
raw="${IMAGE%.qcow2}.raw"
part="${IMAGE%.qcow2}.part"
trap 'rm -f "$raw" "$part"' EXIT

qemu-img convert -O raw "$IMAGE" "$raw"

# Partition 2 is the root; the GPT's backup header moves to the end of the
# resized disk first
sfdisk --relocate gpt-bak-std "$raw"
printf ',+\n' | sfdisk -q -N 2 "$raw"

start=$(sfdisk -d "$raw" | sed -n 's|^.*2 : start= *\([0-9]*\), size= *\([0-9]*\),.*$|\1|p')
size=$(sfdisk -d "$raw" | sed -n 's|^.*2 : start= *\([0-9]*\), size= *\([0-9]*\),.*$|\2|p')
dd if="$raw" of="$part" bs=4M iflag=skip_bytes,count_bytes skip=$((start * 512)) count=$((size * 512)) conv=sparse status=none
[ "$(stat -c %s "$part")" -eq $((size * 512)) ]

# e2fsck exits 1 when it fixed something: before the resize, the image's inode
# bitmap padding; after it, the resize inode's i_size, which resize2fs leaves
# short on a large grow. The last check must find nothing.
e2fsck -fy "$part" || [ $? -eq 1 ]
resize2fs "$part"
e2fsck -fy "$part" || [ $? -eq 1 ]
e2fsck -fn "$part"
# Every block goes back, zeros included (sparse writing would leave stale data
# wherever the resize zeroed a block)
dd if="$part" of="$raw" bs=4M oflag=seek_bytes seek=$((start * 512)) conv=notrunc status=none
sfdisk -V "$raw"

qemu-img convert -O qcow2 "$raw" "$IMAGE"
