#!/bin/sh
set -eu

# Runs on the build host. RouterOS keeps its logs in memory and makes its SSH
# host key again on a new VM's first boot (firstboot), so all that
# is left is to power off; Packer waits for the VM to stop.

: "${QEMU_MONITOR:?}" "${PRIVILEGED_PASSWORD:?}"
ROS_PASSWORD=$PRIVILEGED_PASSWORD
. "${REST_SH:?}"

ros POST /system/shutdown '{}' >/dev/null || true
