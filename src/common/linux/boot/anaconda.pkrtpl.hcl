${jsonencode([
  # Anaconda ISO (Fedora, Rocky): edit the default GRUB entry to add the kickstart from the "OEMDRV" CD.
  # The console= args only make the install watchable on the serial console
  "<up>e<down><down><end>",
  " inst.ks=cdrom:/ks.cfg console=tty0 console=ttyS0,115200n8",
  "<leftCtrlOn>x<leftCtrlOff>"
])}
