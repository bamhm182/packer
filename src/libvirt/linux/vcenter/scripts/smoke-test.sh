#!/bin/sh
set -eu

# Runs on the build host. Boots the merged image once the way a no-virtio
# guest is attached (a SATA disk and a vmxnet3 NIC), on a
# different subnet than first boot so the appliance comes up on a new address,
# and checks that the administrator can log in to the vCenter API. The VM runs
# on a throwaway overlay so the image keeps none of this boot's state.
#
# Env: IMAGE, CPUS, MEMORY, PRIVILEGED_PASSWORD

# vCenter starts several dozen services on every boot
timeout=2700

work="$(mktemp -d "$(dirname "$IMAGE")/smoke.XXXXXX")"
cleanup() {
  [ -f "$work/qemu.pid" ] && kill "$(cat "$work/qemu.pid")" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

https_port="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"

qemu-img create -q -f qcow2 -F qcow2 -b "$IMAGE" "$work/overlay.qcow2"

qemu-system-x86_64 \
  -name vcenter-smoke-test \
  -machine q35,accel=kvm,vmport=off -cpu host -smp "$CPUS" -m "$MEMORY" \
  -uuid "$(cat /proc/sys/kernel/random/uuid)" \
  -drive if=none,id=root,format=qcow2,file="$work/overlay.qcow2" \
  -device ide-hd,bus=ide.0,drive=root,bootindex=0 \
  -netdev user,id=net0,net=10.0.3.0/24,hostfwd=tcp:127.0.0.1:$https_port-:443 \
  -device vmxnet3,netdev=net0 \
  -display none \
  -daemonize -pidfile "$work/qemu.pid"

echo "Waiting up to ${timeout}s for an SSO login to the vCenter API..."
deadline=$(( $(date +%s) + timeout ))
until code="$(curl -sk -o /dev/null -w '%{http_code}' -X POST \
  -u "administrator@vsphere.local:$PRIVILEGED_PASSWORD" \
  "https://127.0.0.1:$https_port/rest/com/vmware/cis/session")" && [ "$code" = 200 ]; do
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "vCenter did not accept an SSO login within ${timeout}s (last HTTP status: $code)" >&2
    exit 1
  fi
  kill -0 "$(cat "$work/qemu.pid")" 2>/dev/null || { echo "QEMU exited" >&2; exit 1; }
  sleep 30
done
echo "vCenter API OK"
