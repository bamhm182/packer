#!/bin/sh
# Run once from the console (boot_command): the bare minimum for Packer to reach the build VM
# over SSH. The only NIC (vtnet0) becomes WAN on DHCP, the LAN that first boot made of it goes,
# and SSH is turned on for root with a password, with a WAN rule to reach it. Everything else is
# in scripts/00-configure.sh.
set -eu

cat > /tmp/setup.php <<'PHP'
<?php
require_once 'config.inc';
require_once 'util.inc';

global $config;

$config['system']['hostname'] = '${hostname}';

// Only WAN. Packer's user-mode network is private address space, which WAN blocks by default.
$config['interfaces'] = [
    'wan' => [
        'enable' => '1',
        'if' => 'vtnet0',
        'descr' => 'WAN',
        'ipaddr' => 'dhcp',
        'dhcphostname' => '',
        'blockpriv' => '0',
        'blockbogons' => '0',
    ],
];

// The DHCP ranges and rules that were for LAN
$config['dnsmasq']['interface'] = '';
unset($config['dnsmasq']['dhcp_ranges']);
$config['OPNsense']['Firewall']['Filter']['rules'] = [
    'rule' => [[
        '@attributes' => ['uuid' => generate_uuid()],
        'enabled' => '1',
        'statetype' => 'keep',
        'sequence' => '1',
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
        'destination_port' => '22',
        'log' => '0',
        'description' => 'SSH on WAN',
    ]],
];

$config['system']['ssh'] = [
    'group' => 'admins',
    'enabled' => 'enabled',
    'permitrootlogin' => '1',
    'passwordauth' => '1',
];

foreach ($config['system']['user'] as &$user) {
    if ($user['uid'] == 0) {
        $user['password'] = '${privileged_password_hash}';
    }
}
unset($user);

write_config('Packer setup');
PHP

/usr/local/bin/php /tmp/setup.php
rm -f /tmp/setup.php
reboot
