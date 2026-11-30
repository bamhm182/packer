#!/bin/sh
# Run once from the console (boot_command): the bare minimum for Packer to reach the build VM
# over SSH. WAN (vtnet0, assigned at the console) stays on DHCP with private and bogon network
# blocking off, the LAN pieces of the default config go, and SSH is turned on with password
# logins, with a WAN rule to reach it and admin's (and so root's) password. Everything else is in
# scripts/00-configure.sh.
set -eu

cat > /tmp/setup.php <<'PHP'
<?php
require_once 'config.inc';
require_once 'auth.inc';
require_once 'util.inc';

global $config;

config_set_path('system/hostname', '${hostname}');

// pfSense flags are on when present, whatever their value. Packer's user-mode network is
// private address space. Every change goes through
// config_set_path() / config_del_path(): some sections of the default config are empty strings,
// not arrays (system/ssh, dhcpdv6), which they handle.
config_del_path('interfaces/wan/blockpriv');
config_del_path('interfaces/wan/blockbogons');

// The LAN the default config describes, which the console assignment left without a NIC
config_del_path('interfaces/lan');
config_del_path('dhcpd/lan');
config_del_path('dhcpdv6/lan');
$rules = config_get_path('filter/rule', []);
$rules = array_values(array_filter(is_array($rules) ? $rules : [], function ($r) {
    return ($r['interface'] ?? '') !== 'lan';
}));

$rules[] = [
    'type' => 'pass',
    'interface' => 'wan',
    'ipprotocol' => 'inet',
    'protocol' => 'tcp',
    'source' => ['any' => ''],
    'destination' => ['network' => 'wanip', 'port' => '22'],
    'descr' => 'SSH on WAN',
    'tracker' => '1700000001',
];
config_set_path('filter/rule', $rules);

config_set_path('system/ssh/enable', 'enabled');

$users = config_get_path('system/user', []);
foreach ($users as &$user) {
    if ($user['name'] === 'admin') {
        $user['bcrypt-hash'] = '${privileged_password_hash}';
        local_user_set($user);
    }
}
unset($user);
config_set_path('system/user', $users);

write_config('Packer setup');
PHP

/usr/local/bin/php /tmp/setup.php
rm -f /tmp/setup.php
reboot
