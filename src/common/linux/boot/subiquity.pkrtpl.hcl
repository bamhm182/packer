${jsonencode([
  # Ubuntu live-server ISO (Subiquity): boot from the GRUB command line with autoinstall, which reads
  # the autoinstall config from the "cidata" CD (NoCloud). The console= args only make the install
  # watchable on the serial console
  "c<wait2s>",
  "linux /casper/vmlinuz autoinstall ds=nocloud console=tty0 console=ttyS0,115200n8",
  "<enter><wait2>",
  "initrd /casper/initrd",
  "<enter><wait2s>",
  "boot",
  "<enter>"
])}
