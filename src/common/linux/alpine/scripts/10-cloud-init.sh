#!/bin/sh
set -eu

###################################################################################
# cloud-init, like the other Linux images: a NoCloud drive (e.g. a CD labelled    #
# cidata) sets DHCP, the hostname and the privileged user's password              #
###################################################################################
# e2fsprogs-extra: resize2fs, which cloud-init uses to grow the root filesystem into a larger clone disk
apk add --quiet cloud-init e2fsprogs-extra
setup-cloud-init

# cloud-init mounts the NoCloud drive with `mount -t auto`, which does not load the isofs module
# (an explicit `-t iso9660` does), so load it at boot, ahead of cloud-init-local
grep -qx isofs /etc/modules || echo isofs >> /etc/modules
rc-update add modules boot

# No standard user, root can log in with a password: the same settings the Ubuntu
# autoinstall gives cloud-init
cat > /etc/cloud/cloud.cfg.d/99-defaults.cfg <<'CFG'
users: []
disable_root: false
ssh_pwauth: true
CFG
