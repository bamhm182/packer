# Run on every boot by the "boot" scheduler.
# RouterOS binds each interface to its NIC's MAC. A NIC it has not seen before
# (every NIC of a cloned or recreated VM) gets a
# new name after the highest one ever used, while the missing NIC keeps its
# name and its configuration. This renames every present NIC to its
# default-name, which follows PCI order (ether1 is WAN, ether2.. the LANs), and
# puts the WAN DHCP client on ether1. Configuration on a missing NIC's
# interface stays behind as invalid.

# The scheduler starts this before RouterOS has every NIC: wait until the
# count has held for 3 seconds (at most a minute)
:local last -1
:local stable 0
:local tries 0
:while ($stable < 3 && $tries < 60) do={
  :delay 1s
  :set tries ($tries + 1)
  :local n [:len [/interface ethernet find]]
  :if ($n > 0 && $n = $last) do={ :set stable ($stable + 1) } else={ :set stable 0 }
  :set last $n
}

# Two passes, so a NIC can take a name another present NIC still holds
:foreach i in=[/interface ethernet find] do={
  :local want [/interface ethernet get $i default-name]
  :if ([/interface ethernet get $i name] != $want) do={
    /interface ethernet set $i name=("tmp-" . $want)
  }
}
:foreach i in=[/interface ethernet find] do={
  :local want [/interface ethernet get $i default-name]
  :if ([/interface ethernet get $i name] != $want) do={
    /interface ethernet set $i name=$want
  }
}

# WAN: the image's DHCP client (on the build VM's NIC in a new VM)
# moves to ether1; one is added if it is gone
:local wan [/ip dhcp-client find where comment="WAN"]
:if ([:len $wan] > 0) do={
  :foreach i in=[:pick $wan 1 [:len $wan]] do={ /ip dhcp-client remove $i }
  /ip dhcp-client set [:pick $wan 0] interface=ether1 disabled=no
} else={
  :if ([:len [/ip dhcp-client find where interface="ether1"]] = 0) do={
    /ip dhcp-client add interface=ether1 comment="WAN"
  }
}
:log info "boot: NICs named in PCI order, WAN DHCP client on ether1"
