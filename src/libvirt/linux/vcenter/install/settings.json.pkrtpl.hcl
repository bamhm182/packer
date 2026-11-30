${jsonencode({
  # The OVF properties first boot would otherwise read from guestinfo, keyed
  # without their "guestinfo.cis." prefix; all values are strings

  # Deploy now as a standalone vCenter with its own SSO domain
  "deployment.autoconfig"  = "True"
  "deployment.node.type"   = "embedded"
  "vmdir.first-instance"   = "True"
  "vmdir.domain-name"      = "vsphere.local"
  "vmdir.username"         = "administrator@vsphere.local"
  "vmdir.password"         = privileged_password
  "ceip_enabled"           = "False"

  # DHCP needs an FQDN for the PNID; it cannot be the leased address
  "appliance.net.addr.family" = "ipv4"
  "appliance.net.mode"        = "dhcp"
  "appliance.net.pnid"        = pnid

  # Root over SSH with a POSIX shell (the default is appliancesh) so the build can run its scripts
  "appliance.root.passwd"  = privileged_password
  "appliance.root.shell"   = "/bin/bash"
  "appliance.ssh.enabled"  = "True"
})}
