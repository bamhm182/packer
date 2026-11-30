${jsonencode([
  # Alpine virt ISO: it boots to a root login with no password, and has no unattended mode. Log in, mount the
  # "INSTALLER" CD (found by label, since the CD-ROM numbering differs between providers; not on /mnt, which
  # setup-disk uses) and run the install
  # script from it, which reboots into the installed system when it is done. Its output is copied to the serial
  # port (the ISO's GRUB boots after 1s, too fast to add a console= argument), only to make the install watchable
  "<wait30s>",
  "root<enter><wait3s>",
  "mkdir /media/installer && mount -t iso9660 -o ro $(findfs LABEL=INSTALLER) /media/installer && sh /media/installer/install.sh 2>&1 | tee /dev/ttyS0<enter>"
])}
