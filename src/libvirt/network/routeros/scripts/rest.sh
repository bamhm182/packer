# Sourced by the build's shell-local scripts: RouterOS's REST API through the
# build VM's forwarded HTTP port.
#   QEMU_MONITOR - the build VM's monitor socket; "info usernet" there gives
#                  the host port QEMU bound for guest port 80
#   ROS_PASSWORD - admin's password (empty until 00-configure.sh sets one)

port=$(python3 - "$QEMU_MONITOR" <<'PY'
import re, socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(sys.argv[1])
s.sendall(b"info usernet\n")
# The monitor prompts once on connect and again after the command's output
out = b""
while out.count(b"(qemu)") < 2:
    data = s.recv(65536)
    if not data:
        break
    out += data
# "TCP[HOST_FORWARD]  14  127.0.0.1 42411  10.0.2.15  80  0  0"
for host_port, guest_port in re.findall(rb"HOST_FORWARD\]\s+\d+\s+\S+\s+(\d+)\s+\S+\s+(\d+)", out):
    if int(guest_port) == 80:
        print(int(host_port))
        break
PY
)
[ -n "$port" ] || { echo "no QEMU port forward to guest port 80 (monitor $QEMU_MONITOR)" >&2; exit 1; }
ROS_URL="http://127.0.0.1:$port/rest"

# ros METHOD PATH [JSON]
ros() {
  curl -sS --fail-with-body -m 30 -u "admin:${ROS_PASSWORD-}" -H 'content-type: application/json' -X "$1" "$ROS_URL$2" ${3:+--data-binary "$3"}
}

# The .id of the first item at PATH whose FIELD is VALUE
ros_id() {
  ros GET "$1" | jq -r --arg f "$2" --arg v "$3" 'map(select(.[$f] == $v)) | .[0][".id"] // empty'
}
