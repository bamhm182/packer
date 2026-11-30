#!/bin/bash
set -euo pipefail

# Xfce on X11 for releases whose GNOME has no X11 session left (GNOME 50+, Ubuntu 26.04+); see 20-desktop-x11.sh for older ones

# Update the box
export DEBIAN_FRONTEND=noninteractive

apt-get -y update
apt-get -y upgrade

# Install Xubuntu's minimal desktop (Xfce) and XRDP for remote desktop access. No recommends: they pull in
# NetworkManager, which would fight the installer's networkd config, and xfce4-screensaver. The panel plugins
# Xubuntu's default panel uses are only recommended, so name them
apt-get -y install --no-install-recommends xubuntu-desktop-minimal xfce4-terminal xrdp xorgxrdp dbus-x11 \
  xfce4-whiskermenu-plugin xfce4-power-manager xfce4-power-manager-plugins xfce4-pulseaudio-plugin pavucontrol

# Fail the build if the default panel names a plugin that is not installed (the panel asks to remove it on every login)
for plugin in $(sed -n 's|.*name="plugin-[0-9]*" type="string" value="\([^"]*\)".*|\1|p' /etc/xdg/xdg-xubuntu/xfce4/panel/default.xml); do
  [ -e "/usr/share/xfce4/panel/plugins/$plugin.desktop" ] || { echo "Missing Xfce panel plugin: $plugin" >&2; exit 1; }
done

# Configure XRDP

adduser xrdp ssl-cert

# Start the Xubuntu session directly, on the logged-in user's runtime dir and systemd session bus rather than
# whatever xrdp-sesman inherited (unsetting them gives the session a private dbus-launch bus, and snaps then fail
# with "... is not a snap cgroup"). XRDP does not go through Xsession, so set what it would for
# DESKTOP_SESSION=xubuntu: Xubuntu keeps its Xfce defaults under /etc/xdg/xdg-xubuntu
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

export DESKTOP_SESSION=xubuntu
export XDG_CURRENT_DESKTOP=XFCE
export XDG_SESSION_TYPE=x11
export XDG_CONFIG_DIRS=/etc/xdg/xdg-xubuntu:/etc/xdg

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

# No screen locking or blanking: the RDP client is the lock. No screensaver is installed (see above); switch off
# blanking in the power manager defaults xubuntu-default-settings ships
XFCONF=/etc/xdg/xdg-xubuntu/xfce4/xfconf/xfce-perchannel-xml

sed -i -E \
  -e 's|(name="dpms-enabled" type="bool" value=)"true"|\1"false"|' \
  -e 's|(name="blank-on-ac" type="int" value=)"[0-9]+"|\1"0"|' \
  -e 's|(name="lock-screen-suspend-hibernate" type="bool" value=)"true"|\1"false"|' \
  "$XFCONF/xfce4-power-manager.xml"

# Fail the build if xubuntu-default-settings changed the file and the edits above no longer land
grep -q 'name="dpms-enabled" type="bool" value="false"' "$XFCONF/xfce4-power-manager.xml"
grep -q 'name="blank-on-ac" type="int" value="0"' "$XFCONF/xfce4-power-manager.xml"
