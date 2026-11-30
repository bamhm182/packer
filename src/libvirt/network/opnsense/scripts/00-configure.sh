#!/bin/sh
set -eu

# Update to the latest 26.7.x: packages now, base and kernel staged for the
# next boot (OPNsense's early "upgrade" syshook installs them and reboots
# again). The same steps as the console's "Update from console" option.
opnsense-update -pt opnsense
if opnsense-update -bk -c; then
  opnsense-update -bk
fi

# QEMU Guest Agent plugin: on by default once installed. It lets the host
# find the VM's address.
pkg install -y os-qemu-guest-agent

cat > /tmp/configure.php <<'PHP'
<?php
require_once 'config.inc';
require_once 'util.inc';

global $config;

// The web UI answers on WAN.
$config['OPNsense']['Firewall']['Filter']['rules']['rule'][] = [
    '@attributes' => ['uuid' => generate_uuid()],
    'enabled' => '1',
    'statetype' => 'keep',
    'sequence' => '2',
    'action' => 'pass',
    'quick' => '1',
    'interfacenot' => '0',
    'interface' => 'wan',
    'direction' => 'in',
    'ipprotocol' => 'inet',
    'protocol' => 'TCP',
    'source_net' => 'any',
    'source_not' => '0',
    'destination_net' => 'wanip',
    'destination_not' => '0',
    'destination_port' => '443',
    'log' => '0',
    'description' => 'Web UI on WAN',
];

// Allow the web UI to be reached through links from other sites and proxies, which
// the HTTP_REFERER check would refuse
$config['system']['webgui']['nohttpreferercheck'] = '1';

// Set up already: skip the first-login wizard
unset($config['trigger_initial_wizard']);

// The nano image keeps /tmp and /var in memory (for flash media); a VM disk
// does not need that, and the logs should survive a reboot
unset($config['system']['use_mfs_tmp'], $config['system']['use_mfs_var']);

write_config('Packer configuration');
PHP

/usr/local/bin/php /tmp/configure.php
rm -f /tmp/configure.php

# Applies the staged base and kernel and starts the guest agent; the
# provisioner expects the disconnect
reboot
