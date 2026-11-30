#!/bin/bash
set -euo pipefail

# Update the box
export DEBIAN_FRONTEND=noninteractive

apt-get -y update
apt-get -y full-upgrade

# Install Kali's default desktop (Xfce) and XRDP for remote desktop access
apt-get -y install kali-desktop-xfce xrdp xorgxrdp dbus-x11

# Configure XRDP

adduser xrdp ssl-cert

# Start Xfce directly, on the logged-in user's runtime dir and systemd session bus rather than whatever
# xrdp-sesman inherited (unsetting them gives the session a private dbus-launch bus that systemd --user and
# anything relying on it, such as snaps, cannot reach)
cat > /etc/xrdp/startwm.sh << 'EOF'
#!/bin/sh
# XRDP session startup script

export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
# xrdp-sesman writes the X cookie to ~/.Xauthority without exporting XAUTHORITY; snaps run with HOME under
# ~/snap, so they only find the cookie when XAUTHORITY names it
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"

if [ -r /etc/profile ]; then
    . /etc/profile
fi

exec startxfce4
EOF

chmod +x /etc/xrdp/startwm.sh

systemctl enable xrdp.service

# colord asks for a password to create a device for every new RDP session; allow it without asking
cat > /etc/polkit-1/rules.d/45-allow-colord.rules << 'EOF'
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.freedesktop.color-manager.") == 0) {
        return polkit.Result.YES;
    }
});
EOF

# Configure Xfce

# No screen locking or blanking: the RDP client is the lock. kali-desktop-xfce depends on xfce4-screensaver, so
# switch it off in the defaults kali-themes installs instead of removing it
XFCONF=/etc/xdg/xfce4/xfconf/xfce-perchannel-xml

sed -i \
  -e '/<property name="lock" type="empty">/a\    <property name="enabled" type="bool" value="false"/>' \
  -e '/<\/channel>/i\  <property name="saver" type="empty">\n    <property name="enabled" type="bool" value="false"/>\n  </property>' \
  "$XFCONF/xfce4-screensaver.xml"

sed -i \
  -e '/<property name="xfce4-power-manager" type="empty">/a\    <property name="dpms-enabled" type="bool" value="false"/>\n    <property name="blank-on-ac" type="int" value="0"/>\n    <property name="lock-screen-suspend-hibernate" type="bool" value="false"/>' \
  "$XFCONF/xfce4-power-manager.xml"

# Fail the build if kali-themes changed the files and the edits above no longer land
grep -q '<property name="saver" type="empty">' "$XFCONF/xfce4-screensaver.xml"
grep -q 'name="dpms-enabled"' "$XFCONF/xfce4-power-manager.xml"
