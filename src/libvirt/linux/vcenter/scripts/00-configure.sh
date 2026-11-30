#!/bin/sh
# Runs on the appliance (Photon OS) as root, through guest.sh
set -eu

# Root's password expires 90 days after it is set, which would lock you out
# of an older image before you can rotate it
chage -M -1 root
