#!/bin/sh
set -eu

# Runs on the build host. Talos has no installer: the Image Factory's metal
# disk image is an installed system waiting in maintenance mode for a machine
# config. This fetches it, checks it against the pinned sum and grows it to
# DISK_SIZE; Talos creates its STATE and EPHEMERAL partitions in the free space
# once it is given a config.
#
# Env: IMAGE_URLS (space-separated paths/URLs, first match wins), IMAGE_TARGET,
#      IMAGE_CHECKSUM (sha256:<hex>), IMAGE, DISK_SIZE (MB)

# Scratch space next to the image rather than in /tmp: the raw image is
# DISK_SIZE (sparse)
mkdir -p "$(dirname "$IMAGE")"
work="$(mktemp -d "$(dirname "$IMAGE")/image.XXXXXX")"
trap 'rm -rf "$work"' EXIT

####################
# Locate the image #
####################
src_image=""
for src in $IMAGE_URLS; do
  case "$src" in
    http://* | https://*)
      mkdir -p "$(dirname "$IMAGE_TARGET")"
      curl -fL --retry 3 -o "$IMAGE_TARGET.part" "$src" && mv "$IMAGE_TARGET.part" "$IMAGE_TARGET" && src_image="$IMAGE_TARGET" && break
      ;;
    *)
      [ -f "$src" ] && src_image="$src" && break
      ;;
  esac
done
[ -n "$src_image" ] || { echo "Talos image not found in: $IMAGE_URLS" >&2; exit 1; }

echo "${IMAGE_CHECKSUM#sha256:}  $src_image" | sha256sum -c -

##################
# Grow the image #
##################
# The factory image is only as large as its boot partitions (about 4 GiB).
# Growing it leaves the backup GPT header short of the end of the disk, so
# move it there; the partitions themselves are left alone.
raw="$work/talos.raw"
xz -dc "$src_image" | dd of="$raw" bs=1M conv=sparse status=none
current_mb=$(( $(stat -c %s "$raw") / 1048576 ))
if [ "$DISK_SIZE" -gt "$current_mb" ]; then
  truncate -s "${DISK_SIZE}M" "$raw"
  sfdisk -q --relocate gpt-bak-std "$raw"
fi

qemu-img convert -f raw -O qcow2 "$raw" "$IMAGE"
