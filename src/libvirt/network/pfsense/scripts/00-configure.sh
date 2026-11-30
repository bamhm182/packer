#!/bin/sh
set -eu

# The release the template is named after (EXPECTED_VERSION, from
# main.pkr.hcl): the Netgate Installer installs whichever release it offers first,
# so a newer one must fail the build rather than ship under this name
if [ -n "${EXPECTED_VERSION:-}" ] && [ "$(cat /etc/version)" != "${EXPECTED_VERSION}" ]; then
  echo "Installed $(cat /etc/version), not ${EXPECTED_VERSION}: make a template for the new release" >&2
  exit 1
fi

# QEMU Guest Agent: lets the host find the VM's address. pfSense starts no rc.d services from rc.conf, only the *.sh
# scripts in /usr/local/etc/rc.d (rc.start_packages), so a wrapper starts it;
# it talks over virtio-console, which is not loaded by default.
#
# Packer connects as soon as sshd is up, while /etc/rc's own repository update
# (pfSense-upgrade -U) may still be running, and fetches fail until it is
# done: retry for up to five minutes.
tries=0
until env ASSUME_ALWAYS_YES=yes pkg update -f; do
  tries=$((tries + 1))
  if [ $tries -ge 20 ]; then
    echo "The package repositories never answered" >&2
    exit 1
  fi
  sleep 15
done
env ASSUME_ALWAYS_YES=yes pkg install -y qemu-guest-agent
sysrc -f /boot/loader.conf.local virtio_console_load="YES"
sysrc -f /etc/rc.conf.local qemu_guest_agent_enable="YES"
cat > /usr/local/etc/rc.d/qemu-guest-agent-start.sh <<'EOF'
#!/bin/sh
# Started by pfSense's rc.start_packages, which only runs *.sh scripts
/usr/sbin/service qemu-guest-agent "${1:-start}"
EOF
chmod 0755 /usr/local/etc/rc.d/qemu-guest-agent-start.sh

cat > /tmp/configure.php <<'PHP'
<?php
require_once 'config.inc';
require_once 'util.inc';

global $config;

// The web UI answers on WAN. Every
// change goes through config_get_path() / config_set_path(): some sections of
// the default config are empty strings, not arrays.
$rules = config_get_path('filter/rule', []);
$rules = is_array($rules) ? $rules : [];
$rules[] = [
    'type' => 'pass',
    'interface' => 'wan',
    'ipprotocol' => 'inet',
    'protocol' => 'tcp',
    'source' => ['any' => ''],
    'destination' => ['network' => 'wanip', 'port' => '443'],
    'descr' => 'Web UI on WAN',
    'tracker' => '1700000002',
];
config_set_path('filter/rule', $rules);

// Allow the web UI to be reached through links from other sites and proxies, which
// the HTTP_REFERER check would refuse
config_set_path('system/webgui/nohttpreferercheck', '');

write_config('Packer configuration');
PHP

/usr/local/bin/php /tmp/configure.php
rm -f /tmp/configure.php

# Set up already: skip the first-login wizard
rm -f /cf/conf/trigger_initial_wizard

# Loads virtio-console and starts the guest agent; the provisioner expects the
# disconnect
shutdown -r now
