#!/bin/sh
# Runs on the appliance (Photon OS) as root, through guest.sh
set -eu

# install-parameter keeps reading the first boot settings after the deployment,
# so drop only the root and SSO passwords from them
python3 - <<'EOF'
import json

path = "/var/install/settings.json"
with open(path) as f:
    settings = json.load(f)
with open(path, "w") as f:
    json.dump({k: v for k, v in settings.items() if "passw" not in k}, f, indent=2)
EOF

rm -f /root/.bash_history

# Power off once this SSH session has returned; merge-disks.sh waits for QEMU to exit
nohup sh -c 'sleep 5; systemctl poweroff' </dev/null >/dev/null 2>&1 &
