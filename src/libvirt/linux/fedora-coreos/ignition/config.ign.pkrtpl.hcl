${jsonencode({
  # Fedora CoreOS Ignition config — the bare minimum for Packer to log in as root over SSH.
  # Written as Ignition JSON directly (no Butane on the build host); coreos-installer embeds
  # it in the installed system, where Ignition applies it on first boot.
  ignition = { version = "3.4.0" }

  passwd = {
    users = [
      {
        name         = "root"
        passwordHash = privileged_password_hash
      },
    ]
  }

  storage = {
    files = [
      {
        # FCOS turns off password logins in 40-disable-passwords.conf, and sshd keeps the first
        # value it reads, so this has to sort before it. Needed for Packer to connect at all
        path      = "/etc/ssh/sshd_config.d/10-root-password.conf"
        mode      = 420 # 0644
        overwrite = true
        contents = {
          source = "data:,${replace(urlencode("PermitRootLogin yes\nPasswordAuthentication yes\n"), "+", "%20")}"
        }
      },
    ]
  }
})}
