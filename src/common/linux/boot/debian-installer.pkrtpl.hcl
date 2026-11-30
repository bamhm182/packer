${jsonencode([
  # Debian-installer netinst ISO (Debian, Kali): boot from the GRUB command line with the preseed.
  # The installer cannot read a preseed file from a second CD by itself, so preseed/early_command loads
  # it from the PRESEED CD before the first question. Typed into GRUB: no "$" (arrives as "4") and "?"
  # instead of "." so the installer does not mistake the word for a module parameter. The console= args
  # only make the install watchable on the serial console
  "c<wait2>",
  "linux /install.amd/vmlinuz priority=critical console=tty0 console=ttyS0,115200n8 preseed/early_command='${join("; ", concat(
    ["modprobe ahci", "modprobe sr_mod", "modprobe isofs", "sleep 5"],
    [for n in [0, 1, 2] : "mount -t iso9660 -o ro /dev/sr${n} /media && { debconf-set-selections /media/preseed?cfg; umount /media; }"],
    ["true"],
  ))}'",
  "<enter><wait>",
  "initrd /install.amd/initrd.gz",
  "<enter><wait5>",
  "boot",
  "<enter>"
])}
