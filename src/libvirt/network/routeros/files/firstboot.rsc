# Run once, on a new VM's first boot, by the
# "firstboot" scheduler, which it then removes. The image was booted during
# its build, so every copy would otherwise share that boot's SSH host key.
/ip ssh regenerate-host-key
/system scheduler remove [find name="firstboot"]
