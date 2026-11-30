#!/bin/sh
set -eu

# Runs on the build host. Boots the image once the way libvirt
# attaches it (virtio disk and NIC, UEFI, with no NVRAM boot entry) and checks
# that Talos reaches maintenance mode: its API answers on port 50000 and the
# QEMU guest agent from the system extension replies to a ping. The VM runs on
# a throwaway overlay so the image keeps no first-boot state.
#
# Env: IMAGE, CPUS, MEMORY, EFI_FIRMWARE_CODE, EFI_FIRMWARE_VARS, SERIAL_LOG

timeout=600

work="$(mktemp -d "$(dirname "$IMAGE")/smoke.XXXXXX")"
# The guest agent's socket gets a short directory of its own: Unix socket
# paths are limited to 108 characters, and the build directory is long
sock_dir="$(mktemp -d)"
cleanup() {
  [ -f "$work/qemu.pid" ] && kill "$(cat "$work/qemu.pid")" 2>/dev/null || true
  rm -rf "$work" "$sock_dir"
}
trap cleanup EXIT

# A random free port for the forwarded API, so concurrent builds do not collide
while :; do
  api_port="$(shuf -i 20000-60999 -n 1)"
  ss -Hltn "sport = :$api_port" | grep -q . || break
done

qemu-img create -q -f qcow2 -F qcow2 -b "$IMAGE" "$work/overlay.qcow2"
cp "$EFI_FIRMWARE_VARS" "$work/vars.fd"

qemu-system-x86_64 \
  -name talos-smoke-test \
  -machine q35,accel=kvm -cpu host -smp "$CPUS" -m "$MEMORY" \
  -drive if=pflash,format=raw,readonly=on,file="$EFI_FIRMWARE_CODE" \
  -drive if=pflash,format=raw,file="$work/vars.fd" \
  -drive if=virtio,format=qcow2,file="$work/overlay.qcow2" \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:$api_port-:50000 \
  -device virtio-net-pci,netdev=net0 \
  -chardev socket,id=qga0,path="$sock_dir/qga.sock",server=on,wait=off \
  -device virtio-serial -device virtserialport,chardev=qga0,name=org.qemu.guest_agent.0 \
  -display none -serial file:"$SERIAL_LOG" \
  -daemonize -pidfile "$work/qemu.pid"

# apid serves gRPC over TLS with a self-signed certificate in maintenance
# mode. curl is not a gRPC client, but any HTTP status means TLS and HTTP/2
# came up; 000 means nothing is listening yet.
echo "Waiting up to ${timeout}s for the Talos API on 127.0.0.1:$api_port..."
deadline=$(( $(date +%s) + timeout ))
until code="$(curl -sk --max-time 5 -o /dev/null -w '%{http_code}' "https://127.0.0.1:$api_port/")" && [ "$code" != 000 ]; do
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "The Talos API did not answer within ${timeout}s; see $SERIAL_LOG" >&2
    exit 1
  fi
  kill -0 "$(cat "$work/qemu.pid")" 2>/dev/null || { echo "QEMU exited" >&2; exit 1; }
  sleep 5
done
echo "Talos API OK (HTTP $code)"

# guest-sync with a random id first, so a reply left over from an earlier
# attempt is not taken for the answer
deadline=$(( $(date +%s) + 120 ))
until python3 -I - "$sock_dir/qga.sock" <<'PY'
import json, random, socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(sys.argv[1])
f = s.makefile("rw")
token = random.randint(1, 2**31)
f.write(json.dumps({"execute": "guest-sync", "arguments": {"id": token}}) + "\n"); f.flush()
while json.loads(f.readline()).get("return") != token:
    pass
f.write(json.dumps({"execute": "guest-ping"}) + "\n"); f.flush()
sys.exit(0 if "return" in json.loads(f.readline()) else 1)
PY
do
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "The QEMU guest agent did not answer; is the extension in the schematic?" >&2
    exit 1
  fi
  sleep 5
done
echo "QEMU guest agent OK"
